// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "torrents.h"
#include "vpn.h"
#include <QRandomGenerator>

#include "folders.h"
#include "settings.h"

#include <QCollator>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QRegularExpression>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>

#include <libtorrent/alert_types.hpp>
#include <libtorrent/bencode.hpp>
#include <libtorrent/create_torrent.hpp>
#include <libtorrent/extensions.hpp>
#include <libtorrent/peer_connection_handle.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/write_resume_data.hpp>

#include <algorithm>
#include <list>

namespace lt = libtorrent;

Q_LOGGING_CATEGORY(lcTorrent, "visiv.torrent", QtInfoMsg)

namespace {

constexpr int kKeptPieces = 12;            // piece data kept in memory per torrent, for the streams
constexpr qint64 kDeadlineBytes = 48 << 20; // asked for in order, with deadlines, ahead of playback
constexpr qint64 kWindowBytes = 320 << 20;  // the cache downloads this much ahead of playback
constexpr int kOpenTimeoutMs = 3 * 60 * 1000; // waiting for a torrent's file list, at most

QString hexOf(const lt::sha1_hash &h)
{
    return QString::fromLatin1(QByteArray(h.data(), int(h.size())).toHex());
}

QString hashOf(const lt::info_hash_t &h)
{
    return hexOf(h.get_best());
}

QString hashOf(const lt::torrent_handle &h)
{
    return hashOf(h.info_hashes());
}

// every hash a torrent goes by: a hybrid one has two (v2 cut to 20 bytes, and
// v1), and a magnet link may give either — or both, or only one before its
// file list comes and tells the other
QStringList hashesOf(const lt::info_hash_t &h)
{
    QStringList out;
    if (h.has_v2())
        out << hexOf(lt::sha1_hash(h.v2.data()));
    if (h.has_v1())
        out << hexOf(h.v1);
    return out;
}

qint64 dirSize(const QString &path)
{
    qint64 total = 0;
    QDirIterator it(path, QDir::Files | QDir::Hidden | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        total += it.fileInfo().size();
    }
    return total;
}

// visiv-torrent://<hash>/<file>/<name>
bool parseAddress(const QString &address, QString *hash, int *file)
{
    const QUrl url(address);
    if (url.scheme() != QLatin1String(TorrentEngine::kProtocol))
        return false;
    *hash = url.host().toLower();
    const QStringList parts = url.path().split(QLatin1Char('/'), Qt::SkipEmptyParts);
    bool ok = false;
    *file = parts.isEmpty() ? -1 : parts.first().toInt(&ok);
    if (!ok)
        *file = -1;
    return hash->size() == 40;
}

// "No sharing": every piece a peer asks for is let go unanswered (choking
// alone is not enough: libtorrent always keeps an optimistic unchoke slot)
struct NoUploadPeer final : lt::peer_plugin {
    explicit NoUploadPeer(const std::atomic<bool> *on) : on(on) {}
    bool on_request(lt::peer_request const &) override { return on->load(); }
    const std::atomic<bool> *on;
};
struct NoUploadTorrent final : lt::torrent_plugin {
    explicit NoUploadTorrent(const std::atomic<bool> *on) : on(on) {}
    std::shared_ptr<lt::peer_plugin> new_connection(lt::peer_connection_handle const &) override
    {
        return std::make_shared<NoUploadPeer>(on);
    }
    const std::atomic<bool> *on;
};
struct NoUpload final : lt::plugin {
    explicit NoUpload(const std::atomic<bool> *on) : on(on) {}
    std::shared_ptr<lt::torrent_plugin> new_torrent(lt::torrent_handle const &, lt::client_data_t) override
    {
        return std::make_shared<NoUploadTorrent>(on);
    }
    const std::atomic<bool> *on;
};

const QString kRootsKey = QStringLiteral("torrents/cacheRoots");
const QString kSourcesKey = QStringLiteral("torrents/sources");

} // namespace

struct TorrentEngine::Torrent {
    QString hash;
    QString name;
    lt::torrent_handle handle;
    std::shared_ptr<const lt::torrent_info> info;
    bool cache = true;
    QString savePath;   // the folder of its own in the cache (removed with it)
    qint64 lastUsed = 0;
    // downloaded to watch offline (Downloads): its key, the file, its hint
    QString keepKey;
    int keepFile = -1;
    QString keepHint;
    bool keepPaused = false;

    std::mutex mutex;   // everything below
    std::condition_variable arrived;
    std::map<int, std::pair<boost::shared_array<char>, int>> pieces;
    std::list<int> recent;          // pieces, most recently read first
    QSet<int> requested;            // read (with its data) asked for
    QSet<int> deadlines;            // asked for ahead of playback
    std::vector<bool> have;
    int lastPiece = -1;             // the stream's last read
    int windowFrom = -1;            // the cache's window, from this piece
    int waiting = 0;
    bool removed = false;
};

struct TorrentEngine::Stream {
    TorrentEngine *engine = nullptr;
    std::shared_ptr<Torrent> torrent;
    int file = 0;
    int64_t offset = 0; // of the file in the torrent
    int64_t size = 0;
    int64_t pos = 0;
    std::atomic<bool> cancelled{false};
};

TorrentEngine::TorrentEngine(Settings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
{
    // a cache ARIS could not empty (it was ended, or the computer went off)
    purgeCache();
    for (auto signal : {&Settings::torrentUploadLimitChanged, &Settings::torrentNoSharingChanged})
        connect(settings, signal, this, &TorrentEngine::applySettings);
    connect(settings, &Settings::torrentCacheLimitChanged, this, &TorrentEngine::enforceCacheLimit);
    connect(settings, &Settings::torrentCacheFolderChanged, this, [this] {
        refreshCacheSize();
    });
#ifdef Q_OS_LINUX
    // Linux: one port, kept, so that a firewall (ufw on CachyOS and others,
    // which turns away whoever knocks) can be told to let peers in on it
    if (m_settings->torrentPort() <= 0)
        m_settings->setTorrentPort(20000 + int(QRandomGenerator::global()->bounded(40000)));
#endif
    m_keepTimer.setInterval(1000);
    connect(&m_keepTimer, &QTimer::timeout, this, &TorrentEngine::keepTick);
    m_settle.setSingleShot(true);
    m_settle.setInterval(2500);
    connect(&m_settle, &QTimer::timeout, this, [this] {
        if (m_playing.isEmpty())
            pauseOthers();
    });
}

TorrentEngine::~TorrentEngine()
{
    shutdown();
}

bool TorrentEngine::isTorrent(const QUrl &url)
{
    if (url.scheme() == u"magnet" || url.scheme() == QLatin1String(kProtocol))
        return true;
    return url.isLocalFile() && url.toLocalFile().endsWith(QLatin1String(".torrent"), Qt::CaseInsensitive);
}

QString TorrentEngine::defaultCacheFolder() const
{
#ifdef Q_OS_WIN
    // %LOCALAPPDATA%\Temp: Windows' own clean up (Storage Sense) also empties it
    return QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::TempLocation)
                                    + QStringLiteral("/ARIS Torrent Cache"));
#else
    // not /tmp: on most systems it is in memory, and a cache of gigabytes
    // would fill it
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation) + QStringLiteral("/ARIS/torrent-cache");
#endif
}

QString TorrentEngine::defaultDownloadFolder() const
{
    return QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)
                                    + QStringLiteral("/ARIS"));
}

QString TorrentEngine::cacheRoot() const
{
    // a folder of ARIS's own inside the one chosen: only it is ever emptied
    const QString chosen = m_settings->torrentCacheFolder();
    return chosen.isEmpty() ? QDir::fromNativeSeparators(defaultCacheFolder())
                            : QDir::fromNativeSeparators(chosen) + QStringLiteral("/ARIS Torrent Cache");
}

QString TorrentEngine::saveRootFor(bool cache) const
{
    if (cache)
        return cacheRoot();
    const QString chosen = m_settings->torrentDownloadFolder();
    return QDir::fromNativeSeparators(chosen.isEmpty() ? defaultDownloadFolder() : chosen);
}

QString TorrentEngine::metadataFile(const QString &hash) const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/torrents/")
           + hash + QStringLiteral(".torrent");
}

void TorrentEngine::rememberSource(const QString &hash, const QString &source)
{
    QSettings store;
    QVariantMap sources = store.value(kSourcesKey).toMap();
    if (sources.value(hash).toString() == source)
        return;
    sources.insert(hash, source);
    store.setValue(kSourcesKey, sources);
}

QString TorrentEngine::sourceOf(const QString &hash) const
{
    return QSettings().value(kSourcesKey).toMap().value(hash).toString();
}

void TorrentEngine::warmUp()
{
    // (a torrent may be opened in a moment: the session joins the DHT and
    // listens meanwhile, instead of starting cold with it)
    ensureSession();
}

void TorrentEngine::ensureSession()
{
    if (m_session)
        return;
    lt::settings_pack pack;
    pack.set_int(lt::settings_pack::alert_mask, lt::alert_category::status | lt::alert_category::error
                                                    | lt::alert_category::storage | lt::alert_category::piece_progress);
    pack.set_str(lt::settings_pack::user_agent,
                 QStringLiteral("ARIS/%1").arg(QCoreApplication::applicationVersion()).toStdString());
    networkSettings(pack);
    // leaving does not wait long for the trackers
    pack.set_int(lt::settings_pack::stop_tracker_timeout, 1);
    pack.set_int(lt::settings_pack::connections_limit, 300);
    sharingSettings(pack);
    lt::session_params params(pack);
    params.extensions.push_back(std::make_shared<NoUpload>(&m_noSharing));
    m_session = std::make_unique<lt::session>(std::move(params));
    m_through = through();
    if (m_through == u"none")
        m_session->pause();
    m_stopping = false;
    m_alertThread = std::thread([this] { alertLoop(); });
    qCInfo(lcTorrent) << "session started";
}

void TorrentEngine::setVpn(Vpn *vpn)
{
    m_vpn = vpn;
    connect(vpn, &Vpn::changed, this, &TorrentEngine::applyNetwork);
    connect(m_settings, &Settings::torrentVpnChanged, this, &TorrentEngine::applyNetwork);
}

// "any" network, only this address (the VPN's), or "none" (it is not there)
QString TorrentEngine::through() const
{
    if (!m_settings->torrentVpn())
        return QStringLiteral("any");
    const QString address = m_vpn ? m_vpn->address() : QString();
    return address.isEmpty() ? QStringLiteral("none") : address;
}

// Only through the VPN: every socket (peers, trackers, the DHT) is tied to its
// address. When it goes, that address is no longer this computer's and
// nothing leaves by another way, before anyone notices. IPv4 alone: an IPv6
// one could go around it.
void TorrentEngine::networkSettings(lt::settings_pack &pack) const
{
    const QString to = through();
    const bool any = to == u"any";
#ifdef Q_OS_LINUX
    const std::string port = std::to_string(m_settings->torrentPort());
#else
    const std::string port = "0";
#endif
    const std::string address = to == u"none" ? std::string("127.0.0.1") : to.toStdString();
    pack.set_str(lt::settings_pack::listen_interfaces, any ? "0.0.0.0:" + port + ",[::]:" + port : address + ":" + port);
    pack.set_str(lt::settings_pack::outgoing_interfaces, any ? std::string() : address);
    // (asking the router to open a port, and the home network for peers:
    // both go around the VPN)
    pack.set_bool(lt::settings_pack::enable_upnp, any);
    pack.set_bool(lt::settings_pack::enable_natpmp, any);
    pack.set_bool(lt::settings_pack::enable_lsd, any);
}

void TorrentEngine::applyNetwork()
{
    const QString to = through();
    if (!m_session || to == m_through)
        return;
    m_through = to;
    // the peers met by the other way are let go of first
    m_session->pause();
    lt::settings_pack pack;
    networkSettings(pack);
    m_session->apply_settings(pack);
    qCInfo(lcTorrent) << (to == u"any" ? "through any network" : to == u"none" ? "waiting for the VPN" : "through the VPN");
    if (to == u"none")
        return;
    m_session->resume();
    // the one being opened: its time counts from now
    if (!m_pending.isEmpty())
        watchOpening(m_pending);
}

void TorrentEngine::sharingSettings(lt::settings_pack &pack) const
{
    const bool share = !m_settings->torrentNoSharing();
    m_noSharing = !share;
    // not sharing: no peer is ever unchoked (allowed to ask for pieces), not
    // even for the pieces the fast extension lets choked peers ask for. The
    // protocol's own messages still go out: that is what asking for pieces is
    pack.set_int(lt::settings_pack::unchoke_slots_limit, share ? 8 : 0);
    pack.set_int(lt::settings_pack::allowed_fast_set_size, share ? 5 : 0);
    pack.set_int(lt::settings_pack::upload_rate_limit, share ? std::max(0, m_settings->torrentUploadLimit()) * 1024 : 0);
}

void TorrentEngine::applySettings()
{
    if (!m_session)
        return;
    lt::settings_pack pack;
    sharingSettings(pack);
    m_session->apply_settings(pack);
}

std::shared_ptr<TorrentEngine::Torrent> TorrentEngine::find(const QString &hash) const
{
    std::lock_guard<std::mutex> lock(m_mutex);
    if (auto t = m_torrents.value(hash))
        return t;
    const QString key = m_aliases.value(hash);
    return key.isEmpty() ? nullptr : m_torrents.value(key);
}

std::shared_ptr<TorrentEngine::Torrent> TorrentEngine::findAny(const QStringList &hashes) const
{
    for (const QString &h : hashes)
        if (auto t = find(h))
            return t;
    return nullptr;
}

void TorrentEngine::addAliases(const std::shared_ptr<Torrent> &t, const QStringList &hashes)
{
    std::lock_guard<std::mutex> lock(m_mutex);
    for (const QString &h : hashes)
        if (h != t->hash)
            m_aliases.insert(h, t->hash);
}

void TorrentEngine::open(const QUrl &url, int fileHint)
{
    if (m_shutDown)
        return;
    ensureSession();

    lt::add_torrent_params atp;
    lt::error_code ec;
    QString hash;
    int file = -1;
    QString source;

    if (url.scheme() == QLatin1String(kProtocol)) {
        if (!parseAddress(url.toString(), &hash, &file)) {
            emit failed(tr("This torrent address is not valid."));
            return;
        }
    } else if (url.scheme() == u"magnet") {
        source = url.toString(QUrl::FullyEncoded);
        atp = lt::parse_magnet_uri(source.toStdString(), ec);
        if (ec) {
            emit failed(tr("This magnet link is not valid."));
            return;
        }
        hash = hashOf(atp.info_hashes);
    } else {
        const QString path = url.toLocalFile();
        auto info = std::make_shared<lt::torrent_info>(path.toStdString(), ec);
        if (ec) {
            emit failed(tr("This .torrent file could not be read: %1").arg(QString::fromStdString(ec.message())));
            return;
        }
        hash = hashOf(info->info_hashes());
        atp.ti = info;
        source = QString::fromStdString(lt::make_magnet_uri(*info));
        // kept, for opening it again from Recents
        QDir().mkpath(QFileInfo(metadataFile(hash)).absolutePath());
        QFile::remove(metadataFile(hash));
        QFile::copy(path, metadataFile(hash));
    }
    // known by another of its hashes (a hybrid torrent's v1 or v2): that one
    if (const auto known = url.scheme() == QLatin1String(kProtocol)
                               ? find(hash) : findAny(hashesOf(atp.ti ? atp.ti->info_hashes() : atp.info_hashes)))
        hash = known->hash;
    if (!source.isEmpty())
        rememberSource(hash, source);

    if (file < 0)
        file = fileHint;
    // another one was still being opened: it stops (one is opened at a time)
    if (!m_pending.isEmpty() && m_pending != hash) {
        if (const auto old = find(m_pending); old && old->hash != m_playing && old->keepKey.isEmpty())
            old->handle.pause();
    }
    m_pending = hash;
    m_pendingFile = file;
    m_lastOpened = hash;
    watchOpening(hash);

    if (const auto existing = find(hash)) {
        existing->lastUsed = QDateTime::currentMSecsSinceEpoch();
        existing->handle.resume();
        if (existing->info)
            onMetadata(existing);
        else {
            m_opening = true;
            updateStatus();
        }
        return;
    }

    // what was learned of it before: its file list (no waiting for peers
    // to send it), or else its magnet link
    if (!atp.ti && QFileInfo::exists(metadataFile(hash))) {
        auto info = std::make_shared<lt::torrent_info>(metadataFile(hash).toStdString(), ec);
        if (!ec) {
            const auto trackers = atp.trackers;
            atp.ti = info;
            atp.trackers = trackers;
        }
    }
    if (!atp.ti && atp.info_hashes.get_best().is_all_zeros()) {
        const QString magnet = sourceOf(hash);
        if (!magnet.isEmpty())
            atp = lt::parse_magnet_uri(magnet.toStdString(), ec);
        if (magnet.isEmpty() || ec) {
            m_pending.clear();
            emit failed(tr("Aris does not know this torrent any more. Open its magnet link or .torrent file again."));
            return;
        }
    }

    const bool cache = m_settings->torrentStorage() == 0;
    auto t = std::make_shared<Torrent>();
    t->hash = hash;
    t->cache = cache;
    t->lastUsed = QDateTime::currentMSecsSinceEpoch();
    t->name = atp.ti ? QString::fromStdString(atp.ti->name()) : QString::fromStdString(atp.name);
    if (cache) {
        t->savePath = cacheRoot() + QLatin1Char('/') + hash;
        QSettings store;
        QStringList roots = store.value(kRootsKey).toStringList();
        if (!roots.contains(cacheRoot())) {
            roots.append(cacheRoot());
            store.setValue(kRootsKey, roots);
        }
    }
    const QString save = cache ? t->savePath : saveRootFor(false);
    QDir().mkpath(save);
    atp.save_path = QDir::toNativeSeparators(save).toStdString();
    atp.flags &= ~lt::torrent_flags::auto_managed;
    atp.flags &= ~lt::torrent_flags::paused;

    t->handle = m_session->add_torrent(std::move(atp), ec);
    if (ec) {
        m_pending.clear();
        emit failed(tr("The torrent could not be added: %1").arg(QString::fromStdString(ec.message())));
        return;
    }
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_torrents.insert(hash, t);
    }
    addAliases(t, hashesOf(t->handle.info_hashes()));
    qCInfo(lcTorrent) << "added" << hash << t->name << (cache ? "(cache)" : "(download)");
    m_opening = true;
    updateStatus();
    if (t->handle.torrent_file())
        onMetadata(t);
}

void TorrentEngine::cancelOpen()
{
    if (m_pending.isEmpty())
        return;
    const auto t = find(m_pending);
    m_pending.clear();
    m_opening = false;
    if (t && t->hash != m_playing && t->keepKey.isEmpty())
        t->handle.pause();
    updateStatus();
}

// a torrent nobody shares never sends its file list: after a while it is let
// go (instead of looking for peers for as long as ARIS is open)
void TorrentEngine::watchOpening(const QString &hash)
{
    const int serial = ++m_openSerial;
    // While it finds no one, it asks again, soon and then less often: the
    // first announces of a session just started can go unanswered (the DHT
    // not yet joined, no socket to listen on yet), and the next ones would
    // only come minutes later. (Cancelled and opened again, a torrent asked
    // again at once: that is why it then started at once.)
    for (const int seconds : {3, 6, 10, 15, 22, 30, 45, 60, 90, 120, 150}) {
        QTimer::singleShot(seconds * 1000, this, [this, hash, serial] {
            if (serial != m_openSerial || m_pending != hash)
                return;
            const auto t = find(hash);
            if (!t || !t->handle.is_valid())
                return;
            const lt::torrent_status st = t->handle.status();
            // (peers to fetch from, its file list known and seeds among them: nothing to ask)
            if (st.num_peers > 0 && (t->info || st.num_seeds > 0))
                return;
            qCInfo(lcTorrent) << "asking again for peers" << hash << st.num_peers;
            t->handle.force_reannounce(0, -1, lt::torrent_handle::ignore_min_interval);
            t->handle.force_dht_announce();
        });
    }
    QTimer::singleShot(kOpenTimeoutMs, this, [this, hash, serial] {
        // (waiting for the VPN: its time starts when it comes)
        if (serial != m_openSerial || m_pending != hash || m_through == u"none")
            return;
        const auto t = find(hash);
        if (!t || t->info)
            return;
        const QString name = t->name.isEmpty() ? hash.left(12) : t->name;
        qCInfo(lcTorrent) << "no file list in time" << hash;
        cancelOpen();
        emit failed(tr("Nobody is sharing “%1” right now: it could not be opened.").arg(name));
    });
}

void TorrentEngine::onMetadata(const std::shared_ptr<Torrent> &t)
{
    if (!t->info) {
        t->info = t->handle.torrent_file();
        if (!t->info)
            return;
        t->name = QString::fromStdString(t->info->name());
        addAliases(t, hashesOf(t->info->info_hashes()));
        {
            const lt::torrent_status st = t->handle.status(lt::torrent_handle::query_pieces);
            std::lock_guard<std::mutex> lock(t->mutex);
            t->have.assign(std::size_t(t->info->num_pieces()), false);
            for (int i = 0; i < t->info->num_pieces() && i < int(st.pieces.size()); ++i)
                t->have[std::size_t(i)] = st.pieces.get_bit(lt::piece_index_t(i));
        }
        // its file list kept, for opening it again without waiting for it
        if (!QFileInfo::exists(metadataFile(t->hash))) {
            lt::create_torrent ct(*t->info);
            std::vector<char> data;
            lt::bencode(std::back_inserter(data), ct.generate());
            QDir().mkpath(QFileInfo(metadataFile(t->hash)).absolutePath());
            QFile out(metadataFile(t->hash));
            if (out.open(QIODevice::WriteOnly))
                out.write(data.data(), qint64(data.size()));
        }
        // (the cache's window is set by the first file's stream: never all
        // pieces off at once, or the torrent counts as done and lets its
        // peers go)
        if (!t->keepKey.isEmpty())
            keepFiles(t);
    }

    if (t->hash != m_pending)
        return;

    // the files to play: its videos, or else its songs, in order (no samples,
    // nor the small extras of a film)
    const lt::file_storage &fs = t->info->files();
    struct Entry { int index; QString path; qint64 size; };
    QList<Entry> videos, songs;
    qint64 largest = 0;
    for (int i = 0; i < fs.num_files(); ++i) {
        const lt::file_index_t f(i);
        if (fs.pad_file_at(f))
            continue;
        const QString path = QString::fromStdString(fs.file_path(f));
        const QString kind = Folders::kindOf(QFileInfo(path).suffix());
        const qint64 size = fs.file_size(f);
        if (kind == u"video") {
            videos.append({i, path, size});
            largest = std::max(largest, size);
        } else if (kind == u"audio") {
            songs.append({i, path, size});
        }
    }
    if (videos.size() > 1) {
        const qint64 floor = largest / 20;
        videos.erase(std::remove_if(videos.begin(), videos.end(), [&](const Entry &e) {
            return e.size < floor || QFileInfo(e.path).completeBaseName().contains(QLatin1String("sample"), Qt::CaseInsensitive);
        }), videos.end());
    }
    QList<Entry> files = videos.isEmpty() ? songs : videos;
    if (files.isEmpty()) {
        m_pending.clear();
        m_opening = false;
        updateStatus();
        emit failed(tr("There is no video or music in “%1”.").arg(t->name));
        return;
    }
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(files.begin(), files.end(), [&](const Entry &a, const Entry &b) { return collator.compare(a.path, b.path) < 0; });

    QList<QUrl> urls;
    int start = 0;
    for (const Entry &e : files) {
        if (e.index == m_pendingFile)
            start = int(urls.size());
        QUrl u;
        u.setScheme(QLatin1String(kProtocol));
        u.setHost(t->hash);
        u.setPath(QStringLiteral("/%1/%2").arg(e.index).arg(QFileInfo(e.path).fileName()));
        urls.append(u);
    }
    // the first one starts coming at once (in a download to watch offline,
    // the one played is fetched too)
    if (!t->keepKey.isEmpty())
        t->handle.file_priority(lt::file_index_t(files.at(start).index), lt::default_priority);
    prioritize(t, files.at(start).index, -1);

    const QString source = sourceOf(t->hash);
    // (while it is still the one opening: never let go to make room)
    enforceCacheLimit();
    m_pending.clear();
    m_opening = false;
    updateStatus();
    emit ready(urls, start, source);
}

QString TorrentEngine::titleFor(const QString &address) const
{
    QString hash;
    int file = -1;
    if (!parseAddress(address, &hash, &file))
        return QString();
    const auto t = find(hash);
    if (!t || !t->info || file < 0 || file >= t->info->num_files())
        return QUrl(address).fileName();
    return QFileInfo(QString::fromStdString(t->info->files().file_path(lt::file_index_t(file)))).completeBaseName();
}

void TorrentEngine::setPlaying(const QString &address)
{
    QString hash;
    int file = -1;
    if (!parseAddress(address, &hash, &file))
        hash.clear();
    else if (const auto t = find(hash))
        hash = t->hash;
    // something else plays now: the torrent still being opened is let go (it
    // would come in over it later, and go on looking for peers meanwhile)
    if (!address.isEmpty() && !m_pending.isEmpty() && hash != m_pending)
        cancelOpen();
    m_playing = hash;
    // Between two files the player has none for a moment (the next episode,
    // the torrent just opened): nothing is let go for that — pausing drops a
    // torrent's peers, and finding them again takes a while. Stopped, the
    // others wait a moment later.
    if (address.isEmpty()) {
        m_settle.start();
        return;
    }
    m_settle.stop();
    pauseOthers();
}

void TorrentEngine::pauseOthers()
{
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        for (const auto &t : std::as_const(m_torrents)) {
            if (t->hash == m_playing || t->hash == m_pending) {
                t->lastUsed = QDateTime::currentMSecsSinceEpoch();
                t->handle.resume();
            } else if (!t->keepKey.isEmpty()) {
                // a download to watch offline goes on (unless paused by hand)
                if (!t->keepPaused)
                    t->handle.resume();
            } else {
                // not open in the player: nothing more is fetched (nor shared)
                // for it until it plays again — a download's too, which goes on
                // from where it was the next time
                t->handle.pause();
            }
        }
    }
    QMetaObject::invokeMethod(this, &TorrentEngine::updateStatus, Qt::QueuedConnection);
}

// ---- the session's news (its own thread) ------------------------------------

void TorrentEngine::alertLoop()
{
    qint64 lastUpdate = 0;
    while (!m_stopping) {
        if (m_session->wait_for_alert(std::chrono::milliseconds(250)))
            handleAlerts();
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (now - lastUpdate >= 1000) {
            lastUpdate = now;
            m_session->post_torrent_updates();
        }
    }
}

void TorrentEngine::handleAlerts()
{
    std::vector<lt::alert *> alerts;
    m_session->pop_alerts(&alerts);
    for (lt::alert *a : alerts) {
        if (auto *r = lt::alert_cast<lt::read_piece_alert>(a)) {
            const auto t = findAny(hashesOf(r->handle.info_hashes()));
            if (!t)
                continue;
            const int piece = int(static_cast<int>(r->piece));
            std::lock_guard<std::mutex> lock(t->mutex);
            t->requested.remove(piece);
            if (!r->error && r->buffer) {
                t->pieces[piece] = {r->buffer, r->size};
                t->recent.remove(piece);
                t->recent.push_front(piece);
                while (int(t->recent.size()) > kKeptPieces) {
                    t->pieces.erase(t->recent.back());
                    t->recent.pop_back();
                }
            }
            t->arrived.notify_all();
        } else if (auto *p = lt::alert_cast<lt::piece_finished_alert>(a)) {
            const auto t = findAny(hashesOf(p->handle.info_hashes()));
            if (!t)
                continue;
            const int piece = int(static_cast<int>(p->piece_index));
            std::lock_guard<std::mutex> lock(t->mutex);
            if (piece >= 0 && piece < int(t->have.size()))
                t->have[std::size_t(piece)] = true;
            t->deadlines.remove(piece);
            t->arrived.notify_all();
        } else if (auto *m = lt::alert_cast<lt::metadata_received_alert>(a)) {
            // (a hybrid torrent opened by its v1 hash has its v2 one now too)
            const auto known = findAny(hashesOf(m->handle.info_hashes()));
            if (!known)
                continue;
            const QString hash = known->hash;
            QMetaObject::invokeMethod(this, [this, hash] {
                if (const auto t = find(hash))
                    onMetadata(t);
            }, Qt::QueuedConnection);
        } else if (auto *s = lt::alert_cast<lt::state_update_alert>(a)) {
            for (const lt::torrent_status &st : s->status) {
                const auto t = findAny(hashesOf(st.info_hashes));
                if (!t)
                    continue;
                const QString hash = t->hash;
                QString state;
                switch (st.state) {
                case lt::torrent_status::downloading_metadata: state = QStringLiteral("metadata"); break;
                case lt::torrent_status::checking_files:
                case lt::torrent_status::checking_resume_data: state = QStringLiteral("checking"); break;
                case lt::torrent_status::finished:
                case lt::torrent_status::seeding: state = QStringLiteral("finished"); break;
                default: state = QStringLiteral("downloading"); break;
                }
                int waiting;
                {
                    std::lock_guard<std::mutex> lock(t->mutex);
                    waiting = t->waiting;
                }
                QVariantMap map{{QStringLiteral("hash"), hash},
                                {QStringLiteral("name"), t->name.isEmpty() ? QString::fromStdString(st.name) : t->name},
                                {QStringLiteral("state"), state},
                                {QStringLiteral("peers"), st.num_peers},
                                {QStringLiteral("seeds"), st.num_seeds},
                                {QStringLiteral("downloadRate"), st.download_payload_rate},
                                {QStringLiteral("uploadRate"), st.upload_payload_rate},
                                {QStringLiteral("progress"), double(st.progress)},
                                {QStringLiteral("cache"), t->cache},
                                {QStringLiteral("waiting"), waiting > 0}};
                QMetaObject::invokeMethod(this, [this, map] {
                    const QString hash = map.value(QStringLiteral("hash")).toString();
                    const QString current = !m_pending.isEmpty() ? m_pending : m_playing;
                    if (hash != current)
                        return;
                    QVariantMap status = map;
                    status.insert(QStringLiteral("opening"), m_opening);
                    if (status != m_status) {
                        m_status = status;
                        emit statusChanged();
                    }
                }, Qt::QueuedConnection);
            }
        } else if (auto *l = lt::alert_cast<lt::listen_succeeded_alert>(a)) {
            qCInfo(lcTorrent) << "listening on port" << l->port;
        } else if (auto *e = lt::alert_cast<lt::torrent_error_alert>(a)) {
            const auto known = findAny(hashesOf(e->handle.info_hashes()));
            const QString hash = known ? known->hash : hashOf(e->handle);
            const QString message = QString::fromStdString(e->error.message());
            qCWarning(lcTorrent) << "error" << hash << message;
            QMetaObject::invokeMethod(this, [this, hash, message] {
                if (hash == m_pending) {
                    m_pending.clear();
                    m_opening = false;
                    updateStatus();
                    emit failed(tr("The torrent stopped: %1").arg(message));
                }
            }, Qt::QueuedConnection);
        }
    }
}

void TorrentEngine::updateStatus()
{
    const QString current = !m_pending.isEmpty() ? m_pending : m_playing;
    const auto t = current.isEmpty() ? nullptr : find(current);
    QVariantMap status;
    if (t) {
        status = m_status.value(QStringLiteral("hash")).toString() == current ? m_status : QVariantMap{};
        status.insert(QStringLiteral("hash"), current);
        status.insert(QStringLiteral("name"), t->name);
        status.insert(QStringLiteral("cache"), t->cache);
        if (!status.contains(QStringLiteral("state")))
            status.insert(QStringLiteral("state"), t->info ? QStringLiteral("downloading") : QStringLiteral("metadata"));
    }
    status.insert(QStringLiteral("opening"), m_opening);
    if (status != m_status) {
        m_status = status;
        emit statusChanged();
    } else if (m_opening != m_status.value(QStringLiteral("opening")).toBool()) {
        emit statusChanged();
    }
}

// ---- what is downloaded ------------------------------------------------------

void TorrentEngine::prioritize(const std::shared_ptr<Torrent> &t, int file, int piece)
{
    if (!t->info)
        return;
    const lt::file_storage &fs = t->info->files();
    const int pieceLength = t->info->piece_length();
    const int64_t fileStart = fs.file_offset(lt::file_index_t(file));
    const int64_t fileSize = fs.file_size(lt::file_index_t(file));
    const int firstPiece = int(fileStart / pieceLength);
    const int lastPiece = int(std::max<int64_t>(fileStart, fileStart + fileSize - 1) / pieceLength);
    if (piece < 0)
        piece = firstPiece;

    QList<int> deadlines;
    bool jumped = false;
    bool moveWindow = false;
    {
        std::lock_guard<std::mutex> lock(t->mutex);
        if (piece == t->lastPiece)
            return;
        // a jump (a seek, or the index at the end of the file): what was
        // asked for elsewhere can wait
        const int ahead = int(kDeadlineBytes / pieceLength) + 2;
        jumped = t->lastPiece >= 0 && (piece < t->lastPiece || piece > t->lastPiece + ahead);
        t->lastPiece = piece;
        if (jumped)
            t->deadlines.clear();
        const int count = std::max(4, int(kDeadlineBytes / pieceLength));
        for (int i = piece; i <= std::min(lastPiece, piece + count); ++i) {
            if (i < int(t->have.size()) && t->have[std::size_t(i)])
                continue;
            if (t->deadlines.contains(i) || t->requested.contains(i))
                continue;
            t->deadlines.insert(i);
            deadlines.append(i);
        }
        const int window = int(kWindowBytes / pieceLength);
        moveWindow = t->cache && (t->windowFrom < 0 || jumped || piece < t->windowFrom || piece > t->windowFrom + window / 4);
        if (moveWindow)
            t->windowFrom = piece;
    }
    if (jumped)
        t->handle.clear_piece_deadlines();
    int order = 0;
    for (int i : std::as_const(deadlines))
        t->handle.set_piece_deadline(lt::piece_index_t(i), 300 + 150 * order++);

    if (moveWindow) {
        // the cache: what is being watched and what follows, plus the end of
        // the file (where many keep their index); nothing else
        const int window = int(kWindowBytes / pieceLength);
        std::vector<std::pair<lt::piece_index_t, lt::download_priority_t>> changes;
        std::vector<lt::download_priority_t> all(std::size_t(t->info->num_pieces()), lt::dont_download);
        for (int i = piece; i <= std::min(lastPiece, piece + window); ++i)
            all[std::size_t(i)] = lt::default_priority;
        for (int i = std::max(firstPiece, lastPiece - 1); i <= lastPiece; ++i)
            all[std::size_t(i)] = lt::default_priority;
        if (piece > firstPiece)
            all[std::size_t(firstPiece)] = lt::default_priority;
        t->handle.prioritize_pieces(all);
    }
}

void TorrentEngine::enforceCacheLimit()
{
    refreshCacheSize();
    const qint64 limit = qint64(std::max(0, m_settings->torrentCacheLimit())) * 1000 * 1000 * 1000;
    if (limit <= 0 || m_cacheSize <= limit || !m_session)
        return;
    // the ones used longest ago go first; never the one playing or opening
    QList<std::shared_ptr<Torrent>> old;
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        for (const auto &t : std::as_const(m_torrents))
            if (t->cache && t->hash != m_playing && t->hash != m_pending)
                old.append(t);
    }
    std::sort(old.begin(), old.end(), [](const auto &a, const auto &b) { return a->lastUsed < b->lastUsed; });
    qint64 size = m_cacheSize;
    for (const auto &t : std::as_const(old)) {
        if (size <= limit)
            break;
        size -= dirSize(t->savePath);
        {
            std::lock_guard<std::mutex> lock(t->mutex);
            t->removed = true;
            t->arrived.notify_all();
        }
        m_session->remove_torrent(t->handle, lt::session::delete_files);
        std::lock_guard<std::mutex> lock(m_mutex);
        m_torrents.remove(t->hash);
        m_aliases.removeIf([&](const auto &it) { return it.value() == t->hash; });
        qCInfo(lcTorrent) << "cache limit: removed" << t->name;
    }
    QTimer::singleShot(1500, this, &TorrentEngine::refreshCacheSize);
}

void TorrentEngine::refreshCacheSize()
{
    qint64 size = 0;
    QStringList roots = QSettings().value(kRootsKey).toStringList();
    if (!roots.contains(cacheRoot()))
        roots.append(cacheRoot());
    for (const QString &root : std::as_const(roots))
        size += dirSize(root);
    if (size != m_cacheSize) {
        m_cacheSize = size;
        emit cacheSizeChanged();
    }
}

void TorrentEngine::purgeCache()
{
    QSettings store;
    QStringList roots = store.value(kRootsKey).toStringList();
    if (!roots.contains(cacheRoot()))
        roots.append(cacheRoot());
    QStringList kept;
    for (const QString &root : std::as_const(roots)) {
        // only ARIS's own folder (never the one it was put in)
        if (!root.endsWith(QLatin1String("Torrent Cache")) && !root.endsWith(QLatin1String("torrent-cache")))
            continue;
        QDir dir(root);
        if (dir.exists() && !dir.removeRecursively())
            kept.append(root); // something still has a file open: next time
    }
    store.setValue(kRootsKey, kept);
    if (m_cacheSize != 0) {
        m_cacheSize = 0;
        emit cacheSizeChanged();
    }
}

void TorrentEngine::clearCache()
{
    if (m_session) {
        QList<std::shared_ptr<Torrent>> cached;
        {
            std::lock_guard<std::mutex> lock(m_mutex);
            for (const auto &t : std::as_const(m_torrents))
                if (t->cache && t->hash != m_playing && t->hash != m_pending)
                    cached.append(t);
        }
        for (const auto &t : std::as_const(cached)) {
            {
                std::lock_guard<std::mutex> lock(t->mutex);
                t->removed = true;
                t->arrived.notify_all();
            }
            m_session->remove_torrent(t->handle, lt::session::delete_files);
            std::lock_guard<std::mutex> lock(m_mutex);
            m_torrents.remove(t->hash);
            m_aliases.removeIf([&](const auto &it) { return it.value() == t->hash; });
        }
        // the folders go once libtorrent has let go of their files
        QTimer::singleShot(1500, this, [this] {
            QDir root(cacheRoot());
            const QStringList inUse = [this] {
                QStringList hashes;
                std::lock_guard<std::mutex> lock(m_mutex);
                for (const auto &t : std::as_const(m_torrents))
                    hashes.append(t->hash);
                return hashes;
            }();
            for (const QString &name : root.entryList(QDir::Dirs | QDir::NoDotAndDotDot))
                if (!inUse.contains(name))
                    QDir(root.filePath(name)).removeRecursively();
            refreshCacheSize();
        });
    } else {
        purgeCache();
    }
}

QString TorrentEngine::pickFolder(const QString &start) const
{
    const QString dir = QFileDialog::getExistingDirectory(nullptr, tr("Choose a Folder"),
                                                          start.isEmpty() ? QDir::homePath() : start);
    return dir.isEmpty() ? QString() : QDir::toNativeSeparators(dir);
}

void TorrentEngine::shutdown()
{
    if (m_shutDown)
        return;
    m_shutDown = true;
    m_keepTimer.stop();
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        for (const auto &t : std::as_const(m_torrents)) {
            std::lock_guard<std::mutex> tl(t->mutex);
            t->removed = true;
            t->arrived.notify_all();
        }
    }
    if (m_session) {
        m_stopping = true;
        if (m_alertThread.joinable())
            m_alertThread.join();
        // ends it (and waits, at most a second, for the trackers); its files
        // are closed after this
        m_session.reset();
        qCInfo(lcTorrent) << "session ended";
    }
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_torrents.clear();
        m_aliases.clear();
    }
    purgeCache();
}

// ---- downloads to watch offline ---------------------------------------------

std::shared_ptr<TorrentEngine::Torrent> TorrentEngine::findKept(const QString &key) const
{
    std::lock_guard<std::mutex> lock(m_mutex);
    for (const auto &t : std::as_const(m_torrents))
        if (t->keepKey == key)
            return t;
    return nullptr;
}

void TorrentEngine::download(const QString &key, const QString &magnet, int file, const QString &hint, const QString &folder)
{
    if (m_shutDown)
        return;
    ensureSession();
    lt::error_code ec;
    lt::add_torrent_params atp = lt::parse_magnet_uri(magnet.toStdString(), ec);
    if (ec) {
        emit downloadUpdate(key, {{QStringLiteral("state"), QStringLiteral("failed")},
                                  {QStringLiteral("error"), tr("This magnet link is not valid.")}});
        return;
    }
    const QString hash = hashOf(atp.info_hashes);
    rememberSource(hash, magnet);
    QDir().mkpath(folder);
    m_keepTimer.start();

    // already here (playing, or streamed a moment ago): the same torrent,
    // kept now, its files moved out of the cache
    if (const auto known = findAny(hashesOf(atp.info_hashes))) {
        known->keepKey = key;
        known->keepFile = file;
        known->keepHint = hint;
        known->keepPaused = false;
        if (known->cache) {
            known->cache = false;
            known->savePath = folder;
            known->handle.move_storage(QDir::toNativeSeparators(folder).toStdString());
            known->handle.clear_piece_deadlines();
        }
        known->handle.resume();
        if (known->info)
            keepFiles(known);
        return;
    }

    // what was learned of it before: its file list
    if (QFileInfo::exists(metadataFile(hash))) {
        auto info = std::make_shared<lt::torrent_info>(metadataFile(hash).toStdString(), ec);
        if (!ec) {
            const auto trackers = atp.trackers;
            atp.ti = info;
            atp.trackers = trackers;
        }
    }
    auto t = std::make_shared<Torrent>();
    t->hash = hash;
    t->cache = false;
    t->savePath = folder;
    t->keepKey = key;
    t->keepFile = file;
    t->keepHint = hint;
    t->lastUsed = QDateTime::currentMSecsSinceEpoch();
    t->name = atp.ti ? QString::fromStdString(atp.ti->name()) : QString::fromStdString(atp.name);
    atp.save_path = QDir::toNativeSeparators(folder).toStdString();
    atp.flags &= ~lt::torrent_flags::auto_managed;
    atp.flags &= ~lt::torrent_flags::paused;
    // only the file wanted. Not known yet which one (no file list, no
    // number for it): all of it at first, so that its peers do not let go
    // as soon as the list comes (wanting nothing, it would look done); the
    // one wanted is kept then, a moment later
    if (atp.ti) {
        atp.flags |= lt::torrent_flags::default_dont_download;
    } else if (file >= 0) {
        atp.flags |= lt::torrent_flags::default_dont_download;
        atp.file_priorities.assign(std::size_t(file) + 1, lt::dont_download);
        atp.file_priorities[std::size_t(file)] = lt::default_priority;
    }
    t->handle = m_session->add_torrent(std::move(atp), ec);
    if (ec) {
        emit downloadUpdate(key, {{QStringLiteral("state"), QStringLiteral("failed")},
                                  {QStringLiteral("error"), tr("The torrent could not be added: %1").arg(QString::fromStdString(ec.message()))}});
        return;
    }
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        m_torrents.insert(hash, t);
    }
    addAliases(t, hashesOf(t->handle.info_hashes()));
    qCInfo(lcTorrent) << "kept download" << hash << t->name;
    emit downloadUpdate(key, {{QStringLiteral("state"), QStringLiteral("metadata")}});
    if (t->handle.torrent_file())
        onMetadata(t);
}

// the file wanted: the one asked for, or the one its hint names, or its
// largest video; only it is fetched (and what is being played)
void TorrentEngine::keepFiles(const std::shared_ptr<Torrent> &t)
{
    if (!t->info)
        return;
    const lt::file_storage &fs = t->info->files();
    int chosen = t->keepFile >= 0 && t->keepFile < fs.num_files() ? t->keepFile : -1;
    if (chosen < 0) {
        qint64 largest = -1;
        int byHint = -1;
        // "S01E03", "1x03"
        const QRegularExpression episode(t->keepHint.isEmpty() ? QStringLiteral("(?!)") : t->keepHint,
                                         QRegularExpression::CaseInsensitiveOption);
        for (int i = 0; i < fs.num_files(); ++i) {
            const lt::file_index_t f(i);
            if (fs.pad_file_at(f))
                continue;
            const QString path = QString::fromStdString(fs.file_path(f));
            if (Folders::kindOf(QFileInfo(path).suffix()) != u"video")
                continue;
            if (byHint < 0 && episode.match(QFileInfo(path).fileName()).hasMatch())
                byHint = i;
            if (fs.file_size(f) > largest) {
                largest = fs.file_size(f);
                chosen = i;
            }
        }
        if (byHint >= 0)
            chosen = byHint;
    }
    if (chosen < 0) {
        const QString key = t->keepKey;
        letGo(t, true);
        emit downloadUpdate(key, {{QStringLiteral("state"), QStringLiteral("failed")},
                                  {QStringLiteral("error"), tr("There is no video in “%1”.").arg(t->name)}});
        return;
    }
    t->keepFile = chosen;
    std::vector<lt::download_priority_t> priorities(std::size_t(fs.num_files()), lt::dont_download);
    // (one playing from it meanwhile: that one too)
    const std::vector<lt::download_priority_t> now = t->handle.get_file_priorities();
    for (std::size_t i = 0; i < priorities.size() && i < now.size(); ++i)
        if (t->hash == m_playing && now[i] != lt::dont_download)
            priorities[i] = now[i];
    priorities[std::size_t(chosen)] = lt::default_priority;
    t->handle.prioritize_files(priorities);
    if (!t->keepPaused)
        t->handle.resume();
}

void TorrentEngine::pauseDownload(const QString &key, bool paused)
{
    const auto t = findKept(key);
    if (!t)
        return;
    t->keepPaused = paused;
    if (paused && t->hash != m_playing && t->hash != m_pending)
        t->handle.pause();
    else if (!paused)
        t->handle.resume();
    keepTick();
}

void TorrentEngine::stopDownload(const QString &key)
{
    const auto t = findKept(key);
    if (!t)
        return;
    if (t->hash == m_playing || t->hash == m_pending) {
        // (it plays: it stays, as one streamed)
        t->keepKey.clear();
        return;
    }
    letGo(t, false);
}

void TorrentEngine::letGo(const std::shared_ptr<Torrent> &t, bool deleteFiles)
{
    {
        std::lock_guard<std::mutex> lock(t->mutex);
        t->removed = true;
        t->arrived.notify_all();
    }
    if (m_session)
        m_session->remove_torrent(t->handle, deleteFiles ? lt::session::delete_files : lt::remove_flags_t{});
    std::lock_guard<std::mutex> lock(m_mutex);
    m_torrents.remove(t->hash);
    m_aliases.removeIf([&](const auto &it) { return it.value() == t->hash; });
}

void TorrentEngine::keepTick()
{
    QList<std::shared_ptr<Torrent>> kept;
    {
        std::lock_guard<std::mutex> lock(m_mutex);
        for (const auto &t : std::as_const(m_torrents))
            if (!t->keepKey.isEmpty())
                kept.append(t);
    }
    if (kept.isEmpty()) {
        m_keepTimer.stop();
        return;
    }
    for (const auto &t : std::as_const(kept)) {
        if (!t->handle.is_valid())
            continue;
        const lt::torrent_status st = t->handle.status();
        QVariantMap info{{QStringLiteral("rate"), st.download_payload_rate},
                         {QStringLiteral("peers"), st.num_peers},
                         {QStringLiteral("seeds"), st.num_seeds},
                         {QStringLiteral("noVpn"), m_through == u"none"},
                         {QStringLiteral("paused"), t->keepPaused}};
        if (!t->info || t->keepFile < 0) {
            info.insert(QStringLiteral("state"), QStringLiteral("metadata"));
            emit downloadUpdate(t->keepKey, info);
            continue;
        }
        const lt::file_storage &fs = t->info->files();
        const lt::file_index_t f(t->keepFile);
        std::vector<std::int64_t> progress;
        t->handle.file_progress(progress, lt::torrent_handle::piece_granularity);
        const qint64 size = fs.file_size(f);
        const qint64 done = t->keepFile < int(progress.size()) ? progress[std::size_t(t->keepFile)] : 0;
        const QString path = QDir::fromNativeSeparators(t->savePath) + QLatin1Char('/') + QString::fromStdString(fs.file_path(f));
        info.insert(QStringLiteral("size"), size);
        info.insert(QStringLiteral("done"), done);
        info.insert(QStringLiteral("path"), path);
        const bool checking = st.state == lt::torrent_status::checking_files || st.state == lt::torrent_status::checking_resume_data;
        if (size > 0 && done >= size && !checking) {
            // complete: let go of (once it no longer plays), its file kept
            if (t->hash == m_playing || t->hash == m_pending) {
                info.insert(QStringLiteral("state"), QStringLiteral("downloading"));
                emit downloadUpdate(t->keepKey, info);
                continue;
            }
            const QString key = t->keepKey;
            letGo(t, false);
            info.insert(QStringLiteral("state"), QStringLiteral("done"));
            info.insert(QStringLiteral("rate"), 0);
            qCInfo(lcTorrent) << "kept download complete" << t->name;
            emit downloadUpdate(key, info);
            continue;
        }
        info.insert(QStringLiteral("state"), checking ? QStringLiteral("checking") : QStringLiteral("downloading"));
        emit downloadUpdate(t->keepKey, info);
    }
}

// ---- mpv's stream ------------------------------------------------------------

std::shared_ptr<TorrentEngine::Stream> TorrentEngine::openStream(const QString &address)
{
    QString hash;
    int file = -1;
    if (!parseAddress(address, &hash, &file))
        return nullptr;
    const auto t = find(hash);
    if (!t || !t->info || file < 0 || file >= t->info->num_files())
        return nullptr;
    auto s = std::make_shared<Stream>();
    s->engine = this;
    s->torrent = t;
    s->file = file;
    s->offset = t->info->files().file_offset(lt::file_index_t(file));
    s->size = t->info->files().file_size(lt::file_index_t(file));
    return s;
}

int64_t TorrentEngine::read(Stream *s, char *buffer, uint64_t bytes)
{
    if (s->pos >= s->size)
        return 0;
    Torrent &t = *s->torrent;
    const int pieceLength = t.info->piece_length();
    const int64_t at = s->offset + s->pos;
    const int piece = int(at / pieceLength);
    const int inPiece = int(at % pieceLength);
    s->engine->prioritize(s->torrent, s->file, piece);

    std::unique_lock<std::mutex> lock(t.mutex);
    auto asked = std::chrono::steady_clock::now() - std::chrono::hours(1);
    while (t.pieces.find(piece) == t.pieces.end()) {
        if (s->cancelled || t.removed)
            return -1;
        const auto now = std::chrono::steady_clock::now();
        // asked for again now and then, in case the answer went missing
        if (!t.requested.contains(piece) || now - asked > std::chrono::seconds(8)) {
            t.requested.insert(piece);
            asked = now;
            lock.unlock();
            // as soon as possible; its data comes (also when already here)
            // in a read_piece_alert
            t.handle.set_piece_deadline(lt::piece_index_t(piece), 0, lt::torrent_handle::alert_when_available);
            lock.lock();
            continue;
        }
        ++t.waiting;
        t.arrived.wait_for(lock, std::chrono::milliseconds(200));
        --t.waiting;
    }
    const auto &data = t.pieces[piece];
    t.recent.remove(piece);
    t.recent.push_front(piece);
    const int64_t available = int64_t(data.second) - inPiece;
    if (available <= 0)
        return -1;
    const int64_t n = std::min<int64_t>({int64_t(bytes), available, s->size - s->pos});
    std::memcpy(buffer, data.first.get() + inPiece, std::size_t(n));
    s->pos += n;
    return n;
}

int64_t TorrentEngine::seek(Stream *s, int64_t offset)
{
    if (offset < 0 || offset > s->size)
        return -1; // MPV_ERROR_GENERIC
    s->pos = offset;
    return offset;
}

int64_t TorrentEngine::size(Stream *s)
{
    return s->size;
}

void TorrentEngine::cancel(Stream *s)
{
    s->cancelled = true;
    std::lock_guard<std::mutex> lock(s->torrent->mutex);
    s->torrent->arrived.notify_all();
}
