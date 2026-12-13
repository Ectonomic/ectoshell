#pragma once

#include <QtCore/QObject>
#include <QtCore/QPointer>
#include <QtCore/QString>
#include <QtCore/QVariantMap>
#include <QtGui/QWindow>
#include <QtQml/qqmlregistration.h>

class QDBusPendingCallWatcher;

// Sends a page to a printer through the desktop's own print dialog. The desktop offers printing to every app as a
// service on the session's message bus (the XDG desktop portal's `org.freedesktop.portal.Print`, which KDE, GNOME and
// the other desktops each answer with their own dialog). Two calls make a print: `PreparePrint` shows the dialog and
// answers with the paper the person chose and a token; the app then makes a PDF for that paper and hands the PDF's
// open file to `Print` with the token, and the desktop sends it to the printer. So the app links no print library of
// its own and draws no dialog.
//
// One print at a time: `prepare` while another is under way is refused (`busy`).
class PrintService : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged)

public:
    explicit PrintService(QObject *parent = nullptr);

    bool busy() const { return m_busy; }

    // Show the desktop's print dialog over `window`, titled for `title`. Answers with one of `prepared`, `canceled`
    // or `unavailable`.
    Q_INVOKABLE void prepare(QWindow *window, const QString &title);
    // Hand the PDF at `path` to the desktop to print with what the dialog chose, then delete the file. Answers `sent`.
    Q_INVOKABLE void send(const QString &path);
    // Give the print up (the PDF could not be made): the file at `path`, if any, is deleted.
    Q_INVOKABLE void drop(const QString &path);

Q_SIGNALS:
    void busyChanged();
    // The person chose to print. `path` is where the PDF is to be written (a file of the app's own, deleted after the
    // print), `paper` the paper's size as the browser names it (QPageSize's number; A4 where the desktop's paper is
    // none the browser knows), `landscape` which way the paper is turned, and `file` the address the person chose
    // when they asked the dialog for a file and not a printer ("" for a printer).
    void prepared(const QString &path, int paper, bool landscape, const QString &file);
    // The person closed the dialog without printing.
    void canceled();
    // This desktop has no print service (or the app was told to use none): nothing was shown.
    void unavailable();
    // The desktop took the PDF (`ok`), or said it could not print it.
    void sent(bool ok);

private Q_SLOTS:
    void answered(uint response, const QVariantMap &results);
    void exported(QWindow *window, const QString &handle);

private:
    void ask();
    void setBusy(bool busy);
    void finish();
    QString listen();

    enum class Step { None, Window, Dialog, Pdf, Printing };
    Step m_step = Step::None;
    bool m_busy = false;
    QString m_service;
    QPointer<QWindow> m_window;
    QString m_parent;
    QString m_title;
    QString m_request;
    quint32 m_token = 0;
    int m_count = 0;
};
