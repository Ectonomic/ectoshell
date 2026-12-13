#include "host_input.h"

#include <QtCore/QCoreApplication>
#include <QtGui/QMouseEvent>
#include <QtGui/QPointingDevice>

void HostInput::pointer(QWindow *target, int kind, qreal x, qreal y, int button)
{
    if (!target)
        return;
    const QPointF scene(x, y);
    // A made-up place for the window on the screen: on Wayland a program is not told its real one either.
    const QPointF global = scene + QPointF(300, 200);
    const QEvent::Type type = kind == 1 ? QEvent::MouseButtonPress : kind == 2 ? QEvent::MouseButtonRelease : QEvent::MouseMove;
    const Qt::MouseButton pressed = button == 2 ? Qt::RightButton : Qt::LeftButton;
    if (kind == 1)
        m_down = pressed;
    else if (kind == 2)
        m_down = Qt::NoButton;
    QMouseEvent event(type, scene, scene, global, kind == 0 ? Qt::NoButton : pressed, m_down, Qt::NoModifier, QPointingDevice::primaryPointingDevice());
    event.setTimestamp(quint64(m_clock.elapsed()));
    QCoreApplication::sendEvent(target, &event);
}
