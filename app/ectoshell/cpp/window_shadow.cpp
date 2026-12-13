#include "window_shadow.h"

#include <KWindowShadow>

#include <QtCore/QEvent>
#include <QtCore/QMargins>
#include <QtGui/QImage>

#include <cmath>

namespace {
// How far the shadow reaches past each edge of the window. More below than above: the light is from above.
constexpr int Left = 48, Right = 48, Top = 28, Bottom = 84;
// How much of the shadow's picture lies under the window at each corner, so the corners can curve.
constexpr int Under = 64;

// Distance from a point to a rounded rectangle; negative inside it.
qreal outside(qreal px, qreal py, const QRectF &r, qreal radius)
{
    const qreal qx = std::abs(px - r.center().x()) - (r.width() / 2 - radius);
    const qreal qy = std::abs(py - r.center().y()) - (r.height() / 2 - radius);
    const qreal ox = qMax(qx, 0.0), oy = qMax(qy, 0.0);
    return std::sqrt(ox * ox + oy * oy) + qMin(qMax(qx, qy), 0.0) - radius;
}

// The whole shadow of a small stand-in window, from which the eight tiles are cut. The mock's .win has two parts
// worth drawing at a desktop's scale: a thin dark outline hugging the edge (0 0 0 1px, 55 percent black), and a
// wide soft shadow that sits lower than the window (0 24px 60px -20px, 38 percent).
QImage shadowPicture(int radius)
{
    const QRectF window(Left, Top, 2 * Under, 2 * Under);
    const QRectF soft = window.adjusted(20, 20 + 24, -20, -20 + 24);
    const qreal sigma = 30; // a 60 pixel blur
    QImage image(Left + 2 * Under + Right, Top + 2 * Under + Bottom, QImage::Format_ARGB32_Premultiplied);
    image.fill(Qt::transparent);
    for (int y = 0; y < image.height(); ++y) {
        QRgb *line = reinterpret_cast<QRgb *>(image.scanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            const qreal px = x + 0.5, py = y + 0.5;
            const qreal edge = outside(px, py, window, radius);
            if (edge <= -1)
                continue; // under the window: never seen
            const qreal outline = 0.55 * qBound(0.0, edge + 0.5, 1.0) * qBound(0.0, 1.5 - edge, 1.0);
            const qreal blur = 0.38 * 0.5 * std::erfc(outside(px, py, soft, qMax(radius - 4, 0)) / (sigma * M_SQRT2));
            const qreal alpha = 1.0 - (1.0 - outline) * (1.0 - blur);
            line[x] = qRgba(0, 0, 0, qBound(0, int(alpha * 255 + 0.5), 255)); // black, so premultiplied is the same
        }
    }
    return image;
}

KWindowShadowTile::Ptr tile(const QImage &picture, const QRect &part)
{
    auto t = KWindowShadowTile::Ptr::create();
    t->setImage(picture.copy(part));
    t->create();
    return t;
}
}

WindowShadow::WindowShadow(QObject *parent)
    : QObject(parent)
{
}

WindowShadow::~WindowShadow()
{
    if (m_shadow)
        m_shadow->destroy();
}

void WindowShadow::setWindow(QQuickWindow *window)
{
    if (m_window == window)
        return;
    if (m_window)
        m_window->removeEventFilter(this);
    m_window = window;
    if (m_window)
        m_window->installEventFilter(this);
    apply();
    Q_EMIT changed();
}

void WindowShadow::setRadius(int radius)
{
    if (m_radius == radius)
        return;
    m_radius = radius;
    apply();
    Q_EMIT changed();
}

void WindowShadow::setEnabled(bool enabled)
{
    if (m_enabled == enabled)
        return;
    m_enabled = enabled;
    apply();
    Q_EMIT changed();
}

bool WindowShadow::eventFilter(QObject *watched, QEvent *event)
{
    // The desktop can take a shadow only for a window it knows, so it is handed over once the window has its
    // surface, and again whenever that surface is made anew.
    if (watched == m_window && (event->type() == QEvent::PlatformSurface || event->type() == QEvent::Show))
        QMetaObject::invokeMethod(this, &WindowShadow::apply, Qt::QueuedConnection);
    return QObject::eventFilter(watched, event);
}

void WindowShadow::apply()
{
    if (m_shadow) {
        m_shadow->destroy();
        m_shadow->deleteLater();
        m_shadow = nullptr;
    }
    if (!m_window || !m_enabled || !m_window->handle() || !m_window->isVisible())
        return;

    const QImage picture = shadowPicture(m_radius);
    const int w = picture.width(), h = picture.height();
    const int cornerW = Left + Under, cornerH = Top + Under;
    const int farW = Right + Under, farH = Bottom + Under;
    m_shadow = new KWindowShadow(this);
    m_shadow->setTopLeftTile(tile(picture, QRect(0, 0, cornerW, cornerH)));
    m_shadow->setTopTile(tile(picture, QRect(cornerW, 0, 1, cornerH)));
    m_shadow->setTopRightTile(tile(picture, QRect(w - farW, 0, farW, cornerH)));
    m_shadow->setRightTile(tile(picture, QRect(w - farW, cornerH, farW, 1)));
    m_shadow->setBottomRightTile(tile(picture, QRect(w - farW, h - farH, farW, farH)));
    m_shadow->setBottomTile(tile(picture, QRect(cornerW, h - farH, 1, farH)));
    m_shadow->setBottomLeftTile(tile(picture, QRect(0, h - farH, cornerW, farH)));
    m_shadow->setLeftTile(tile(picture, QRect(0, cornerH, cornerW, 1)));
    m_shadow->setPadding(QMargins(Left, Top, Right, Bottom));
    m_shadow->setWindow(m_window);
    if (!m_shadow->create())
        qWarning("WindowShadow: the desktop did not take the window's shadow");
}
