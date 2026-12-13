#include "press_outside.h"

#include <QtCore/QEvent>
#include <QtGui/QGuiApplication>
#include <QtGui/QMouseEvent>

PressOutside::PressOutside(QObject *parent) : QObject(parent) {}

void PressOutside::setWindow(QQuickWindow *window)
{
    if (m_window == window)
        return;
    m_window = window;
    Q_EMIT changed();
}

void PressOutside::setWatching(bool watching)
{
    if (m_watching == watching)
        return;
    m_watching = watching;
    // The whole app is watched only while there is something to close.
    if (watching)
        qGuiApp->installEventFilter(this);
    else
        qGuiApp->removeEventFilter(this);
    Q_EMIT changed();
}

bool PressOutside::eventFilter(QObject *watched, QEvent *event)
{
    if (!m_watching || event->type() != QEvent::MouseButtonPress)
        return false;
    // Presses are looked at where they reach a window, before the window hands them to what it shows.
    auto *window = qobject_cast<QWindow *>(watched);
    if (!window)
        return false;
    if (window == m_window) {
        const QPointF at = static_cast<QMouseEvent *>(event)->position();
        if (QRectF(0, 0, window->width(), window->height()).contains(at))
            return false;
    }
    // Told once this press is done with, so whoever listens can close a window from it.
    QMetaObject::invokeMethod(this, &PressOutside::pressed, Qt::QueuedConnection);
    return true;
}
