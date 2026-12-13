#pragma once

#include <QtCore/QObject>
#include <QtCore/QString>
#include <QtCore/QStringList>
#include <QtCore/QTimer>
#include <QtCore/QVariantMap>
#include <QtQml/qqmlregistration.h>

class QMediaPlayer;
class QVideoSink;
class QVideoFrame;

// The still picture a video shows in a thumbnail: its first frame, kept as a file so that it is made once per video
// and not again each time the window opens. The frame is read with Qt Multimedia's own player into a video sink, so
// nothing is drawn, nothing plays and no sound is made, and a window that is hidden gets its picture as well as one
// that is shown.
//
// The files sit in the app's cache folder (`video-stills` under QStandardPaths::CacheLocation), named after the
// video's full path, size and time of last change: a video that is changed or replaced gets a new picture, and the
// picture of one that is gone is left to be cleared with the oldest (only the newest `keep` files are kept). Each file
// is a PNG at most `height` pixels tall that carries the video's length in milliseconds in its `duration` text.
//
// One video is read at a time; the rest wait their turn. A video that gives no frame within eight seconds is
// answered with `failed`.
class VideoStills : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    explicit VideoStills(QObject *parent = nullptr);

    // Ask for the still picture of the video at `path` (a local file). Answers `ready` or `failed` for that path,
    // once; a second ask while the first waits is answered with the first.
    Q_INVOKABLE void request(const QString &path);
    // Where the pictures are kept (for checks).
    Q_INVOKABLE QString folder() const;

    static constexpr int height = 400;
    static constexpr int keep = 500;

Q_SIGNALS:
    // `image` is the picture's file address (file:), `duration` the video's length in milliseconds (0 when the video
    // gives none), `aspect` its width over its height, and `from` says whether the picture was "made" now or found in
    // a "file" made before.
    void ready(const QString &path, const QString &image, qint64 duration, qreal aspect, const QString &from);
    void failed(const QString &path);

private:
    QString fileFor(const QString &path) const;
    bool answerFromFile(const QString &path);
    void next();
    void frame(const QVideoFrame &frame);
    void finish(bool ok);
    void prune();

    QMediaPlayer *m_player = nullptr;
    QVideoSink *m_sink = nullptr;
    QTimer m_patience;
    QStringList m_queue;
    QString m_now;
    bool m_pruned = false;
    // Counts the videos read, so that an event of a player let go is told from the one in use.
    quint64 m_turn = 0;
};
