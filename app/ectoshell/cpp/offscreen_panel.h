#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QPointer>
#include <QtCore/QTimer>
#include <QtCore/QUrl>
#include <QtCore/QVariantMap>
#include <QtQml/qqmlregistration.h>
#include <QtQuick/QQuickItem>

class QOffscreenSurface;
class QOpenGLContext;
class QPointingDevice;
class QQuickRenderControl;
class QQuickWindow;

// A panel that draws on its own clock while the window is hidden, and the normal way while it is shown.
//
// While the desktop shows the window, the panel's page sits in the window's own scene: Qt draws it and passes it the
// mouse and keyboard as it does any item. While the window is not shown (on another desktop, minimized), the desktop
// stops asking the window for frames, and a page in the window's scene would stop with it. So the page is handed to a
// scene of its own that the panel draws on its own clock. The page and its browser processes never move; only
// which scene draws it changes.
//
// The panel's scene (a QML file, here the browser) lives in a Qt Quick window that is never shown. This item draws
// that scene into a texture whenever the scene changes, whether or not the desktop is drawing the real window, and
// shows that texture in the real window. No picture is copied: the graphics card draws the scene once.
class OffscreenPanel : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QUrl url READ url WRITE setUrl NOTIFY urlChanged)
    Q_PROPERTY(bool running READ running WRITE setRunning NOTIFY runningChanged)
    // "auto" follows the window (the default); "window" and "offscreen" hold one way, for checks.
    Q_PROPERTY(QString mode READ mode WRITE setMode NOTIFY modeChanged)
    Q_PROPERTY(bool drawingOffscreen READ drawingOffscreen NOTIFY drawingChanged)
    // While set, an Escape press that reaches the window is taken here and not passed on: the page is full screen, and
    // Qt's browser does not leave full screen on Escape by itself. `escapePressed` says it was pressed.
    Q_PROPERTY(bool takesEscape READ takesEscape WRITE setTakesEscape NOTIFY takesEscapeChanged)

public:
    explicit OffscreenPanel(QQuickItem *parent = nullptr);
    ~OffscreenPanel() override;

    QUrl source() const { return m_source; }
    void setSource(const QUrl &source);
    QUrl url() const { return m_url; }
    void setUrl(const QUrl &url);
    bool running() const { return m_running; }
    void setRunning(bool running);
    QString mode() const { return m_mode; }
    void setMode(const QString &mode);
    bool drawingOffscreen() const { return m_offscreen; }
    bool takesEscape() const { return m_takesEscape; }
    void setTakesEscape(bool takes);

    // For the test driver.
    Q_INVOKABLE void click(qreal x, qreal y);
    Q_INVOKABLE void drag(qreal x1, qreal y1, qreal x2, qreal y2);
    Q_INVOKABLE void wheel(int notches, qreal x, qreal y);
    Q_INVOKABLE void typeText(const QString &text);
    // The whole path a real pointer takes: events sent to the real window at the panel's place in it, so the
    // window's own delivery, this item's handlers and the passing-on are all exercised. `kind`: 0 move, 1 press,
    // 2 release. Coordinates are in the panel's pixels.
    Q_INVOKABLE void hostPointer(int kind, qreal x, qreal y, int button = 1, int modifiers = 0);
    // The wheel the same way: whole notches at a place, with the keys held that `modifiers` names (Qt's flags).
    Q_INVOKABLE void hostWheel(int notches, qreal x, qreal y, int modifiers = 0);
    // The same for the keyboard: a key, or the keys of some text, sent to the real window. `modifiers` are Qt's flags.
    Q_INVOKABLE void hostKey(int key, int modifiers, const QString &text);
    Q_INVOKABLE void hostType(const QString &text);
    // What an input method gives (words being composed, then the words chosen), sent to whatever has the keyboard
    // in the real window, as the desktop's input method sends them.
    Q_INVOKABLE void hostCompose(const QString &composing, const QString &chosen);
    // Something dropped at a place on the panel (words, and files by their addresses), dragged in from outside the
    // window: the drag's entering, its move and the drop are sent to the real window.
    Q_INVOKABLE void hostDrop(qreal x, qreal y, const QString &text, const QStringList &urls);
    Q_INVOKABLE QVariantMap stats() const;
    // A property of the page's own root item, by name (the Chart panel's page reports through its title).
    Q_INVOKABLE QVariant pageProperty(const QString &name) const;
    // Say something to the page: calls the page's own `told(what, value)` function and gives back its answer.
    // A page without that function hears nothing.
    Q_INVOKABLE QVariant tell(const QString &what, const QVariant &value);

Q_SIGNALS:
    void sourceChanged();
    void urlChanged();
    void runningChanged();
    void modeChanged();
    void drawingChanged();
    void takesEscapeChanged();
    void escapePressed();
    // The page said something: its own `said(what, text)` signal, passed on.
    void said(const QString &what, const QString &text);

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry) override;
    QSGNode *updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *data) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void hoverEnterEvent(QHoverEvent *event) override;
    void hoverMoveEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;
    void wheelEvent(QWheelEvent *event) override;
    void keyPressEvent(QKeyEvent *event) override;
    void keyReleaseEvent(QKeyEvent *event) override;
    void focusInEvent(QFocusEvent *event) override;
    void focusOutEvent(QFocusEvent *event) override;
    void inputMethodEvent(QInputMethodEvent *event) override;
    QVariant inputMethodQuery(Qt::InputMethodQuery query) const override;
    void dragEnterEvent(QDragEnterEvent *event) override;
    void dragMoveEvent(QDragMoveEvent *event) override;
    void dragLeaveEvent(QDragLeaveEvent *event) override;
    void dropEvent(QDropEvent *event) override;

private:
    void start();
    void resizeScene();
    void createTextures();
    void requestFrame();
    void renderFrame();
    void followHostScreen();
    // Put the page in the scene that should draw it now.
    void place();
    void watchWindow(QQuickWindow *window);
    bool eventFilter(QObject *watched, QEvent *event) override;
    void itemChange(ItemChange change, const ItemChangeData &value) override;
    // A drag over the page, passed to the scene; true when the page will take what is dragged.
    bool forwardDrag(QDropEvent *event);
    void forwardKey(QEvent::Type type, int key, Qt::KeyboardModifiers modifiers, const QString &text, bool repeat,
                    quint64 timestamp, quint32 scanCode, quint32 virtualKey, quint32 nativeModifiers);
    void forwardMouse(QEvent::Type type, const QPointF &position, const QPointF &global, Qt::MouseButton button,
                      Qt::MouseButtons buttons, Qt::KeyboardModifiers modifiers, quint64 timestamp,
                      const QPointingDevice *device);

    QUrl m_source;
    QUrl m_url;
    bool m_running = false;
    QString m_mode = QStringLiteral("auto");
    bool m_offscreen = true;
    bool m_takesEscape = false;
    // An Escape press was taken, so its release is taken too.
    bool m_escapeHeld = false;
    QPointer<QQuickWindow> m_watched;
    quint64 m_switches = 0;

    QOpenGLContext *m_context = nullptr;
    QOffscreenSurface *m_surface = nullptr;
    QQuickRenderControl *m_control = nullptr;
    QQuickWindow *m_scene = nullptr;
    QQuickItem *m_root = nullptr;
    // Where the pointer last was over the page, for giving this item the shape the page gives the pointer there.
    QPointF m_pointerAt;
    void mirrorCursor();
    QTimer m_clock;
    QPointingDevice *m_scenePointer = nullptr; // the scene's own pointer; see forwardMouse
    QElapsedTimer m_testClock; // stamps the events the check helpers make
    Qt::MouseButtons m_testButtons = Qt::NoButton;
    // Two textures: the scene is drawn into one while the window shows the other, so the window never samples a
    // half-drawn frame. `m_ready` is a finished frame the window has not picked up yet; -1 when there is none.
    uint m_textures[2] = {0, 0};
    int m_front = -1;
    int m_ready = -1;
    uint m_shownTextureId = 0;
    QSize m_textureSize;
    qreal m_ratio = 1.0;
    bool m_initialized = false;
    quint64 m_frames = 0;
    quint64 m_frameUsSum = 0;
    quint64 m_frameUsMax = 0;
};
