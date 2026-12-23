#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtGui/QWindow>
#include <QtQml/qqmlregistration.h>

// Tells the desktop that a window wants the person: the desktop marks the window (in KDE, the window's entry in a taskbar lights) until
// the person goes to the window. Nothing is raised and no keyboard is taken. A window the person is in is never marked.
//
// On Wayland a program has one way to ask: a request to be activated, which the desktop turns into a mark when the
// program may not come forward by itself. Qt makes that request (`QWindow::alert`). The desktop gives no way to take
// a mark back.
class WindowAttention : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QWindow *window READ window WRITE setWindow NOTIFY windowChanged)

public:
    explicit WindowAttention(QObject *parent = nullptr);

    QWindow *window() const { return m_window; }
    void setWindow(QWindow *window);

    // Mark the window, unless the person is in it.
    Q_INVOKABLE void ask();

Q_SIGNALS:
    void windowChanged();

private:
    void activeChanged();

    QPointer<QWindow> m_window;
    // The number Wayland gave the last thing the person did in the window before leaving it; 0 until a first leaving.
    quint32 m_leftAt = 0;
};
