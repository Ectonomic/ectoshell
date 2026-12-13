#include "print_service.h"

#include <QtCore/QDir>
#include <QtCore/QFile>
#include <QtCore/QStandardPaths>
#include <QtCore/QTimer>
#include <QtCore/QUuid>
#include <QtDBus/QDBusArgument>
#include <QtDBus/QDBusConnection>
#include <QtDBus/QDBusMessage>
#include <QtDBus/QDBusObjectPath>
#include <QtDBus/QDBusPendingCallWatcher>
#include <QtDBus/QDBusPendingReply>
#include <QtDBus/QDBusUnixFileDescriptor>
#include <QtGui/QGuiApplication>
#include <QtGui/QPageSize>

#include <KWaylandExtras>
#include <kwindowsystem_version.h>

// (KWindowSystem 6.28 renamed the calls that ask Wayland for a window's name; both spellings are kept so that an older
// one still builds.)
#define ECTO_TOPLEVEL_CALLS (KWINDOWSYSTEM_VERSION >= QT_VERSION_CHECK(6, 28, 0))

namespace {
const QString portalPath = QStringLiteral("/org/freedesktop/portal/desktop");
const QString printInterface = QStringLiteral("org.freedesktop.portal.Print");
const QString requestInterface = QStringLiteral("org.freedesktop.portal.Request");

// A map that came inside another map over the bus arrives still packed.
QVariantMap unpacked(const QVariant &value)
{
    if (value.canConvert<QDBusArgument>())
        return qdbus_cast<QVariantMap>(value.value<QDBusArgument>());
    return value.toMap();
}
}

PrintService::PrintService(QObject *parent) : QObject(parent)
{
    // Which service on the bus is asked. ECTOSHELL_PRINT_SERVICE names another one, or "none" for no printing
    // service at all. A run that is driven by a script (the checks) uses none unless it names one, so that no check
    // can open a print dialog on the desktop of the person running it.
    const QByteArray named = qgetenv("ECTOSHELL_PRINT_SERVICE");
    if (!named.isEmpty())
        m_service = named == "none" ? QString() : QString::fromLatin1(named);
    else if (!qEnvironmentVariableIsEmpty("ECTO_SCRIPT"))
        m_service = QString();
    else
        m_service = QStringLiteral("org.freedesktop.portal.Desktop");
#if !ECTO_TOPLEVEL_CALLS
    connect(KWaylandExtras::self(), &KWaylandExtras::windowExported, this, &PrintService::exported);
#endif
}

void PrintService::setBusy(bool busy)
{
    if (m_busy == busy)
        return;
    m_busy = busy;
    Q_EMIT busyChanged();
}

void PrintService::finish()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!m_request.isEmpty())
        bus.disconnect(QString(), m_request, requestInterface, QStringLiteral("Response"), this, SLOT(answered(uint, QVariantMap)));
    m_request.clear();
    m_step = Step::None;
    setBusy(false);
}

// The desktop answers a request with a signal from an object whose name the app can work out beforehand (the
// portal's Request rule: the caller's name on the bus and a word of the caller's choosing), so the app listens first
// and cannot miss an answer that comes before the call returns. Gives back the word.
QString PrintService::listen()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    const QString word = QStringLiteral("ectoshell%1").arg(++m_count);
    QString sender = bus.baseService().mid(1);
    sender.replace(QLatin1Char('.'), QLatin1Char('_'));
    m_request = QStringLiteral("/org/freedesktop/portal/desktop/request/%1/%2").arg(sender, word);
    bus.connect(QString(), m_request, requestInterface, QStringLiteral("Response"), this, SLOT(answered(uint, QVariantMap)));
    return word;
}

void PrintService::prepare(QWindow *window, const QString &title)
{
    if (m_busy)
        return;
    if (m_service.isEmpty() || !QDBusConnection::sessionBus().isConnected()) {
        Q_EMIT unavailable();
        return;
    }
    setBusy(true);
    m_window = window;
    m_title = title;
    m_parent.clear();
    m_token = 0;
    // The dialog is told which window it belongs to, so the desktop keeps it over that window. Under Wayland the
    // window's name for other programs has to be asked for; a desktop that never answers gets a dialog with no parent.
    const QString platform = QGuiApplication::platformName();
    if (window && window->isVisible() && platform.startsWith(QLatin1String("wayland"))) {
        m_step = Step::Window;
#if ECTO_TOPLEVEL_CALLS
        KWaylandExtras::exportToplevel(window).then(this, [this, window](const QString &handle) { exported(window, handle); });
#else
        KWaylandExtras::exportWindow(window);
#endif
        QTimer::singleShot(700, this, [this] {
            if (m_step == Step::Window)
                ask();
        });
        return;
    }
    if (window && window->isVisible() && platform == QLatin1String("xcb"))
        m_parent = QStringLiteral("x11:%1").arg(window->winId(), 0, 16);
    ask();
}

void PrintService::exported(QWindow *window, const QString &handle)
{
    if (m_step != Step::Window || window != m_window || handle.isEmpty())
        return;
    m_parent = QStringLiteral("wayland:") + handle;
    ask();
}

void PrintService::ask()
{
    m_step = Step::Dialog;
    QVariantMap options;
    options.insert(QStringLiteral("handle_token"), listen());
    options.insert(QStringLiteral("modal"), true);
    options.insert(QStringLiteral("supported_output_file_formats"), QStringList{QStringLiteral("pdf")});
    QDBusMessage call = QDBusMessage::createMethodCall(m_service, portalPath, printInterface, QStringLiteral("PreparePrint"));
    call << m_parent << m_title << QVariantMap() << QVariantMap() << options;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *done) {
        done->deleteLater();
        const QDBusPendingReply<QDBusObjectPath> reply = *done;
        // No such service, or one that does not print: the person is told nothing was shown.
        if (reply.isError() && m_step == Step::Dialog) {
            finish();
            Q_EMIT unavailable();
        }
    });
}

void PrintService::answered(uint response, const QVariantMap &results)
{
    if (m_step == Step::Dialog) {
        QDBusConnection::sessionBus().disconnect(QString(), m_request, requestInterface, QStringLiteral("Response"), this,
                                                 SLOT(answered(uint, QVariantMap)));
        m_request.clear();
        if (m_window)
#if ECTO_TOPLEVEL_CALLS
            KWaylandExtras::unexportToplevel(m_window);
#else
            KWaylandExtras::unexportWindow(m_window);
#endif
        // 0: the person chose to print. 1: they closed the dialog. Anything else: the dialog ended some other way.
        if (response != 0) {
            finish();
            Q_EMIT canceled();
            return;
        }
        m_token = results.value(QStringLiteral("token")).toUInt();
        const QVariantMap settings = unpacked(results.value(QStringLiteral("settings")));
        const QVariantMap setup = unpacked(results.value(QStringLiteral("page-setup")));
        const QSizeF sheet(setup.value(QStringLiteral("Width")).toDouble(), setup.value(QStringLiteral("Height")).toDouble());
        QPageSize::PageSizeId paper = QPageSize::A4;
        if (sheet.width() > 0 && sheet.height() > 0) {
            const QPageSize::PageSizeId known = QPageSize::id(sheet, QPageSize::Millimeter, QPageSize::FuzzyOrientationMatch);
            if (known != QPageSize::Custom)
                paper = known;
        }
        QString turned = setup.value(QStringLiteral("Orientation")).toString();
        if (turned.isEmpty())
            turned = settings.value(QStringLiteral("orientation")).toString();
        const bool landscape = turned.contains(QLatin1String("landscape"));
        const QString folder = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/print");
        QDir().mkpath(folder);
        m_step = Step::Pdf;
        Q_EMIT prepared(folder + QLatin1Char('/') + QUuid::createUuid().toString(QUuid::WithoutBraces) + QStringLiteral(".pdf"), int(paper),
                        landscape, settings.value(QStringLiteral("output-uri")).toString());
        return;
    }
    if (m_step == Step::Printing) {
        finish();
        Q_EMIT sent(response == 0);
    }
}

void PrintService::send(const QString &path)
{
    if (m_step != Step::Pdf)
        return;
    QFile pdf(path);
    if (!pdf.open(QIODevice::ReadOnly)) {
        QFile::remove(path);
        finish();
        Q_EMIT sent(false);
        return;
    }
    m_step = Step::Printing;
    QVariantMap options;
    options.insert(QStringLiteral("handle_token"), listen());
    options.insert(QStringLiteral("token"), m_token);
    QDBusMessage call = QDBusMessage::createMethodCall(m_service, portalPath, printInterface, QStringLiteral("Print"));
    // (The bus copies the open file to the desktop's side as the call is sent, so this side's file can be closed and
    // deleted once it has gone.)
    call << m_parent << m_title << QVariant::fromValue(QDBusUnixFileDescriptor(pdf.handle())) << options;
    auto *watcher = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(call), this);
    pdf.close();
    QFile::remove(path);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher *done) {
        done->deleteLater();
        const QDBusPendingReply<QDBusObjectPath> reply = *done;
        if (reply.isError() && m_step == Step::Printing) {
            finish();
            Q_EMIT sent(false);
        }
    });
}

void PrintService::drop(const QString &path)
{
    if (m_step != Step::Pdf)
        return;
    QFile::remove(path);
    finish();
}
