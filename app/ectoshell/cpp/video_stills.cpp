#include "video_stills.h"

#include <QtCore/QCryptographicHash>
#include <QtCore/QDateTime>
#include <QtCore/QDir>
#include <QtCore/QFileInfo>
#include <QtCore/QStandardPaths>
#include <QtCore/QUrl>
#include <QtGui/QImage>
#include <QtGui/QImageReader>
#include <QtGui/QImageWriter>
#include <QtMultimedia/QMediaPlayer>
#include <QtMultimedia/QVideoFrame>
#include <QtMultimedia/QVideoSink>

VideoStills::VideoStills(QObject *parent)
    : QObject(parent)
{
    m_patience.setSingleShot(true);
    m_patience.setInterval(8000);
    connect(&m_patience, &QTimer::timeout, this, [this] { finish(false); });
}

QString VideoStills::folder() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/video-stills");
}

QString VideoStills::fileFor(const QString &path) const
{
    const QFileInfo info(path);
    if (!info.isFile())
        return {};
    const QByteArray key = info.absoluteFilePath().toUtf8() + '\n' + QByteArray::number(info.size()) + '\n'
        + QByteArray::number(info.lastModified().toMSecsSinceEpoch());
    return folder() + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(key, QCryptographicHash::Sha1).toHex())
        + QStringLiteral(".png");
}

bool VideoStills::answerFromFile(const QString &path)
{
    const QString file = fileFor(path);
    if (file.isEmpty())
        return false;
    QImageReader reader(file);
    const QSize size = reader.size();
    if (!size.isValid() || size.height() <= 0)
        return false;
    const qint64 duration = reader.text(QStringLiteral("duration")).toLongLong();
    // Seen again: the file goes to the back of the line for clearing.
    QFile(file).setFileTime(QDateTime::currentDateTime(), QFileDevice::FileModificationTime);
    Q_EMIT ready(path, QUrl::fromLocalFile(file).toString(), duration, qreal(size.width()) / size.height(),
                 QStringLiteral("file"));
    return true;
}

void VideoStills::request(const QString &path)
{
    if (path.isEmpty() || path == m_now || m_queue.contains(path))
        return;
    if (answerFromFile(path))
        return;
    if (!QFileInfo(path).isFile()) {
        Q_EMIT failed(path);
        return;
    }
    m_queue.append(path);
    next();
}

void VideoStills::next()
{
    if (!m_now.isEmpty() || m_queue.isEmpty())
        return;
    m_now = m_queue.takeFirst();
    // A player of its own for each video: a player's events are queued, and one handed a second address while it was
    // still busy with the first sent the first's events (its loading, its frames) as if they were the second's. Every
    // event below is taken only from the player and sink of the video being read now.
    auto *player = new QMediaPlayer(this);
    auto *sink = new QVideoSink(player);
    m_player = player;
    m_sink = sink;
    const quint64 turn = ++m_turn;
    // No audio output is given, so the player makes no sound and opens no speaker.
    player->setVideoSink(sink);
    connect(sink, &QVideoSink::videoFrameChanged, this, [this, turn](const QVideoFrame &shown) {
        if (turn == m_turn && !m_now.isEmpty())
            frame(shown);
    });
    connect(player, &QMediaPlayer::mediaStatusChanged, this, [this, player, turn](QMediaPlayer::MediaStatus status) {
        if (turn != m_turn || m_now.isEmpty())
            return;
        // Held at its start: a pause on loaded media hands the sink the first frame without playing it.
        if (status == QMediaPlayer::LoadedMedia && player->playbackState() == QMediaPlayer::StoppedState)
            player->pause();
        else if (status == QMediaPlayer::InvalidMedia)
            finish(false);
    });
    connect(player, &QMediaPlayer::errorOccurred, this, [this, turn] {
        if (turn == m_turn && !m_now.isEmpty())
            finish(false);
    });
    m_patience.start();
    player->setSource(QUrl::fromLocalFile(m_now));
}

void VideoStills::frame(const QVideoFrame &frame)
{
    if (m_now.isEmpty() || !frame.isValid())
        return;
    QImage image = frame.toImage();
    if (image.isNull() || image.height() <= 0)
        return;
    if (image.height() > height)
        image = image.scaledToHeight(height, Qt::SmoothTransformation);
    image = image.convertToFormat(QImage::Format_RGB32);
    const QString path = m_now;
    const QString file = fileFor(path);
    const qint64 duration = m_player->duration();
    QDir().mkpath(folder());
    // Written beside its place and then moved in, so a file found there is always whole.
    const QString part = file + QStringLiteral(".part");
    QImageWriter writer(part, "png");
    writer.setText(QStringLiteral("duration"), QString::number(duration));
    const bool written = !file.isEmpty() && writer.write(image);
    if (written) {
        QFile::remove(file);
        QFile::rename(part, file);
    } else {
        QFile::remove(part);
    }
    const qreal aspect = qreal(image.width()) / image.height();
    finish(true);
    Q_EMIT ready(path, written ? QUrl::fromLocalFile(file).toString() : QString(), duration, aspect, QStringLiteral("made"));
    if (written && !m_pruned) {
        m_pruned = true;
        prune();
    }
}

void VideoStills::finish(bool ok)
{
    if (m_now.isEmpty())
        return;
    const QString path = m_now;
    m_now.clear();
    m_patience.stop();
    if (m_player) {
        m_player->stop();
        m_player->deleteLater();
        m_player = nullptr;
        ++m_turn;
        m_sink = nullptr;
    }
    if (!ok)
        Q_EMIT failed(path);
    QTimer::singleShot(0, this, &VideoStills::next);
}

void VideoStills::prune()
{
    QDir dir(folder());
    const QFileInfoList files = dir.entryInfoList({QStringLiteral("*.png")}, QDir::Files, QDir::Time);
    for (qsizetype i = keep; i < files.size(); i++)
        QFile::remove(files[i].absoluteFilePath());
}
