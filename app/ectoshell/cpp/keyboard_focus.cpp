#include "keyboard_focus.h"

#include <QtCore/QEvent>
#include <QtGui/QFocusEvent>
#include <QtGui/QGuiApplication>

KeyboardFocus::KeyboardFocus(QObject *parent) : QObject(parent)
{
    qGuiApp->installEventFilter(this);
}

void KeyboardFocus::setItem(QQuickItem *item)
{
    if (m_item == item)
        return;
    m_item = item;
    Q_EMIT changed();
}

bool KeyboardFocus::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() != QEvent::FocusIn && event->type() != QEvent::FocusOut)
        return false;
    auto *item = qobject_cast<QQuickItem *>(watched);
    if (!item)
        return false;
    const Qt::FocusReason reason = static_cast<QFocusEvent *>(event)->reason();
    // A window being given or losing the keyboard moves nothing inside it: what the keyboard had stays as it was.
    if (reason == Qt::ActiveWindowFocusReason || reason == Qt::PopupFocusReason)
        return false;
    if (event->type() == QEvent::FocusOut) {
        if (m_item == item)
            setItem(nullptr);
        return false;
    }
    const bool byKeyboard = reason == Qt::TabFocusReason || reason == Qt::BacktabFocusReason || reason == Qt::ShortcutFocusReason;
    setItem(byKeyboard ? item : nullptr);
    return false;
}
