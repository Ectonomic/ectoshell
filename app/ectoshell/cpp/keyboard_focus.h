#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtQml/qqmlregistration.h>
#include <QtQuick/QQuickItem>

// Which item has the keyboard because of the keyboard. A control that Tab reaches wears a ring (FocusRing.qml) only while
// its focus came from Tab, Shift+Tab, a shortcut or an arrow key's move along a strip, never from a press of the pointer or
// from the program putting the keyboard there. Qt Quick's plain items say which of their focus changes was which only in
// the focus event they are sent (Qt Quick Controls keep it as `visualFocus`; the app does not use Controls), so this
// watches those events for the whole app and keeps the item whose focus the keyboard gave.
class KeyboardFocus : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    // The item the keyboard moved the focus to, null while the focus is anywhere else.
    Q_PROPERTY(QQuickItem *item READ item NOTIFY changed)

public:
    explicit KeyboardFocus(QObject *parent = nullptr);

    QQuickItem *item() const { return m_item; }

Q_SIGNALS:
    void changed();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void setItem(QQuickItem *item);
    QPointer<QQuickItem> m_item;
};
