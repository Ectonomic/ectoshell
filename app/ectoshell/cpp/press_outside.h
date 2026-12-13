#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtQml/qqmlregistration.h>
#include <QtQuick/QQuickWindow>

// Tells a pop-up that a button was pressed anywhere in the app but on it: in another of the app's windows, or
// (where the desktop hands every press to the open pop-up) at a place past the pop-up's own edges. The press is
// taken: it closes the pop-up and does nothing else, as a press beside a menu does anywhere on the desktop.
class PressOutside : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickWindow *window READ window WRITE setWindow NOTIFY changed)
    Q_PROPERTY(bool watching READ watching WRITE setWatching NOTIFY changed)

public:
    explicit PressOutside(QObject *parent = nullptr);

    QQuickWindow *window() const { return m_window; }
    void setWindow(QQuickWindow *window);
    bool watching() const { return m_watching; }
    void setWatching(bool watching);

Q_SIGNALS:
    void changed();
    void pressed();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    QPointer<QQuickWindow> m_window;
    bool m_watching = false;
};
