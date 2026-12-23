#include "window_attention.h"

#include <KWaylandExtras>
#include <KWindowSystem>
#include <kwindowsystem_version.h>

WindowAttention::WindowAttention(QObject *parent) : QObject(parent) {}

void WindowAttention::setWindow(QWindow *window)
{
    if (m_window == window)
        return;
    if (m_window)
        disconnect(m_window, nullptr, this, nullptr);
    m_window = window;
    if (m_window)
        connect(m_window, &QWindow::activeChanged, this, &WindowAttention::activeChanged);
    Q_EMIT windowChanged();
}

void WindowAttention::activeChanged()
{
    if (m_window && !m_window->isActive() && KWindowSystem::isPlatformWayland())
        m_leftAt = KWaylandExtras::lastInputSerial(m_window);
}

void WindowAttention::ask()
{
    if (!m_window || !m_window->isVisible() || m_window->isActive())
        return;
    // A link opened in the browser leaves the desktop with a permission to come forward that was asked in this app's name,
    // and KWin takes the app's name alone for enough until the person next presses a key or a button (`mayActivate` in KWin's
    // activation.cpp): Claude finishing while the person reads that page would bring this window over it. So a permission that names
    // no app is asked for first, and takes that one's place. KWin gives it only if nothing was pressed since this window
    // was left, which is the only time the old one counts. The permission itself is not used.
    if (m_leftAt != 0 && KWindowSystem::isPlatformWayland()) {
#if KWINDOWSYSTEM_VERSION >= QT_VERSION_CHECK(6, 19, 0)
        (void)KWaylandExtras::xdgActivationToken(m_window, m_leftAt, QString());
#else
        KWaylandExtras::requestXdgActivationToken(m_window, m_leftAt, QString());
#endif
    }
    m_window->alert(0);
}
