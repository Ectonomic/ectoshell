#include "offscreen_panel.h"

#include <QtCore/QCoreApplication>
#include <QtCore/QElapsedTimer>
#include <QtCore/QTimer>
#include <algorithm>
#include <functional>
#include <memory>
#include <QtCore/QMimeData>
#include <QtGui/QGuiApplication>
#include <QtGui/QInputMethodEvent>
#include <QtGui/QOffscreenSurface>
#include <QtGui/QScreen>
#include <QtGui/QPointingDevice>
#include <QtGui/QOpenGLContext>
#include <QtGui/QOpenGLFunctions>
#include <QtQml/QQmlComponent>
#include <QtQml/QQmlContext>
#include <QtQml/QQmlEngine>
#include <QtQuick/QQuickGraphicsDevice>
#include <QtQuick/QQuickRenderControl>
#include <QtQuick/QQuickRenderTarget>
#include <QtQuick/QQuickWindow>
#include <QtQuick/QSGSimpleTextureNode>
#include <QtQuick/qsgtexture_platform.h>

namespace {
// Tells the scene which real window it belongs to, for the screen it is on and where pop-ups should open.
class PanelRenderControl : public QQuickRenderControl
{
public:
    explicit PanelRenderControl(QQuickItem *host) : m_host(host) {}
    QWindow *renderWindow(QPoint *offset) override
    {
        if (offset)
            *offset = m_host->mapToScene(QPointF(0, 0)).toPoint();
        return m_host->window();
    }

private:
    QQuickItem *m_host;
};
}

OffscreenPanel::OffscreenPanel(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents, true);
    setAcceptedMouseButtons(Qt::AllButtons);
    setAcceptHoverEvents(true);
    // (It starts in the hidden scene, where this item passes input methods and drops on to the page; see place().)
    setFlag(ItemAcceptsInputMethod, true);
    setFlag(ItemAcceptsDrops, true);
    // Frames are drawn when the scene asks for one, at most once every 4 milliseconds. A still page costs nothing.
    m_clock.setSingleShot(true);
    m_clock.setInterval(4);
    connect(&m_clock, &QTimer::timeout, this, &OffscreenPanel::renderFrame);
    m_testClock.start();
    m_scenePointer = new QPointingDevice(QStringLiteral("Ectoshell panel pointer"), 0x45435450, QInputDevice::DeviceType::Mouse,
                                         QPointingDevice::PointerType::Generic,
                                         QInputDevice::Capability::Position | QInputDevice::Capability::Scroll
                                             | QInputDevice::Capability::Hover,
                                         1, 3, QString(), QPointingDeviceUniqueId(), this);
}

OffscreenPanel::~OffscreenPanel()
{
    m_clock.stop();
    if (m_context && m_surface)
        m_context->makeCurrent(m_surface);
    delete m_root;
    delete m_scene;
    delete m_control;
    if (m_context && m_textures[0])
        m_context->functions()->glDeleteTextures(2, m_textures);
    if (m_context)
        m_context->doneCurrent();
    delete m_surface;
}

void OffscreenPanel::setSource(const QUrl &source)
{
    if (m_source == source)
        return;
    m_source = source;
    Q_EMIT sourceChanged();
}

void OffscreenPanel::setUrl(const QUrl &url)
{
    if (m_url == url)
        return;
    m_url = url;
    // The page may already be there (the person went to it from the address field, and the window noted it): going
    // to the address the page is at would only load it again.
    if (m_root && m_root->property("url").toUrl() != m_url)
        m_root->setProperty("url", m_url);
    Q_EMIT urlChanged();
}

void OffscreenPanel::setRunning(bool running)
{
    if (m_running == running)
        return;
    m_running = running;
    if (isComponentComplete())
        start();
    Q_EMIT runningChanged();
}

void OffscreenPanel::componentComplete()
{
    QQuickItem::componentComplete();
    start();
}

void OffscreenPanel::start()
{
    if (m_scene || !m_running || !isComponentComplete() || width() <= 0 || height() <= 0 || !m_source.isValid())
        return;

    // A context of our own that shares with everything else in the program, the browser's included.
    m_context = new QOpenGLContext(this);
    if (QOpenGLContext *shared = QOpenGLContext::globalShareContext()) {
        m_context->setShareContext(shared);
        m_context->setFormat(shared->format());
    }
    if (!m_context->create()) {
        qWarning("OffscreenPanel: could not create an OpenGL context");
        return;
    }
    m_surface = new QOffscreenSurface;
    m_surface->setFormat(m_context->format());
    m_surface->create();

    m_control = new PanelRenderControl(this);
    m_scene = new QQuickWindow(m_control);
    m_scene->setColor(QColor(0x23, 0x23, 0x27));
    connect(m_scene, &QQuickWindow::sceneGraphInitialized, this, &OffscreenPanel::createTextures);
    connect(m_control, &QQuickRenderControl::renderRequested, this, &OffscreenPanel::requestFrame);
    connect(m_control, &QQuickRenderControl::sceneChanged, this, &OffscreenPanel::requestFrame);
    followHostScreen();

    QQmlComponent component(qmlEngine(this), m_source);
    QObject *object = component.create(qmlContext(this));
    m_root = qobject_cast<QQuickItem *>(object);
    if (!m_root) {
        qWarning("OffscreenPanel: could not load %s: %s", qPrintable(m_source.toString()), qPrintable(component.errorString()));
        delete object;
        return;
    }
    m_root->setParentItem(m_scene->contentItem());
    m_root->setProperty("url", m_url);
    if (m_root->metaObject()->indexOfSignal("said(QString,QString)") >= 0)
        connect(m_root, SIGNAL(said(QString,QString)), this, SIGNAL(said(QString,QString)));
    resizeScene();
    m_root->forceActiveFocus();
    watchWindow(window());

    m_context->makeCurrent(m_surface);
    m_scene->setGraphicsDevice(QQuickGraphicsDevice::fromOpenGLContext(m_context));
    if (!m_control->initialize()) {
        qWarning("OffscreenPanel: the scene's renderer did not start");
        return;
    }
    m_initialized = true;
    place();
}

void OffscreenPanel::setMode(const QString &mode)
{
    if (m_mode == mode)
        return;
    m_mode = mode;
    place();
    Q_EMIT modeChanged();
}

void OffscreenPanel::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    if (change == ItemSceneChange) {
        watchWindow(value.window);
        place();
    }
}

void OffscreenPanel::watchWindow(QQuickWindow *window)
{
    if (m_watched == window)
        return;
    if (m_watched) {
        m_watched->removeEventFilter(this);
        disconnect(m_watched, &QWindow::screenChanged, this, &OffscreenPanel::followHostScreen);
    }
    m_watched = window;
    if (m_watched) {
        m_watched->installEventFilter(this);
        // The panel can move to another window (a full screen window of its own): the scene follows that window's
        // screen, now and as it changes.
        connect(m_watched, &QWindow::screenChanged, this, &OffscreenPanel::followHostScreen);
        followHostScreen();
    }
}

void OffscreenPanel::setTakesEscape(bool takes)
{
    if (m_takesEscape == takes)
        return;
    m_takesEscape = takes;
    Q_EMIT takesEscapeChanged();
}

bool OffscreenPanel::eventFilter(QObject *watched, QEvent *event)
{
    // Escape, while the page is full screen: taken before the window delivers it, in either scene, and its release
    // with it (the page would otherwise see a release with no press).
    if (watched == m_watched && (event->type() == QEvent::KeyPress || event->type() == QEvent::KeyRelease)) {
        auto *key = static_cast<QKeyEvent *>(event);
        if (key->key() == Qt::Key_Escape) {
            if (event->type() == QEvent::KeyPress && m_takesEscape) {
                m_escapeHeld = true;
                if (!key->isAutoRepeat())
                    Q_EMIT escapePressed();
                return true;
            }
            if (event->type() == QEvent::KeyRelease && m_escapeHeld) {
                if (!key->isAutoRepeat())
                    m_escapeHeld = false;
                return true;
            }
        }
    }
    // Qt tells a window it is shown or not with an expose event. Where the page is drawn follows it, after this
    // event has been handled.
    if (watched == m_watched && (event->type() == QEvent::Expose || event->type() == QEvent::Hide || event->type() == QEvent::Show))
        QMetaObject::invokeMethod(this, &OffscreenPanel::place, Qt::QueuedConnection);
    return QQuickItem::eventFilter(watched, event);
}

void OffscreenPanel::place()
{
    if (!m_initialized || !m_root)
        return;
    const bool shown = window() && window()->isExposed() && window()->visibility() != QWindow::Minimized;
    const bool offscreen = m_mode == QLatin1String("offscreen") || (m_mode != QLatin1String("window") && !shown);
    if (offscreen == m_offscreen && m_root->window() == (offscreen ? static_cast<QQuickWindow *>(m_scene) : window()))
        return;

    // Whether the panel has the real window's keyboard: this item (while the page is in its own scene, which always has
    // a keyboard of its own), or the page while it is in the real window.
    const bool inWindow = m_root->window() == window();
    const bool hadFocus = hasActiveFocus() || (inWindow && (m_root->hasActiveFocus() || (window() && window()->activeFocusItem()
                                                                                         && m_root->isAncestorOf(window()->activeFocusItem()))));
    m_offscreen = offscreen;
    ++m_switches;
    if (offscreen) {
        // To the hidden scene, drawn on the panel's own clock and given input by hand.
        m_root->setParentItem(m_scene->contentItem());
        m_root->setPosition(QPointF(0, 0));
        resizeScene();
        setAcceptedMouseButtons(Qt::AllButtons);
        setAcceptHoverEvents(true);
        setFlag(ItemAcceptsInputMethod, true);
        setFlag(ItemAcceptsDrops, true);
        if (hadFocus) {
            forceActiveFocus(Qt::OtherFocusReason);
            m_root->forceActiveFocus();
        }
        requestFrame();
    } else {
        // Into the window's own scene, beneath this item: Qt draws it and gives it input directly.
        m_clock.stop();
        m_front = -1;
        m_ready = -1;
        // An item that has the keyboard in the scene it leaves would take the real window's keyboard with it: a page
        // opened in a background tab took the keyboard from the page it was opened from. It keeps the keyboard only if
        // the panel had it.
        if (!hadFocus)
            m_root->setFocus(false);
        m_root->setParentItem(this);
        m_root->setPosition(QPointF(0, 0));
        m_root->setSize(size());
        setAcceptedMouseButtons(Qt::NoButton);
        setAcceptHoverEvents(false);
        setFlag(ItemAcceptsInputMethod, false);
        setFlag(ItemAcceptsDrops, false);
        if (hadFocus)
            m_root->forceActiveFocus();
    }
    update();
    Q_EMIT drawingChanged();
}

void OffscreenPanel::followHostScreen()
{
    // The scene must believe it is on the real window's screen, or the page is drawn at another screen's scale
    // and squeezed to fit (jagged edges, seen on a machine whose first screen has a different scale).
    if (m_scene && window() && window()->screen())
        m_scene->setScreen(window()->screen());
    requestFrame();
}

void OffscreenPanel::requestFrame()
{
    if (m_initialized && m_offscreen && !m_clock.isActive())
        m_clock.start();
}

void OffscreenPanel::resizeScene()
{
    if (!m_root)
        return;
    m_root->setSize(size());
    m_scene->setGeometry(0, 0, int(width()), int(height()));
    m_scene->contentItem()->setSize(size());
}

void OffscreenPanel::createTextures()
{
    m_ratio = window() ? window()->effectiveDevicePixelRatio() : 1.0;
    m_textureSize = (size() * m_ratio).toSize().expandedTo(QSize(1, 1));
    QOpenGLFunctions *gl = m_context->functions();
    if (m_textures[0])
        gl->glDeleteTextures(2, m_textures);
    gl->glGenTextures(2, m_textures);
    for (uint texture : m_textures) {
        gl->glBindTexture(GL_TEXTURE_2D, texture);
        gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        gl->glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        gl->glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, m_textureSize.width(), m_textureSize.height(), 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
    }
    m_front = -1;
    m_ready = -1;
}

void OffscreenPanel::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    if (newGeometry.size() == oldGeometry.size())
        return;
    if (!m_scene) {
        start();
        return;
    }
    resizeScene();
    if (m_initialized && m_context->makeCurrent(m_surface))
        createTextures();
    requestFrame();
}

// (In the window's scene the page is a child of this item, and resizeScene keeps it this item's size.)

void OffscreenPanel::renderFrame()
{
    // The panel's own clock: this runs whether or not the desktop is drawing the real window.
    if (!m_initialized || !m_offscreen || !m_context->makeCurrent(m_surface))
        return;
    // The real window learns its screen's scale only once it is on a screen; follow it.
    const qreal ratio = window() ? window()->effectiveDevicePixelRatio() : 1.0;
    if (!qFuzzyCompare(ratio, m_ratio) || (size() * ratio).toSize().expandedTo(QSize(1, 1)) != m_textureSize)
        createTextures();

    QElapsedTimer timer;
    timer.start();
    // Draw into the texture the window is not showing.
    const int back = m_front == 0 ? 1 : 0;
    QQuickRenderTarget target = QQuickRenderTarget::fromOpenGLTexture(m_textures[back], m_textureSize);
    target.setDevicePixelRatio(m_ratio);
    m_scene->setRenderTarget(target);
    m_control->beginFrame();
    m_control->polishItems();
    m_control->sync();
    m_control->render();
    m_control->endFrame();
    QOpenGLFunctions *gl = m_context->functions();
    gl->glBindFramebuffer(GL_FRAMEBUFFER, 0);
    gl->glFinish(); // the frame is whole before the window may show it
    m_ready = back;

    const quint64 us = quint64(timer.nsecsElapsed() / 1000);
    ++m_frames;
    m_frameUsSum += us;
    m_frameUsMax = qMax(m_frameUsMax, us);
    update(); // the real window shows the new frame the next time the desktop draws it
}

QSGNode *OffscreenPanel::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    // Runs while the window's own thread is held, so taking the finished frame here cannot race with drawing one.
    if (m_ready >= 0) {
        m_front = m_ready;
        m_ready = -1;
    }
    auto *node = static_cast<QSGSimpleTextureNode *>(oldNode);
    if (m_front < 0) {
        delete node;
        return nullptr;
    }
    if (!node) {
        node = new QSGSimpleTextureNode;
        node->setOwnsTexture(true);
        // One texture pixel per screen pixel: no smoothing, so text stays as sharp as the page drew it.
        node->setFiltering(QSGTexture::Nearest);
        m_shownTextureId = 0;
    }
    if (m_shownTextureId != m_textures[m_front]) {
        node->setTexture(QNativeInterface::QSGOpenGLTexture::fromNative(m_textures[m_front], window(), m_textureSize));
        m_shownTextureId = m_textures[m_front];
    }
    node->setRect(boundingRect());
    // OpenGL's textures start at the bottom; the window's rows start at the top.
    node->setTextureCoordinatesTransform(QSGSimpleTextureNode::MirrorVertically);
    node->markDirty(QSGNode::DirtyMaterial);
    return node;
}

void OffscreenPanel::forwardMouse(QEvent::Type type, const QPointF &position, const QPointF &global, Qt::MouseButton button,
                                  Qt::MouseButtons buttons, Qt::KeyboardModifiers modifiers, quint64 timestamp,
                                  const QPointingDevice *device)
{
    if (!m_scene)
        return;
    // The event keeps its time. The page counts double and triple clicks by the time between presses, so an event
    // with no time made every press look like the next click of the last one.
    // The scene gets its own pointer. A pointing device carries who has grabbed it, and that record is shared by
    // every window the device is used in: passing the real mouse on let the page inside the scene grab the real
    // mouse, so during a drag the real window sent moves straight to the page, in the real window's coordinates.
    // The page then believed the pointer was off by the panel's own place in the window.
    Q_UNUSED(device)
    QMouseEvent event(type, position, position, global, button, buttons, modifiers, m_scenePointer);
    event.setTimestamp(timestamp);
    QCoreApplication::sendEvent(m_scene, &event);
    if (type == QEvent::MouseMove) {
        // The page says what the pointer is over a moment after the move (a hand over a link, a bar over text).
        m_pointerAt = position;
        mirrorCursor();
        QTimer::singleShot(90, this, &OffscreenPanel::mirrorCursor);
        QTimer::singleShot(350, this, &OffscreenPanel::mirrorCursor);
    }
}

// The pointer's shape over the panel is the one the page gives it. The page lives in a scene of its own, which no
// pointer of the desktop's ever enters, so the shape is read from the scene's items under the point and worn here.
void OffscreenPanel::mirrorCursor()
{
    if (!m_scene)
        return;
    // The topmost item under the point that gives the pointer a shape of its own, as the desktop would find it
    // in a window: children before their parent, the ones drawn last first.
    // The whole pointer is worn, not only its shape: a page's own picture for the pointer (CSS `cursor: url(...)`) is a
    // picture with its hot spot.
    std::function<QCursor(QQuickItem *, const QPointF &)> under = [&under](QQuickItem *item, const QPointF &at) {
        QList<QQuickItem *> children = item->childItems();
        std::stable_sort(children.begin(), children.end(), [](QQuickItem *a, QQuickItem *b) { return a->z() < b->z(); });
        for (auto child = children.crbegin(); child != children.crend(); ++child) {
            if (!(*child)->isVisible())
                continue;
            const QPointF inside = item->mapToItem(*child, at);
            // (An item that does not clip may hold children that reach past it.)
            if (!(*child)->contains(inside) && (*child)->clip())
                continue;
            const QCursor found = under(*child, inside);
            if (found.shape() != Qt::ArrowCursor)
                return found;
        }
        return item->contains(at) ? item->cursor() : QCursor(Qt::ArrowCursor);
    };
    const QCursor found = under(m_scene->contentItem(), m_pointerAt);
    const QCursor worn = cursor();
    const bool picture = found.shape() == Qt::BitmapCursor;
    if (worn.shape() != found.shape()
        || (picture && (worn.pixmap().cacheKey() != found.pixmap().cacheKey() || worn.hotSpot() != found.hotSpot())))
        setCursor(found);
}

void OffscreenPanel::mousePressEvent(QMouseEvent *event)
{
    forceActiveFocus(Qt::MouseFocusReason);
    forwardMouse(event->type(), event->position(), event->globalPosition(), event->button(), event->buttons(), event->modifiers(),
                 event->timestamp(), event->pointingDevice());
    event->accept();
}

void OffscreenPanel::mouseMoveEvent(QMouseEvent *event)
{
    forwardMouse(event->type(), event->position(), event->globalPosition(), event->button(), event->buttons(), event->modifiers(),
                 event->timestamp(), event->pointingDevice());
    event->accept();
}

void OffscreenPanel::mouseReleaseEvent(QMouseEvent *event)
{
    forwardMouse(event->type(), event->position(), event->globalPosition(), event->button(), event->buttons(), event->modifiers(),
                 event->timestamp(), event->pointingDevice());
    event->accept();
}

void OffscreenPanel::hoverEnterEvent(QHoverEvent *event)
{
    // The pointer arriving over the panel is the page's first sight of it.
    forwardMouse(QEvent::MouseMove, event->position(), event->globalPosition(), Qt::NoButton, Qt::NoButton, event->modifiers(),
                 event->timestamp(), event->pointingDevice());
}

void OffscreenPanel::hoverLeaveEvent(QHoverEvent *)
{
    // Tell the page the pointer has gone, so links and buttons under it stop looking hovered.
    if (m_scene) {
        QEvent leave(QEvent::Leave);
        QCoreApplication::sendEvent(m_scene, &leave);
    }
}

void OffscreenPanel::hoverMoveEvent(QHoverEvent *event)
{
    forwardMouse(QEvent::MouseMove, event->position(), event->globalPosition(), Qt::NoButton, Qt::NoButton, event->modifiers(),
                 event->timestamp(), event->pointingDevice());
}

void OffscreenPanel::wheelEvent(QWheelEvent *event)
{
    if (m_scene) {
        QWheelEvent copy(event->position(), event->globalPosition(), event->pixelDelta(), event->angleDelta(), event->buttons(),
                         event->modifiers(), event->phase(), event->inverted(), event->source(), m_scenePointer);
        copy.setTimestamp(event->timestamp());
        QCoreApplication::sendEvent(m_scene, &copy);
    }
    event->accept();
}

void OffscreenPanel::forwardKey(QEvent::Type type, int key, Qt::KeyboardModifiers modifiers, const QString &text, bool repeat,
                                quint64 timestamp, quint32 scanCode, quint32 virtualKey, quint32 nativeModifiers)
{
    if (!m_scene)
        return;
    QKeyEvent event(type, key, modifiers, scanCode, virtualKey, nativeModifiers, text, repeat);
    event.setTimestamp(timestamp);
    QCoreApplication::sendEvent(m_scene, &event);
}

void OffscreenPanel::keyPressEvent(QKeyEvent *event)
{
    forwardKey(event->type(), event->key(), event->modifiers(), event->text(), event->isAutoRepeat(), event->timestamp(),
               event->nativeScanCode(), event->nativeVirtualKey(), event->nativeModifiers());
    event->accept();
}

void OffscreenPanel::keyReleaseEvent(QKeyEvent *event)
{
    keyPressEvent(event);
}

void OffscreenPanel::focusInEvent(QFocusEvent *event)
{
    QQuickItem::focusInEvent(event);
    // With the page in the window's own scene, the keyboard given to the panel (by a menu that closes, say) goes
    // on to the page beneath it, as it does to the page's scene in the other case below.
    if (!m_offscreen && m_root) {
        m_root->forceActiveFocus(event->reason());
        return;
    }
    // The scene is a window that is never shown, so it never becomes the active window by itself. Tell it when
    // the panel has the keyboard, or the page inside takes no keys and shows no text cursor.
    if (m_scene) {
        QFocusEvent focus(QEvent::FocusIn, event->reason());
        QCoreApplication::sendEvent(m_scene, &focus);
    }
}

void OffscreenPanel::focusOutEvent(QFocusEvent *event)
{
    QQuickItem::focusOutEvent(event);
    if (m_scene) {
        QFocusEvent focus(QEvent::FocusOut, event->reason());
        QCoreApplication::sendEvent(m_scene, &focus);
    }
}

// An input method (for Chinese, Japanese or Korean, or a compose key) sends what is being composed and what was
// chosen to the item that has the keyboard, and asks it where its text cursor is so the list of choices opens
// beside it. In the hidden scene that item is the page's, so both are passed on, and the cursor's place, which the
// page gives in the scene's pixels, is the same in this item's.
void OffscreenPanel::inputMethodEvent(QInputMethodEvent *event)
{
    QObject *target = m_offscreen && m_scene ? m_scene->focusObject() : nullptr;
    if (!target) {
        QQuickItem::inputMethodEvent(event);
        return;
    }
    std::unique_ptr<QInputMethodEvent> copy(event->clone());
    QCoreApplication::sendEvent(target, copy.get());
    event->setAccepted(copy->isAccepted());
}

QVariant OffscreenPanel::inputMethodQuery(Qt::InputMethodQuery query) const
{
    QObject *target = m_offscreen && m_scene ? m_scene->focusObject() : nullptr;
    if (!target)
        return QQuickItem::inputMethodQuery(query);
    QInputMethodQueryEvent asked(query);
    QCoreApplication::sendEvent(target, &asked);
    QVariant value = asked.value(query);
    auto *item = qobject_cast<QQuickItem *>(target);
    if (item && m_scene && value.typeId() == QMetaType::QRectF)
        value = item->mapRectToItem(m_scene->contentItem(), value.toRectF());
    else if (item && m_scene && value.typeId() == QMetaType::QRect)
        value = item->mapRectToItem(m_scene->contentItem(), QRectF(value.toRect())).toAlignedRect();
    return value;
}

// Something dragged over the panel from outside (words, files): in the hidden scene the page is reached by passing
// the drag on, at the same place, which is the same in the scene's pixels; what the page will do with it comes back.
bool OffscreenPanel::forwardDrag(QDropEvent *event)
{
    if (!m_scene)
        return false;
    const QPointF at = event->position();
    QEvent::Type type = event->type();
    bool taken = false;
    if (type == QEvent::DragEnter || type == QEvent::DragMove) {
        QDragMoveEvent passed(at.toPoint(), event->possibleActions(), event->mimeData(), event->buttons(), event->modifiers(), type);
        QCoreApplication::sendEvent(m_scene, &passed);
        taken = passed.isAccepted();
        if (taken)
            event->setDropAction(passed.dropAction());
    } else {
        QDropEvent passed(at, event->possibleActions(), event->mimeData(), event->buttons(), event->modifiers(), QEvent::Drop);
        QCoreApplication::sendEvent(m_scene, &passed);
        taken = passed.isAccepted();
        if (taken)
            event->setDropAction(passed.dropAction());
    }
    event->setAccepted(taken);
    return taken;
}

// The drag is kept over the panel whatever the page answers: the page answers each move a moment later, and a move
// turned down would end the drag here, so the drop would reach the page with nothing in it.
void OffscreenPanel::dragEnterEvent(QDragEnterEvent *event)
{
    if (!forwardDrag(event))
        event->acceptProposedAction();
}

void OffscreenPanel::dragMoveEvent(QDragMoveEvent *event)
{
    if (!forwardDrag(event))
        event->acceptProposedAction();
}

void OffscreenPanel::dragLeaveEvent(QDragLeaveEvent *event)
{
    if (m_scene) {
        QDragLeaveEvent passed;
        QCoreApplication::sendEvent(m_scene, &passed);
    }
    event->accept();
}

void OffscreenPanel::dropEvent(QDropEvent *event)
{
    forwardDrag(event);
}

// The helpers below stand in for a person's hand in checks. Their events are stamped from a running clock, as real
// ones are, a few milliseconds apart.
void OffscreenPanel::click(qreal x, qreal y)
{
    const QPointF at(x, y);
    quint64 now = quint64(m_testClock.elapsed());
    forwardMouse(QEvent::MouseMove, at, at, Qt::NoButton, Qt::NoButton, Qt::NoModifier, now, nullptr);
    forwardMouse(QEvent::MouseButtonPress, at, at, Qt::LeftButton, Qt::LeftButton, Qt::NoModifier, now + 8, nullptr);
    forwardMouse(QEvent::MouseButtonRelease, at, at, Qt::LeftButton, Qt::NoButton, Qt::NoModifier, now + 60, nullptr);
}

void OffscreenPanel::drag(qreal x1, qreal y1, qreal x2, qreal y2)
{
    // Spread over real time, one move every 16 milliseconds, the way a hand moves: the page takes a drag in
    // between its own frames, so a drag delivered all at once is not a drag it would ever see.
    const QPointF from(x1, y1), to(x2, y2);
    const auto stamp = [this] { return quint64(m_testClock.elapsed()); };
    forwardMouse(QEvent::MouseMove, from, from, Qt::NoButton, Qt::NoButton, Qt::NoModifier, stamp(), nullptr);
    forwardMouse(QEvent::MouseButtonPress, from, from, Qt::LeftButton, Qt::LeftButton, Qt::NoModifier, stamp() + 1, nullptr);
    const int steps = 12;
    for (int step = 1; step <= steps; ++step) {
        QTimer::singleShot(step * 16, this, [this, from, to, step, steps, stamp] {
            const QPointF at = from + (to - from) * (qreal(step) / steps);
            forwardMouse(QEvent::MouseMove, at, at, Qt::NoButton, Qt::LeftButton, Qt::NoModifier, stamp(), nullptr);
        });
    }
    QTimer::singleShot((steps + 2) * 16, this, [this, to, stamp] {
        forwardMouse(QEvent::MouseButtonRelease, to, to, Qt::LeftButton, Qt::NoButton, Qt::NoModifier, stamp(), nullptr);
    });
}

// The wheel as the desktop sends it to the real window: the pointer is moved to the place and the wheel turned by whole
// notches (120 units each), with the keys held that `modifiers` names.
void OffscreenPanel::hostWheel(int notches, qreal x, qreal y, int modifiers)
{
    if (!window())
        return;
    hostPointer(0, x, y);
    const QPointF scene = mapToScene(QPointF(x, y));
    const QPointF global = scene + QPointF(300, 200);
    QWheelEvent event(scene, global, QPoint(), QPoint(0, notches * 120), Qt::NoButton, Qt::KeyboardModifiers(modifiers), Qt::NoScrollPhase,
                      false, Qt::MouseEventNotSynthesized, QPointingDevice::primaryPointingDevice());
    event.setTimestamp(quint64(m_testClock.elapsed()));
    QCoreApplication::sendEvent(window(), &event);
}

void OffscreenPanel::hostPointer(int kind, qreal x, qreal y, int button, int modifiers)
{
    if (!window())
        return;
    const QPointF scene = mapToScene(QPointF(x, y));
    // A made-up place for the window on the screen: on Wayland a program is not told its real one either.
    const QPointF global = scene + QPointF(300, 200);
    const quint64 now = quint64(m_testClock.elapsed());
    const QEvent::Type type = kind == 1 ? QEvent::MouseButtonPress : kind == 2 ? QEvent::MouseButtonRelease : QEvent::MouseMove;
    const auto pressed = Qt::MouseButton(button);
    if (kind == 1)
        m_testButtons = pressed;
    else if (kind == 2)
        m_testButtons = Qt::NoButton;
    QMouseEvent event(type, scene, scene, global, kind == 0 ? Qt::NoButton : pressed, m_testButtons, Qt::KeyboardModifiers(modifiers),
                      QPointingDevice::primaryPointingDevice());
    event.setTimestamp(now);
    QCoreApplication::sendEvent(window(), &event);
}

// The keys a person's hand makes, sent to the real window as the desktop would send them, so the window's own
// delivery to the item that has the keyboard, this item's passing-on and the page's field are all exercised.
void OffscreenPanel::hostKey(int key, int modifiers, const QString &text)
{
    if (!window())
        return;
    const quint64 now = quint64(m_testClock.elapsed());
    const auto mods = Qt::KeyboardModifiers(modifiers);
    QKeyEvent press(QEvent::KeyPress, key, mods, text);
    press.setTimestamp(now);
    QCoreApplication::sendEvent(window(), &press);
    QKeyEvent release(QEvent::KeyRelease, key, mods, QString());
    release.setTimestamp(now + 20);
    QCoreApplication::sendEvent(window(), &release);
}

void OffscreenPanel::hostCompose(const QString &composing, const QString &chosen)
{
    QObject *target = window() ? window()->focusObject() : nullptr;
    if (!target)
        return;
    if (!composing.isEmpty()) {
        QInputMethodEvent shown(composing, { QInputMethodEvent::Attribute(QInputMethodEvent::Cursor, composing.size(), 1) });
        QCoreApplication::sendEvent(target, &shown);
    }
    QInputMethodEvent done;
    done.setCommitString(chosen);
    QCoreApplication::sendEvent(target, &done);
}

void OffscreenPanel::hostDrop(qreal x, qreal y, const QString &text, const QStringList &urls)
{
    if (!window())
        return;
    QMimeData data;
    if (!text.isEmpty())
        data.setText(text);
    if (!urls.isEmpty()) {
        QList<QUrl> list;
        for (const QString &url : urls)
            list << QUrl(url);
        data.setUrls(list);
    }
    const QPoint at = mapToScene(QPointF(x, y)).toPoint();
    const Qt::DropActions actions = Qt::CopyAction | Qt::MoveAction | Qt::LinkAction;
    QDragEnterEvent enter(at, actions, &data, Qt::LeftButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window(), &enter);
    // The page answers the drag a moment later, as it would while a hand moves it over the page.
    for (int i = 0; i < 3; ++i) {
        QDragMoveEvent move(at, actions, &data, Qt::LeftButton, Qt::NoModifier);
        QCoreApplication::sendEvent(window(), &move);
        QElapsedTimer waited;
        waited.start();
        while (waited.elapsed() < 120)
            QCoreApplication::processEvents(QEventLoop::AllEvents, 20);
    }
    QDropEvent drop(at, actions, &data, Qt::NoButton, Qt::NoModifier);
    QCoreApplication::sendEvent(window(), &drop);
}

void OffscreenPanel::hostType(const QString &text)
{
    for (const QChar ch : text) {
        const int key = ch.isLetter() ? ch.toUpper().unicode() : ch.unicode();
        hostKey(key, ch.isUpper() ? int(Qt::ShiftModifier) : 0, QString(ch));
    }
}

void OffscreenPanel::typeText(const QString &text)
{
    forceActiveFocus(Qt::OtherFocusReason);
    quint64 now = quint64(m_testClock.elapsed());
    for (const QChar ch : text) {
        const int key = ch.isLetter() ? ch.toUpper().unicode() : ch.unicode();
        const Qt::KeyboardModifiers mods = ch.isUpper() ? Qt::ShiftModifier : Qt::NoModifier;
        forwardKey(QEvent::KeyPress, key, mods, QString(ch), false, now, 0, 0, 0);
        forwardKey(QEvent::KeyRelease, key, mods, QString(), false, now + 20, 0, 0, 0);
        now += 40;
    }
}

void OffscreenPanel::wheel(int notches, qreal x, qreal y)
{
    if (!m_scene)
        return;
    const QPointF at(x, y);
    QWheelEvent event(at, at, QPoint(), QPoint(0, notches * 120), Qt::NoButton, Qt::NoModifier, Qt::NoScrollPhase, false,
                      Qt::MouseEventNotSynthesized, m_scenePointer);
    event.setTimestamp(quint64(m_testClock.elapsed()));
    QCoreApplication::sendEvent(m_scene, &event);
}

QVariant OffscreenPanel::tell(const QString &what, const QVariant &value)
{
    QVariant answer;
    if (m_root && m_root->metaObject()->indexOfMethod("told(QVariant,QVariant)") >= 0)
        QMetaObject::invokeMethod(m_root, "told", Q_RETURN_ARG(QVariant, answer), Q_ARG(QVariant, QVariant(what)), Q_ARG(QVariant, value));
    return answer;
}

QVariant OffscreenPanel::pageProperty(const QString &name) const
{
    return m_root ? m_root->property(name.toUtf8().constData()) : QVariant();
}

QVariantMap OffscreenPanel::stats() const
{
    QVariantMap map;
    map[QStringLiteral("frames")] = QVariant::fromValue<qulonglong>(m_frames);
    // The shape the pointer has over the panel now: "hand", "text", "arrow", or the shape's number.
    const Qt::CursorShape shape = cursor().shape();
    map[QStringLiteral("pointer")] = shape == Qt::PointingHandCursor ? QStringLiteral("hand") : shape == Qt::IBeamCursor ? QStringLiteral("text")
        : shape == Qt::ArrowCursor ? QStringLiteral("arrow") : QString::number(int(shape));
    map[QStringLiteral("frameUsMean")] = QVariant::fromValue<qulonglong>(m_frames ? m_frameUsSum / m_frames : 0);
    map[QStringLiteral("frameUsMax")] = QVariant::fromValue<qulonglong>(m_frameUsMax);
    map[QStringLiteral("hostEffectiveRatio")] = window() ? window()->effectiveDevicePixelRatio() : 0;
    map[QStringLiteral("hostRatio")] = window() ? window()->devicePixelRatio() : 0;
    map[QStringLiteral("sceneEffectiveRatio")] = m_scene ? m_scene->effectiveDevicePixelRatio() : 0;
    map[QStringLiteral("sceneRatio")] = m_scene ? m_scene->devicePixelRatio() : 0;
    map[QStringLiteral("ratio")] = m_ratio;
    map[QStringLiteral("drawingOffscreen")] = m_offscreen;
    map[QStringLiteral("switches")] = QVariant::fromValue<qulonglong>(m_switches);
    map[QStringLiteral("windowExposed")] = window() ? window()->isExposed() : false;
    // The app's windows that are up just now (the window itself, and any pop-up of the page's own).
    QVariantList up;
    for (QWindow *each : QGuiApplication::topLevelWindows())
        if (each->isVisible())
            up << QStringLiteral("%1 %2").arg(QString::fromLatin1(each->metaObject()->className())).arg(int(each->flags() & Qt::WindowType_Mask));
    map[QStringLiteral("windowsUp")] = up;
    QVariantList screens;
    for (const QScreen *screen : QGuiApplication::screens())
        screens << QStringLiteral("%1x%2 scale %3 at %4 Hz").arg(screen->size().width()).arg(screen->size().height()).arg(screen->devicePixelRatio()).arg(screen->refreshRate(), 0, 'f', 1);
    map[QStringLiteral("screens")] = screens;
    map[QStringLiteral("hostScreenHz")] = window() && window()->screen() ? window()->screen()->refreshRate() : 0;
    map[QStringLiteral("sceneScreenHz")] = m_scene && m_scene->screen() ? m_scene->screen()->refreshRate() : 0;
    map[QStringLiteral("textureWidth")] = m_textureSize.width();
    map[QStringLiteral("textureHeight")] = m_textureSize.height();
    return map;
}
