#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtQml/qqmlregistration.h>
#include <QtQuick/QQuickWindow>

class KWindowShadow;

// The window's shadow (the mock's .win: a wide soft shadow below, and a thin dark outline). A window that draws
// its own title bar gets no shadow from the desktop unless it hands one over; this does, through KDE's own
// KWindowShadow, so the desktop draws it outside the window. No shadow while the window fills the screen.
class WindowShadow : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QQuickWindow *window READ window WRITE setWindow NOTIFY changed)
    Q_PROPERTY(int radius READ radius WRITE setRadius NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)

public:
    explicit WindowShadow(QObject *parent = nullptr);
    ~WindowShadow() override;

    QQuickWindow *window() const { return m_window; }
    void setWindow(QQuickWindow *window);
    int radius() const { return m_radius; }
    void setRadius(int radius);
    bool enabled() const { return m_enabled; }
    void setEnabled(bool enabled);

Q_SIGNALS:
    void changed();

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    void apply();

    QPointer<QQuickWindow> m_window;
    int m_radius = 10;
    bool m_enabled = true;
    KWindowShadow *m_shadow = nullptr;
};
