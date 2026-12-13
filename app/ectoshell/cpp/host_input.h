#pragma once

#include <QtCore/QElapsedTimer>
#include <QtCore/QObject>
#include <QtGui/QWindow>
#include <QtQml/qqmlregistration.h>

// For the test driver: real pointer events sent to one of the app's windows, at a place in that window's own
// pixels, whether or not the window holds a terminal. (TerminalView has the same for the window its terminal is
// in; a window with no shell has no terminal to ask.) Nothing here reaches the desktop.
class HostInput : public QObject
{
    Q_OBJECT
    QML_ELEMENT

public:
    explicit HostInput(QObject *parent = nullptr) : QObject(parent) { m_clock.start(); }

    // kind 0 moves, 1 presses, 2 lets go; button 1 is the primary one, 2 the secondary.
    Q_INVOKABLE void pointer(QWindow *target, int kind, qreal x, qreal y, int button = 1);

private:
    QElapsedTimer m_clock;
    Qt::MouseButtons m_down = Qt::NoButton;
};
