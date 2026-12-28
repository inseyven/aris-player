// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "mediasession.h"
#include "mpvplayer.h"
#include "thumbnailer.h"

#include <QBuffer>
#include <QCoreApplication>
#include <QFileInfo>
#include <QPointer>
#include <QThreadPool>
#include <QUrl>
#include <QWindow>

#include <atomic>
#include <cmath>

// ---------------------------------------------------------------------------
// Linux: MPRIS (org.mpris.MediaPlayer2) on the session bus
// ---------------------------------------------------------------------------
#include <QDBusAbstractAdaptor>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDir>
#include <QGuiApplication>
#include <QStandardPaths>

namespace {

class MprisRoot : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2")
    Q_PROPERTY(bool CanQuit READ canQuit)
    Q_PROPERTY(bool CanRaise READ canRaise)
    Q_PROPERTY(bool HasTrackList READ hasTrackList)
    Q_PROPERTY(QString Identity READ identity)
    Q_PROPERTY(QString DesktopEntry READ desktopEntry)
    Q_PROPERTY(QStringList SupportedUriSchemes READ uriSchemes)
    Q_PROPERTY(QStringList SupportedMimeTypes READ mimeTypes)

public:
    explicit MprisRoot(QObject *parent) : QDBusAbstractAdaptor(parent) {}
    bool canQuit() const { return true; }
    bool canRaise() const { return true; }
    bool hasTrackList() const { return false; }
    QString identity() const { return QStringLiteral("Aris Player"); }
    QString desktopEntry() const { return QStringLiteral("aris"); }
    QStringList uriSchemes() const { return {QStringLiteral("file"), QStringLiteral("http"), QStringLiteral("https")}; }
    QStringList mimeTypes() const { return {QStringLiteral("video/mp4"), QStringLiteral("video/x-matroska"), QStringLiteral("audio/mpeg"), QStringLiteral("audio/flac")}; }

public slots:
    void Raise()
    {
        for (QWindow *w : QGuiApplication::topLevelWindows())
            if (w->isVisible() && !w->transientParent()) {
                w->showNormal();
                w->raise();
                w->requestActivate();
            }
    }
    void Quit() { QCoreApplication::quit(); }
};

class MprisPlayer : public QDBusAbstractAdaptor
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.mpris.MediaPlayer2.Player")
    Q_PROPERTY(QString PlaybackStatus READ playbackStatus)
    Q_PROPERTY(QVariantMap Metadata READ metadata)
    Q_PROPERTY(qlonglong Position READ position)
    Q_PROPERTY(double Volume READ volume WRITE setVolume)
    Q_PROPERTY(double Rate READ rate WRITE setRate)
    Q_PROPERTY(double MinimumRate READ minimumRate)
    Q_PROPERTY(double MaximumRate READ maximumRate)
    Q_PROPERTY(bool CanGoNext READ canControl)
    Q_PROPERTY(bool CanGoPrevious READ canControl)
    Q_PROPERTY(bool CanPlay READ canControl)
    Q_PROPERTY(bool CanPause READ canControl)
    Q_PROPERTY(bool CanSeek READ canSeek)
    Q_PROPERTY(bool CanControl READ canControl)

public:
    MprisPlayer(MpvPlayer *player, QObject *parent) : QDBusAbstractAdaptor(parent), m_player(player) {}

    QString playbackStatus() const
    {
        return m_player->idle() ? QStringLiteral("Stopped") : (m_player->paused() ? QStringLiteral("Paused") : QStringLiteral("Playing"));
    }
    QVariantMap metadata() const
    {
        QVariantMap m;
        if (m_player->idle()) {
            m.insert(QStringLiteral("mpris:trackid"), QVariant::fromValue(QDBusObjectPath("/org/mpris/MediaPlayer2/TrackList/NoTrack")));
            return m;
        }
        m.insert(QStringLiteral("mpris:trackid"), QVariant::fromValue(QDBusObjectPath(QStringLiteral("/org/aris/track/%1").arg(m_track))));
        m.insert(QStringLiteral("xesam:title"), m_player->title());
        if (!m_player->artist().isEmpty())
            m.insert(QStringLiteral("xesam:artist"), QStringList{m_player->artist()});
        if (!m_player->album().isEmpty())
            m.insert(QStringLiteral("xesam:album"), m_player->album());
        if (m_player->duration() > 0)
            m.insert(QStringLiteral("mpris:length"), qlonglong(m_player->duration() * 1e6));
        if (!artUrl.isEmpty())
            m.insert(QStringLiteral("mpris:artUrl"), artUrl);
        const QUrl url = m_player->url();
        if (url.isValid())
            m.insert(QStringLiteral("xesam:url"), url.toString());
        return m;
    }
    qlonglong position() const { return qlonglong(m_player->time() * 1e6); }
    double volume() const { return m_player->volume(); }
    void setVolume(double v) { m_player->setVolume(qBound(0.0, v, m_player->maxVolume())); }
    double rate() const { return m_player->speed(); }
    void setRate(double r) { if (r > 0) m_player->setSpeed(r); }
    double minimumRate() const { return 0.25; }
    double maximumRate() const { return 4.0; }
    bool canControl() const { return true; }
    bool canSeek() const { return m_player->seekable(); }

    void nextTrack() { ++m_track; }
    QString artUrl;

    void notify(const QStringList &names)
    {
        QVariantMap changed;
        for (const QString &n : names)
            changed.insert(n, property(n.toLatin1().constData()));
        QDBusMessage signal = QDBusMessage::createSignal(QStringLiteral("/org/mpris/MediaPlayer2"),
                                                         QStringLiteral("org.freedesktop.DBus.Properties"),
                                                         QStringLiteral("PropertiesChanged"));
        signal << QStringLiteral("org.mpris.MediaPlayer2.Player") << changed << QStringList();
        QDBusConnection::sessionBus().send(signal);
    }

public slots:
    void Next() { m_player->next(); }
    void Previous() { m_player->previous(); }
    void Pause() { m_player->setPaused(true); }
    void PlayPause() { m_player->togglePause(); }
    void Stop() { m_player->stop(); }
    void Play() { m_player->setPaused(false); }
    void Seek(qlonglong offset) { m_player->seekRelative(double(offset) / 1e6); }
    void SetPosition(const QDBusObjectPath &, qlonglong position) { m_player->jumpTo(double(position) / 1e6); }
    void OpenUri(const QString &uri) { m_player->openExternal({QUrl(uri)}); }

signals:
    void Seeked(qlonglong position);

private:
    MpvPlayer *m_player;
    int m_track = 0;
};

} // namespace

struct MediaSession::Backend
{
    QObject *object = nullptr;
    MprisPlayer *player = nullptr;
    bool registered = false;
};

MediaSession::MediaSession(MpvPlayer *player, QObject *parent)
    : QObject(parent)
    , m_player(player)
    , d(std::make_unique<Backend>())
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    d->object = new QObject(this);
    new MprisRoot(d->object);
    d->player = new MprisPlayer(player, d->object);
    if (!bus.registerObject(QStringLiteral("/org/mpris/MediaPlayer2"), d->object))
        return;
    // one name per process (a second instance is only a forwarder)
    d->registered = bus.registerService(QStringLiteral("org.mpris.MediaPlayer2.aris"))
                    || bus.registerService(QStringLiteral("org.mpris.MediaPlayer2.aris.instance%1").arg(QCoreApplication::applicationPid()));

    connect(player, &MpvPlayer::pausedChanged, this, &MediaSession::updateStatus);
    connect(player, &MpvPlayer::idleChanged, this, &MediaSession::updateStatus);
    connect(player, &MpvPlayer::metadataChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::tracksChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::coverChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::durationChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::fileLoaded, this, [this] { d->player->nextTrack(); scheduleMetadata(); });
    connect(player, &MpvPlayer::volumeChanged, this, [this] { d->player->notify({QStringLiteral("Volume")}); });
    m_metadataTimer.setSingleShot(true);
    m_metadataTimer.setInterval(250);
    connect(&m_metadataTimer, &QTimer::timeout, this, &MediaSession::updateMetadata);
    // seeks: players and widgets interpolate between them
    double last = 0;
    connect(player, &MpvPlayer::timeChanged, this, [this, last]() mutable {
        const double now = m_player->time();
        if (std::abs(now - last) > 2.0)
            emit d->player->Seeked(qlonglong(now * 1e6));
        last = now;
    });
}

MediaSession::~MediaSession() = default;

void MediaSession::attach(QWindow *) {}

void MediaSession::updateStatus()
{
    if (d->player)
        d->player->notify({QStringLiteral("PlaybackStatus"), QStringLiteral("Metadata")});
}

void MediaSession::updateTimeline() {}

void MediaSession::scheduleMetadata()
{
    m_metadataTimer.start();
}

void MediaSession::updateMetadata()
{
    if (!d->player)
        return;
    if (m_player->hasCover()) {
        setArtwork(m_player->coverImage());
    } else if (m_player->hasVideo() && QFileInfo(m_player->path()).isFile()) {
        const QString path = m_player->path();
        if (path != m_artworkFor) {
            m_artworkFor = path;
            const int request = ++m_artworkRequest;
            QPointer<MediaSession> self(this);
            QThreadPool::globalInstance()->start([self, path, request] {
                const QImage frame = Thumbnailer::frameAt(path, -1, 0.15, 480);
                QMetaObject::invokeMethod(QCoreApplication::instance(), [self, frame, request] {
                    if (self && request == self->m_artworkRequest)
                        self->setArtwork(frame);
                }, Qt::QueuedConnection);
            });
        }
    } else {
        setArtwork(QImage());
    }
    d->player->notify({QStringLiteral("Metadata"), QStringLiteral("PlaybackStatus")});
}

void MediaSession::setArtwork(const QImage &image)
{
    if (!d->player)
        return;
    // MPRIS takes a URL: a file in the runtime folder
    QString url;
    if (!image.isNull()) {
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        static int serial = 0;
        const QString file = dir + QStringLiteral("/aris-artwork-%1-%2.png").arg(QCoreApplication::applicationPid()).arg(++serial);
        for (const QFileInfo &old : QDir(dir).entryInfoList({QStringLiteral("aris-artwork-%1-*.png").arg(QCoreApplication::applicationPid())}))
            QFile::remove(old.absoluteFilePath());
        if (image.save(file, "PNG"))
            url = QUrl::fromLocalFile(file).toString();
    }
    if (url != d->player->artUrl) {
        d->player->artUrl = url;
        d->player->notify({QStringLiteral("Metadata")});
    }
}

#include "mediasession_linux.moc"
