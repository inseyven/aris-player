// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - torrents (magnet links and .torrent files), played while they
// download.
//
// libtorrent fetches the pieces; mpv reads the files through the
// "visiv-torrent://<info hash>/<file index>/<name>" protocol, whose reads wait
// for the pieces they need, asked for first (piece deadlines), with the next
// ones following. Seeking asks for the pieces at the new place.
//
// Where the data goes is a setting:
//  - a cache (the default): only what is watched, plus some
//    ahead, kept under a size limit, and emptied whenever ARIS closes (and,
//    in case it could not, the next time it starts);
//  - a folder: the whole torrent is downloaded and stays there.
//
// The session starts with the first torrent, so ARIS does not open a port
// (or make Windows ask about its firewall) until one is played.
//
// ARIS: a file of a torrent can also be downloaded whole to watch offline
// (download()): kept apart from the cache, fetched whether it plays or not,
// and let go of once its file is complete (the file stays).
#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

#include <atomic>
#include <condition_variable>
#include <map>
#include <memory>
#include <mutex>
#include <thread>

class Settings;
class Vpn;

namespace libtorrent {
class session;
struct settings_pack;
struct torrent_handle;
}

class TorrentEngine : public QObject
{
    Q_OBJECT
    // the torrent being opened (fetching its file list) or played: name, state
    // ("metadata", "checking", "downloading", "finished"), peers, seeds,
    // downloadRate, uploadRate (bytes/s), progress (0..1, the files played),
    // waiting (playback waits for data), opening (no file list yet)
    Q_PROPERTY(QVariantMap status READ status NOTIFY statusChanged FINAL)
    Q_PROPERTY(bool opening READ opening NOTIFY statusChanged FINAL)
    Q_PROPERTY(qint64 cacheSize READ cacheSize NOTIFY cacheSizeChanged FINAL)
    Q_PROPERTY(QString defaultCacheFolder READ defaultCacheFolder CONSTANT FINAL)
    Q_PROPERTY(QString defaultDownloadFolder READ defaultDownloadFolder CONSTANT FINAL)

public:
    explicit TorrentEngine(Settings *settings, QObject *parent = nullptr);
    ~TorrentEngine() override;

    // the user's VPN, for when the torrents may only go through it
    void setVpn(Vpn *vpn);

    static constexpr const char *kProtocol = "visiv-torrent";
    // magnet:, a .torrent file, or a visiv-torrent:// address
    static bool isTorrent(const QUrl &url);

    QVariantMap status() const { return m_status; }
    bool opening() const { return m_opening; }
    qint64 cacheSize() const { return m_cacheSize; }
    QString defaultCacheFolder() const;
    QString defaultDownloadFolder() const;

    // adds it (or finds it), and once its file list is known emits ready()
    // with the files to play: every video in it (or every song when it has
    // no video), in order, starting with `url`'s file for visiv-torrent://
    // (`file`: the file to start with, when a magnet link says nothing of it)
    void open(const QUrl &url, int file = -1);
    Q_INVOKABLE void cancelOpen();
    // the session started ahead (an add-on's links are being looked up)
    void warmUp();
    // the torrent last asked for, as its addresses name it (a hybrid
    // torrent's v2 hash, not the v1 one a link may give)
    QString lastOpened() const { return m_lastOpened; }
    // the cache emptied now (the torrents in it stopped)
    Q_INVOKABLE void clearCache();
    Q_INVOKABLE void refreshCacheSize();
    Q_INVOKABLE QString pickFolder(const QString &start) const;
    // the file's name, for a visiv-torrent:// address
    QString titleFor(const QString &address) const;
    // the playing address changed: the other torrents rest (nothing is fetched
    // nor shared for a torrent that is not open in the player)
    void setPlaying(const QString &address);
    // closing: the session ends and the cache is emptied
    void shutdown();

    // ---- downloads to watch offline (Downloads) ----
    // one file of a torrent (`file`, or the one `hint` names — "S01E03" —,
    // or its largest video) downloaded whole into `folder`; news through
    // downloadUpdate(key, {state, done, size, rate, peers, seeds, path,
    // error}): state "metadata", "checking", "downloading", "done" (the
    // torrent let go of, its file kept at `path`), "failed"
    void download(const QString &key, const QString &magnet, int file, const QString &hint, const QString &folder);
    void pauseDownload(const QString &key, bool paused);
    // let go of (what it fetched stays where it is: Downloads removes it)
    void stopDownload(const QString &key);

    // ---- mpv's stream (any thread) ----
    struct Stream;
    // nullptr when the address is not a torrent being played
    std::shared_ptr<Stream> openStream(const QString &address);
    static int64_t read(Stream *stream, char *buffer, uint64_t bytes);
    static int64_t seek(Stream *stream, int64_t offset);
    static int64_t size(Stream *stream);
    static void cancel(Stream *stream);

signals:
    void ready(const QList<QUrl> &files, int start, const QString &source);
    void failed(const QString &message);
    void statusChanged();
    void cacheSizeChanged();
    void downloadUpdate(const QString &key, const QVariantMap &info);

private:
    struct Torrent;
    void ensureSession();
    void applySettings();
    // where its sockets live: anywhere, or only on the VPN's address (or,
    // without it, on this computer alone: nothing gets out)
    void networkSettings(libtorrent::settings_pack &pack) const;
    void applyNetwork();
    QString through() const;
    void sharingSettings(libtorrent::settings_pack &pack) const;
    void alertLoop();
    void handleAlerts();
    void onMetadata(const std::shared_ptr<Torrent> &t);
    void updateStatus();
    void enforceCacheLimit();
    void purgeCache();
    QString cacheRoot() const;
    QString saveRootFor(bool cache) const;
    // by any hash it goes by (a hybrid torrent has two: v1, and v2 cut short)
    std::shared_ptr<Torrent> find(const QString &hash) const;
    std::shared_ptr<Torrent> findAny(const QStringList &hashes) const;
    void addAliases(const std::shared_ptr<Torrent> &t, const QStringList &hashes);
    void rememberSource(const QString &hash, const QString &source);
    QString sourceOf(const QString &hash) const;
    QString metadataFile(const QString &hash) const;
    void prioritize(const std::shared_ptr<Torrent> &t, int file, int piece);
    void watchOpening(const QString &hash);
    // the one playing and the one being opened go on; the others wait
    // (but the downloads to watch offline)
    void pauseOthers();
    void keepFiles(const std::shared_ptr<Torrent> &t);
    void keepTick();
    std::shared_ptr<Torrent> findKept(const QString &key) const;
    void letGo(const std::shared_ptr<Torrent> &t, bool deleteFiles);

    Settings *m_settings;
    Vpn *m_vpn = nullptr;
    QString m_through;      // what its sockets were given last
    std::unique_ptr<libtorrent::session> m_session;
    std::thread m_alertThread;
    std::atomic<bool> m_stopping{false};
    mutable std::atomic<bool> m_noSharing{false};

    mutable std::mutex m_mutex;                           // m_torrents
    QHash<QString, std::shared_ptr<Torrent>> m_torrents;  // by info hash (hex)
    QHash<QString, QString> m_aliases;                    // its other hashes: the key
    QString m_pending;      // the hash being opened
    QTimer m_settle;        // nothing playing for a moment: then the others wait
    int m_pendingFile = -1; // the file asked for (visiv-torrent://)
    int m_openSerial = 0;   // the opening the timeout belongs to
    QString m_lastOpened;
    QString m_playing;      // hash of the torrent playing
    QVariantMap m_status;
    bool m_opening = false;
    qint64 m_cacheSize = 0;
    bool m_shutDown = false;
    QTimer m_keepTimer;     // the downloads' news, every second
};
