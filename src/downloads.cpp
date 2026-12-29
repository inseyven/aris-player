// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "downloads.h"

#include "addons.h"
#include "http.h"
#include "settings.h"
#include "torrents.h"

#include <algorithm>
#include <chrono>
#include <thread>

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QMimeDatabase>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QSet>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

Q_LOGGING_CATEGORY(lcDownloads, "aris.downloads", QtInfoMsg)

namespace {

// two at a time; the others wait their turn
constexpr int kAtOnce = 2;
// a direct link that broke off: taken up again a few times
constexpr int kAttempts = 4;

QString storeFile()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QStringLiteral("/downloads.json");
}

// a name the file systems take (Windows' the strictest)
QString safeName(QString s)
{
    static const QRegularExpression bad(QStringLiteral("[<>:\"/\\\\|?*\\x00-\\x1f]"));
    s.replace(bad, QStringLiteral(" "));
    s = s.simplified();
    while (s.endsWith(QLatin1Char('.')) || s.endsWith(QLatin1Char(' ')))
        s.chop(1);
    if (s.isEmpty())
        s = QStringLiteral("ARIS");
    return s.left(120);
}

// a torrent's (its info hash), or "" for a direct link
QString torrentOf(const QVariantMap &stream)
{
    if (stream.value(QStringLiteral("kind")).toString() != u"torrent")
        return {};
    return stream.value(QStringLiteral("infoHash")).toString().toLower();
}

// the same name in plain letters ("Capítulo" as "Capitulo"): for a disk, or
// a system, that takes no other
QString plainName(const QString &s)
{
    QString out;
    for (const QChar c : s.normalized(QString::NormalizationForm_KD)) {
        if (c.category() == QChar::Mark_NonSpacing)
            continue;
        out += c.unicode() < 128 ? c : QLatin1Char('_');
    }
    return out;
}

QString shortHash(const QString &id)
{
    return QString::fromLatin1(QCryptographicHash::hash(id.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
}

// a stream, not a file: a playlist of pieces (HLS, DASH)
bool isManifest(const QString &url)
{
    const QString path = QUrl(url).path().toLower();
    return path.endsWith(QLatin1String(".m3u8")) || path.endsWith(QLatin1String(".m3u")) || path.endsWith(QLatin1String(".mpd"));
}

bool isManifestType(const QByteArray &type)
{
    const QByteArray t = type.toLower();
    return t.contains("mpegurl") || t.contains("dash+xml");
}

// "Name: value" lines, by their names in lowercase
QHash<QByteArray, QByteArray> headersOf(const QByteArray &raw)
{
    QHash<QByteArray, QByteArray> out;
    for (const QByteArray &line : raw.split('\n')) {
        const int colon = line.indexOf(':');
        if (colon > 0)
            out.insert(line.left(colon).trimmed().toLower(), line.mid(colon + 1).trimmed());
    }
    return out;
}

QString extOf(const QString &name)
{
    static const QStringList known{QStringLiteral("mkv"), QStringLiteral("mp4"), QStringLiteral("m4v"), QStringLiteral("avi"),
                                   QStringLiteral("mov"), QStringLiteral("webm"), QStringLiteral("ts"), QStringLiteral("m2ts"),
                                   QStringLiteral("wmv"), QStringLiteral("flv"), QStringLiteral("mpg"), QStringLiteral("mpeg")};
    const QString suffix = QFileInfo(name).suffix().toLower();
    return known.contains(suffix) ? suffix : QString();
}

QString videoIdOf(const QVariantMap &item)
{
    const QString v = item.value(QStringLiteral("videoId")).toString();
    return v.isEmpty() ? item.value(QStringLiteral("id")).toString() : v;
}

// the folders above a file, emptied up to (not) the root
void pruneUp(const QString &dir, const QString &root)
{
    QDir d(dir);
    const QString top = QDir(root).absolutePath();
    while (d.absolutePath().startsWith(top) && d.absolutePath() != top && d.isEmpty()) {
        const QString name = d.dirName();
        if (!d.cdUp() || !d.rmdir(name))
            break;
    }
}

} // namespace

Downloads::Downloads(Settings *settings, Addons *addons, TorrentEngine *torrents, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
    , m_addons(addons)
    , m_torrents(torrents)
{
    connect(m_addons, &Addons::streamsReady, this, &Downloads::found);
    connect(m_torrents, &TorrentEngine::downloadUpdate, this, &Downloads::torrentUpdate);
    connect(m_settings, &Settings::offlineFolderChanged, this, &Downloads::folderChanged);
    m_tick.setInterval(1000);
    connect(&m_tick, &QTimer::timeout, this, &Downloads::tick);
    m_saveLater.setSingleShot(true);
    m_saveLater.setInterval(4000);
    connect(&m_saveLater, &QTimer::timeout, this, &Downloads::save);
    m_addons->setOffline([this](const QString &id) { return offlineFile(id); });
    load();
    // what was coming when ARIS closed goes on, once it has opened; one
    // done but still among the incomplete (not moved last time), moved
    QTimer::singleShot(4000, this, [this] {
        const QString part = incomplete() + QLatin1Char('/');
        for (const Entry &e : std::as_const(m_entries))
            if (e.state == u"done" && e.path.startsWith(part))
                moveInto(e.id, e.path, finalPath(e), 0);
        schedule();
    });
}

Downloads::~Downloads()
{
    m_addons->setOffline(nullptr);
    // (the parts so far kept, to go on from there next time; their threads
    // told to stop, and waited for a moment)
    QList<std::shared_ptr<Job>> jobs;
    for (Entry &e : m_entries) {
        if (e.job) {
            e.job->cancel = true;
            jobs << e.job;
        }
        if (e.state == u"downloading")
            e.done = e.job ? e.job->done.load() : e.done;
    }
    save();
    for (int waited = 0; waited < 40; ++waited) {
        if (std::all_of(jobs.cbegin(), jobs.cend(), [](const auto &j) { return j->finished.load(); }))
            break;
        std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
}

// ---- what there is ------------------------------------------------------------

Downloads::Entry *Downloads::find(const QString &id)
{
    for (Entry &e : m_entries)
        if (e.id == id)
            return &e;
    return nullptr;
}

const Downloads::Entry *Downloads::find(const QString &id) const
{
    for (const Entry &e : m_entries)
        if (e.id == id)
            return &e;
    return nullptr;
}

QVariantMap Downloads::mapOf(const Entry &e) const
{
    const QVariantMap &i = e.item;
    QString title = i.value(QStringLiteral("name")).toString();
    QString subtitle;
    const bool episode = i.contains(QStringLiteral("episode"));
    if (episode) {
        subtitle = tr("S%1 · E%2").arg(i.value(QStringLiteral("season")).toInt()).arg(i.value(QStringLiteral("episode")).toInt());
        const QString named = i.value(QStringLiteral("episodeTitle")).toString();
        if (!named.isEmpty())
            subtitle += QStringLiteral(" · ") + named;
    }
    return {{QStringLiteral("id"), e.id},
            {QStringLiteral("item"), e.item},
            {QStringLiteral("title"), title},
            {QStringLiteral("subtitle"), subtitle},
            {QStringLiteral("series"), episode},
            {QStringLiteral("metaId"), i.value(QStringLiteral("id")).toString()},
            {QStringLiteral("season"), i.value(QStringLiteral("season")).toInt()},
            {QStringLiteral("episode"), i.value(QStringLiteral("episode")).toInt()},
            {QStringLiteral("poster"), i.value(QStringLiteral("poster")).toString()},
            {QStringLiteral("background"), i.value(QStringLiteral("background")).toString()},
            {QStringLiteral("kind"), e.stream.value(QStringLiteral("kind")).toString()},
            // (which of its versions: its link, or its torrent's hash)
            {QStringLiteral("link"), e.stream.value(QStringLiteral("url")).toString()},
            {QStringLiteral("infoHash"), e.stream.value(QStringLiteral("infoHash")).toString().toLower()},
            {QStringLiteral("source"), e.stream.value(QStringLiteral("addon")).toString()},
            {QStringLiteral("state"), e.state},
            {QStringLiteral("done"), e.done},
            {QStringLiteral("size"), e.size},
            {QStringLiteral("progress"), e.state == u"done" ? 1.0 : e.size > 0 ? double(e.done) / double(e.size) : 0.0},
            {QStringLiteral("rate"), e.rate},
            {QStringLiteral("peers"), e.peers},
            // (kept in English, said in the language of now)
            {QStringLiteral("error"), e.error.isEmpty() ? QString() : tr(e.error.toUtf8().constData())},
            {QStringLiteral("path"), e.path},
            {QStringLiteral("added"), e.added},
            {QStringLiteral("finished"), e.finished}};
}

QVariantList Downloads::items() const
{
    QVariantList out;
    for (const Entry &e : m_entries)
        out << mapOf(e);
    return out;
}

int Downloads::activeCount() const
{
    int n = 0;
    for (const Entry &e : m_entries)
        if (e.state == u"looking" || e.state == u"queued" || e.state == u"downloading")
            ++n;
    return n;
}

int Downloads::readyCount() const
{
    int n = 0;
    for (const Entry &e : m_entries)
        if (e.state == u"done")
            ++n;
    return n;
}

qint64 Downloads::readyBytes() const
{
    qint64 n = 0;
    for (const Entry &e : m_entries)
        if (e.state == u"done")
            n += e.size;
    return n;
}

double Downloads::rate() const
{
    double r = 0;
    for (const Entry &e : m_entries)
        if (e.state == u"downloading")
            r += e.rate;
    return r;
}

QString Downloads::defaultFolder() const
{
    return QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::MoviesLocation) + QStringLiteral("/ARIS"));
}

QString Downloads::folder() const
{
    const QString chosen = m_settings->offlineFolder();
    return chosen.isEmpty() ? defaultFolder() : chosen;
}

QString Downloads::incomplete() const
{
    return QDir::fromNativeSeparators(folder()) + QStringLiteral("/.incomplete");
}

QString Downloads::partOf(const Entry &e) const
{
    // a direct link: one file; a torrent: a folder of its own (its files as
    // the torrent has them, the one wanted moved out once done)
    return incomplete() + QLatin1Char('/') + shortHash(e.id)
           + (e.stream.value(QStringLiteral("kind")).toString() == u"torrent" ? QString() : QStringLiteral(".part"));
}

QString Downloads::finalPath(const Entry &e) const
{
    const QVariantMap &i = e.item;
    const QString root = QDir::fromNativeSeparators(folder());
    const QString name = safeName(i.value(QStringLiteral("name")).toString());
    const QString ext = e.ext.isEmpty() ? QStringLiteral("mkv") : e.ext;
    QString path;
    if (i.contains(QStringLiteral("episode"))) {
        const int season = i.value(QStringLiteral("season")).toInt();
        const int episode = i.value(QStringLiteral("episode")).toInt();
        QString file = QStringLiteral("%1 S%2E%3").arg(name).arg(season, 2, 10, QLatin1Char('0')).arg(episode, 2, 10, QLatin1Char('0'));
        const QString title = safeName(i.value(QStringLiteral("episodeTitle")).toString());
        if (!i.value(QStringLiteral("episodeTitle")).toString().isEmpty())
            file += QStringLiteral(" - ") + title;
        path = root + QLatin1Char('/') + name + QStringLiteral("/") + tr("Season %1").arg(season) + QLatin1Char('/') + file;
    } else {
        path = root + QLatin1Char('/') + name + QLatin1Char('/') + name;
    }
    // (another file of that name already: this one beside it)
    QString candidate = path + QLatin1Char('.') + ext;
    for (int n = 2; QFileInfo::exists(candidate) && candidate != e.path; ++n)
        candidate = path + QStringLiteral(" (%1).").arg(n) + ext;
    return candidate;
}

QVariantMap Downloads::stateOf(const QString &id) const
{
    const Entry *e = find(id);
    if (!e)
        return {};
    return mapOf(*e);
}

QVariantMap Downloads::countOf(const QStringList &ids) const
{
    int ready = 0, coming = 0, failed = 0;
    for (const QString &id : ids) {
        const Entry *e = find(id);
        if (!e)
            continue;
        if (e->state == u"done")
            ++ready;
        else if (e->state == u"failed")
            ++failed;
        else
            ++coming;
    }
    return {{QStringLiteral("ready"), ready}, {QStringLiteral("coming"), coming}, {QStringLiteral("failed"), failed},
            {QStringLiteral("total"), ids.size()}};
}

QString Downloads::offlineFile(const QString &id) const
{
    const Entry *e = find(id);
    if (!e || e->state != u"done" || e->path.isEmpty() || !QFileInfo::exists(e->path))
        return {};
    return e->path;
}

bool Downloads::canDownload(const QVariantMap &stream) const
{
    const QString kind = stream.value(QStringLiteral("kind")).toString();
    if (kind == u"torrent")
        return !stream.value(QStringLiteral("infoHash")).toString().isEmpty()
               || stream.value(QStringLiteral("url")).toString().startsWith(QLatin1String("magnet:"));
    if (kind != u"direct" || stream.contains(QStringLiteral("drm")) || stream.value(QStringLiteral("offline")).toBool())
        return false;
    const QUrl url(stream.value(QStringLiteral("url")).toString());
    return (url.scheme() == u"https" || url.scheme() == u"http") && !isManifest(url.toString());
}

// ---- adding ---------------------------------------------------------------------

void Downloads::add(const QVariantMap &item)
{
    const QString id = videoIdOf(item);
    if (id.isEmpty())
        return;
    if (Entry *e = find(id)) {
        // there already: a failed or paused one goes on
        if (e->state == u"failed" || e->state == u"paused")
            retry(id);
        return;
    }
    Entry e;
    e.id = id;
    e.item = item;
    e.item.insert(QStringLiteral("videoId"), id);
    e.item.remove(QStringLiteral("start"));
    e.added = QDateTime::currentMSecsSinceEpoch();
    m_entries.prepend(e);
    look(m_entries.first());
    touch();
}

void Downloads::addWith(const QVariantMap &stream, const QVariantMap &item)
{
    const QString id = videoIdOf(item);
    if (id.isEmpty() || !canDownload(stream))
        return;
    if (Entry *e = find(id)) {
        // another link for it: that one, from the start
        stop(*e);
        QFile::remove(partOf(*e));
        QDir(partOf(*e)).removeRecursively();
        if (e->state == u"done" && !e->path.isEmpty())
            QFile::remove(e->path);
        e->stream = stream;
        e->others.clear();
        e->done = e->size = 0;
        e->error.clear();
        e->path.clear();
        e->ext.clear();
        e->attempts = 0;
        e->state = QStringLiteral("queued");
        touch();
        schedule();
        return;
    }
    Entry e;
    e.id = id;
    e.item = item;
    e.item.insert(QStringLiteral("videoId"), id);
    e.item.remove(QStringLiteral("start"));
    e.stream = stream;
    e.state = QStringLiteral("queued");
    e.added = QDateTime::currentMSecsSinceEpoch();
    m_entries.prepend(e);
    touch();
    schedule();
}

void Downloads::addAll(const QVariantList &items)
{
    // (in order: the first of them comes first, the oldest waiting)
    for (const QVariant &item : items)
        add(item.toMap());
}

void Downloads::look(Entry &e)
{
    e.state = QStringLiteral("looking");
    e.found.clear();
    e.error.clear();
    const QString type = e.item.value(QStringLiteral("type")).toString();
    e.looking = m_addons->streams(type.isEmpty() ? QStringLiteral("movie") : type, e.id);
}

void Downloads::found(int request, const QVariantList &list, bool done)
{
    Entry *e = nullptr;
    for (Entry &x : m_entries)
        if (x.looking == request && x.state == u"looking")
            e = &x;
    if (!e)
        return;
    const bool first = e->found.isEmpty();
    e->found = list;
    const QString id = e->id;
    if (done) {
        choose(id);
    } else if (first && std::any_of(list.cbegin(), list.cend(), [this](const QVariant &s) { return canDownload(s.toMap()); })) {
        // (the first ones in: a moment more for the others, as for Play)
        QTimer::singleShot(2500, this, [this, id] { choose(id); });
    }
}

void Downloads::choose(const QString &id)
{
    Entry *e = find(id);
    if (!e || e->state != u"looking")
        return;
    QVariantList fit;
    for (const QVariant &v : std::as_const(e->found))
        if (canDownload(v.toMap()))
            fit << v;
    e->looking = -1;
    e->found.clear();
    if (fit.isEmpty()) {
        fail(*e, QString::fromUtf8(QT_TR_NOOP("None of its links can be downloaded: only torrents and links to a file can.")));
        return;
    }
    e->stream = fit.takeFirst().toMap();
    e->others = fit.mid(0, 4);
    e->state = QStringLiteral("queued");
    touch();
    schedule();
}

// ---- turns -----------------------------------------------------------------------

void Downloads::schedule()
{
    int running = 0;
    for (const Entry &e : std::as_const(m_entries))
        if (e.state == u"downloading")
            ++running;
    // the torrents coming: one file of each at a time (a season in one
    // torrent comes an episode after another, each in its own folder)
    QSet<QString> busy;
    for (const Entry &e : std::as_const(m_entries))
        if (e.state == u"downloading" && !torrentOf(e.stream).isEmpty())
            busy.insert(torrentOf(e.stream));
    // the oldest waiting first
    for (int i = int(m_entries.size()) - 1; i >= 0 && running < kAtOnce; --i) {
        Entry &e = m_entries[i];
        if (e.state == u"queued") {
            const QString hash = torrentOf(e.stream);
            if (!hash.isEmpty() && busy.contains(hash))
                continue;
            if (!hash.isEmpty())
                busy.insert(hash);
            start(e);
            ++running;
        } else if (e.state == u"looking" && e.looking < 0) {
            // (looking when ARIS closed: again)
            look(e);
        }
    }
    if (running > 0 && !m_tick.isActive())
        m_tick.start();
    touch();
}

void Downloads::start(Entry &e)
{
    e.state = QStringLiteral("downloading");
    e.error.clear();
    e.rate = 0;
    QDir().mkpath(incomplete());
    if (e.stream.value(QStringLiteral("kind")).toString() == u"torrent")
        startTorrent(e);
    else
        startDirect(e);
}

void Downloads::stop(Entry &e)
{
    if (e.job) {
        e.job->cancel = true;
        e.done = e.job->done;
        e.lastJob = e.job;
        e.job.reset();
    }
    if (e.stream.value(QStringLiteral("kind")).toString() == u"torrent")
        m_torrents->stopDownload(e.id);
    e.rate = 0;
}

void Downloads::pause(const QString &id)
{
    Entry *e = find(id);
    if (!e || (e->state != u"downloading" && e->state != u"queued" && e->state != u"looking"))
        return;
    if (e->state == u"downloading" && e->stream.value(QStringLiteral("kind")).toString() == u"torrent") {
        m_torrents->pauseDownload(id, true);
        e->rate = 0;
    } else {
        stop(*e);
    }
    e->looking = -1;
    e->state = QStringLiteral("paused");
    touch();
    schedule();
}

void Downloads::resume(const QString &id)
{
    Entry *e = find(id);
    if (!e || e->state != u"paused")
        return;
    if (e->stream.isEmpty()) {
        look(*e);
        touch();
        return;
    }
    e->state = QStringLiteral("queued");
    touch();
    schedule();
}

void Downloads::pauseAll()
{
    QStringList ids;
    for (const Entry &e : std::as_const(m_entries))
        ids << e.id;
    for (const QString &id : std::as_const(ids))
        pause(id);
}

void Downloads::resumeAll()
{
    QStringList ids;
    for (const Entry &e : std::as_const(m_entries))
        if (e.state == u"paused")
            ids << e.id;
    for (const QString &id : std::as_const(ids))
        resume(id);
}

void Downloads::retry(const QString &id)
{
    Entry *e = find(id);
    if (!e)
        return;
    if (e->state == u"paused") {
        resume(id);
        return;
    }
    if (e->state != u"failed")
        return;
    e->attempts = 0;
    e->error.clear();
    // a direct link that came part of the way: from there (its link may have
    // run out: then a new one); else the best link again
    if (!e->stream.isEmpty() && e->done > 0 && e->done < e->size) {
        e->state = QStringLiteral("queued");
        touch();
        schedule();
        return;
    }
    stop(*e);
    QFile::remove(partOf(*e));
    QDir(partOf(*e)).removeRecursively();
    e->done = e->size = 0;
    e->path.clear();
    e->ext.clear();
    e->stream.clear();
    e->others.clear();
    look(*e);
    touch();
}

void Downloads::remove(const QString &id)
{
    for (int i = 0; i < m_entries.size(); ++i) {
        Entry &e = m_entries[i];
        if (e.id != id)
            continue;
        stop(e);
        const QString part = partOf(e);
        const QString path = e.path;
        m_entries.removeAt(i);
        // (once the torrent engine has let go of its files)
        QTimer::singleShot(1500, this, [this, part, path] {
            QFile::remove(part);
            QDir(part).removeRecursively();
            if (!path.isEmpty()) {
                // (a film that took long to come: to the Recycle Bin, the
                // Trash, where it can still be taken back)
                if (!QFile::moveToTrash(path))
                    QFile::remove(path);
                pruneUp(QFileInfo(path).absolutePath(), QDir::fromNativeSeparators(folder()));
            }
        });
        touch();
        schedule();
        return;
    }
}

void Downloads::removeAll(const QStringList &ids)
{
    for (const QString &id : ids)
        remove(id);
}

void Downloads::play(const QString &id)
{
    const Entry *e = find(id);
    if (!e)
        return;
    m_addons->playBest(e->item);
}

void Downloads::showFile(const QString &id)
{
    const Entry *e = find(id);
    if (!e)
        return;
    const QString path = !e->path.isEmpty() && QFileInfo::exists(e->path) ? e->path : QString();
#ifdef Q_OS_WIN
    if (!path.isEmpty()) {
        QProcess explorer;
        explorer.setProgram(QStringLiteral("explorer.exe"));
        explorer.setNativeArguments(QStringLiteral("/select,\"%1\"").arg(QDir::toNativeSeparators(path)));
        explorer.startDetached();
        return;
    }
#endif
    QDesktopServices::openUrl(QUrl::fromLocalFile(path.isEmpty() ? folder() : QFileInfo(path).absolutePath()));
}

void Downloads::openFolder()
{
    QDir().mkpath(folder());
    QDesktopServices::openUrl(QUrl::fromLocalFile(folder()));
}

QString Downloads::chooseFolder()
{
    const QString dir = QFileDialog::getExistingDirectory(nullptr, tr("Choose a Folder"), folder());
    if (dir.isEmpty())
        return {};
    m_settings->setOfflineFolder(QDir::toNativeSeparators(dir));
    return folder();
}

void Downloads::resetFolder()
{
    m_settings->setOfflineFolder(QString());
}

// ---- a direct link ---------------------------------------------------------------

void Downloads::startDirect(Entry &e)
{
    // (the one stopped a moment ago still holds the file: a moment)
    if (e.lastJob && !e.lastJob->finished) {
        const QString key = e.id;
        QTimer::singleShot(200, this, [this, key] {
            if (Entry *x = find(key); x && x->state == u"downloading" && !x->job)
                startDirect(*x);
        });
        return;
    }
    e.lastJob.reset();
    const QString part = partOf(e);
    const qint64 have = QFileInfo(part).size();
    e.done = have;
    auto job = std::make_shared<Job>();
    job->done = have;
    job->size = e.size;
    e.job = job;
    e.sampleBytes = e.done;
    e.sampleClock.restart();

    const QString url = e.stream.value(QStringLiteral("url")).toString();
    QStringList headers;
    bool agent = false;
    const QVariantMap asked = e.stream.value(QStringLiteral("headers")).toMap();
    for (auto it = asked.cbegin(); it != asked.cend(); ++it) {
        headers << it.key() + QStringLiteral(": ") + it.value().toString();
        agent = agent || it.key().compare(QLatin1String("user-agent"), Qt::CaseInsensitive) == 0;
    }
    if (!agent)
        headers << QStringLiteral("User-Agent: ARIS/") + QCoreApplication::applicationVersion();
    if (have > 0)
        headers << QStringLiteral("Range: bytes=%1-").arg(have);
    const QString filename = e.stream.value(QStringLiteral("filename")).toString();
    const QString id = e.id;
    QPointer<Downloads> self(this);
    qCInfo(lcDownloads) << "direct" << id << "from" << have;

    std::thread([self, job, id, url, headers, part, have, filename] {
        Result r;
        QFile file(part);
        bool ok = false;
        if (!file.open(QIODevice::ReadWrite)) {
            r.writeFailed = true;
        } else {
            file.seek(have);
            const auto head = [&](int status, const QByteArray &raw) {
                ok = status >= 200 && status < 300;
                if (!ok)
                    return true;   // (its body: why not, not kept)
                const auto h = headersOf(raw);
                // a stream (its pieces listed), not a file
                if (isManifestType(h.value("content-type"))) {
                    r.stream = true;
                    return false;
                }
                // the server starts over (it does not go on from a place): so does the file
                if (status == 200 && have > 0) {
                    file.resize(0);
                    file.seek(0);
                    job->done = 0;
                }
                const qint64 length = h.value("content-length").toLongLong();
                if (status == 206) {
                    const QByteArray range = h.value("content-range");
                    const qint64 total = range.mid(range.lastIndexOf('/') + 1).toLongLong();
                    job->size = total > 0 ? total : have + length;
                } else if (length > 0) {
                    job->size = length;
                }
                // its kind of file: its name, or its address, or its type
                static const QRegularExpression named(QStringLiteral("filename\\*?=(?:UTF-8'')?\"?([^\";]+)"),
                                                      QRegularExpression::CaseInsensitiveOption);
                const auto m = named.match(QString::fromUtf8(h.value("content-disposition")));
                r.ext = extOf(m.hasMatch() ? QUrl::fromPercentEncoding(m.captured(1).toUtf8()) : QString());
                if (r.ext.isEmpty())
                    r.ext = extOf(filename);
                if (r.ext.isEmpty())
                    r.ext = extOf(QUrl(url).path());
                if (r.ext.isEmpty()) {
                    const QString type = QString::fromLatin1(h.value("content-type")).section(QLatin1Char(';'), 0, 0).trimmed();
                    const QStringList suffixes = QMimeDatabase().mimeTypeForName(type).suffixes();
                    r.ext = suffixes.isEmpty() ? QStringLiteral("mp4") : suffixes.first();
                }
                return true;
            };
            const auto sink = [&](const char *data, qint64 size, qint64) {
                if (job->cancel)
                    return false;
                if (!ok)
                    return true;
                if (file.write(data, size) != size) {
                    r.writeFailed = true;
                    return false;
                }
                job->done += size;
                return true;
            };
            r.status = Http::fetch(url, headers, sink, &r.error, 60000, QByteArrayLiteral("GET"), QByteArray(), head);
            file.flush();
            file.close();
        }
        r.cancelled = job->cancel;
        QMetaObject::invokeMethod(qApp, [self, id, job, r] {
            if (self)
                self->directDone(id, job, r);
        }, Qt::QueuedConnection);
        job->finished = true;
    }).detach();
}

void Downloads::directDone(const QString &id, const std::shared_ptr<Job> &job, const Result &r)
{
    Entry *e = find(id);
    // (stopped, paused, removed, or another link since: nothing to do)
    if (!e || e->job != job || r.cancelled)
        return;
    e->job.reset();
    e->done = job->done;
    if (job->size > 0)
        e->size = job->size;
    if (!r.ext.isEmpty() && e->ext.isEmpty())
        e->ext = r.ext;
    e->rate = 0;
    if (r.writeFailed) {
        fail(*e, QString::fromUtf8(QT_TR_NOOP("The disk is full, or Aris cannot write in the downloads folder.")));
        return;
    }
    // a stream, not a file: another link, if there is one
    if (r.stream) {
        QFile::remove(partOf(*e));
        e->done = 0;
        nextLink(*e, QString::fromUtf8(QT_TR_NOOP("This link is a stream, not a file: it cannot be downloaded.")));
        return;
    }
    const bool good = r.status >= 200 && r.status < 300;
    if (good && (e->size <= 0 || e->done >= e->size)) {
        if (e->size <= 0)
            e->size = e->done;
        complete(*e, partOf(*e));
        return;
    }
    qCWarning(lcDownloads) << "direct" << id << "stopped:" << r.status << r.error;
    // never started: another link
    if (e->done == 0 && !good && !e->others.isEmpty()) {
        nextLink(*e, r.error.isEmpty() ? tr("Its server answered %1.").arg(r.status) : r.error);
        return;
    }
    // the link ran out (debrid links last a while): a new one is looked for
    if (r.status == 403 || r.status == 404 || r.status == 410) {
        // (what came of it goes: a new link may be another file)
        QFile::remove(partOf(*e));
        e->done = 0;
        e->size = 0;
        fail(*e, QString::fromUtf8(QT_TR_NOOP("Its link no longer works: Try Again looks for another.")));
        return;
    }
    // it broke off: again, from there, a few times
    if (++e->attempts <= kAttempts) {
        e->state = QStringLiteral("queued");
        const QString key = e->id;
        QTimer::singleShot(4000 * e->attempts, this, [this, key] {
            if (Entry *x = find(key); x && x->state == u"queued")
                schedule();
        });
        touch();
        return;
    }
    fail(*e, QString::fromUtf8(QT_TR_NOOP("The connection broke off: Try Again goes on from where it stopped.")));
}

// ---- a torrent -------------------------------------------------------------------

void Downloads::startTorrent(Entry &e)
{
    const QString hash = e.stream.value(QStringLiteral("infoHash")).toString();
    QString magnet = e.stream.value(QStringLiteral("url")).toString();
    if (!magnet.startsWith(QLatin1String("magnet:"))) {
        magnet = QStringLiteral("magnet:?xt=urn:btih:") + hash;
        const QString dn = e.stream.value(QStringLiteral("filename")).toString();
        magnet += QStringLiteral("&dn=") + QString::fromUtf8(QUrl::toPercentEncoding(dn.isEmpty() ? e.item.value(QStringLiteral("name")).toString() : dn));
        for (const QVariant &tr : e.stream.value(QStringLiteral("trackers")).toList())
            magnet += QStringLiteral("&tr=") + QString::fromUtf8(QUrl::toPercentEncoding(tr.toString()));
    }
    // the episode, when the torrent does not say which file it is
    QString hint;
    if (e.item.contains(QStringLiteral("episode"))) {
        const int s = e.item.value(QStringLiteral("season")).toInt();
        const int n = e.item.value(QStringLiteral("episode")).toInt();
        hint = QStringLiteral("(s0*%1[ ._-]*e0*%2(?!\\d))|((?<!\\d)%1x0*%2(?!\\d))").arg(s).arg(n);
    }
    const int file = e.stream.value(QStringLiteral("fileIdx"), -1).toInt();
    m_torrents->download(e.id, magnet, file, hint, partOf(e));
    qCInfo(lcDownloads) << "torrent" << e.id << hash;
}

void Downloads::torrentUpdate(const QString &key, const QVariantMap &info)
{
    Entry *e = find(key);
    if (!e)
        return;
    const QString state = info.value(QStringLiteral("state")).toString();
    if (state == u"failed") {
        if (e->done == 0 && !e->others.isEmpty())
            nextLink(*e, info.value(QStringLiteral("error")).toString());
        else
            fail(*e, info.value(QStringLiteral("error")).toString());
        return;
    }
    if (e->state != u"downloading" && e->state != u"paused")
        return;
    if (info.contains(QStringLiteral("size")) && info.value(QStringLiteral("size")).toLongLong() > 0) {
        e->size = info.value(QStringLiteral("size")).toLongLong();
        e->done = info.value(QStringLiteral("done")).toLongLong();
    }
    e->rate = e->state == u"paused" ? 0 : info.value(QStringLiteral("rate")).toDouble();
    e->peers = info.value(QStringLiteral("peers")).toInt();
    e->error = info.value(QStringLiteral("noVpn")).toBool() ? tr("Waiting for your VPN") : state == u"metadata" ? tr("Looking for peers…") : state == u"checking" ? tr("Checking what is already here…") : QString();
    if (state == u"done") {
        const QString from = info.value(QStringLiteral("path")).toString();
        if (e->ext.isEmpty())
            e->ext = extOf(from).isEmpty() ? QFileInfo(from).suffix().toLower() : extOf(from);
        complete(*e, from);
        return;
    }
    touch(false);
}

// ---- the end of one --------------------------------------------------------------

void Downloads::nextLink(Entry &e, const QString &error)
{
    if (e.others.isEmpty()) {
        fail(e, error);
        return;
    }
    qCInfo(lcDownloads) << e.id << "another link:" << error;
    stop(e);
    QFile::remove(partOf(e));
    QDir(partOf(e)).removeRecursively();
    e.stream = e.others.takeFirst().toMap();
    e.done = e.size = 0;
    e.ext.clear();
    e.attempts = 0;
    e.state = QStringLiteral("queued");
    touch();
    schedule();
}

void Downloads::fail(Entry &e, const QString &error)
{
    e.state = QStringLiteral("failed");
    e.error = error;
    e.rate = 0;
    e.looking = -1;
    qCWarning(lcDownloads) << e.id << "failed:" << error;
    touch();
    schedule();
}

void Downloads::complete(Entry &e, const QString &from)
{
    e.state = QStringLiteral("done");
    e.finished = QDateTime::currentMSecsSinceEpoch();
    e.rate = 0;
    e.error.clear();
    e.done = e.size;
    // named after what it is, out of the incomplete ones (a moment later
    // again, should the torrent engine still hold it)
    const QString to = finalPath(e);
    e.path = from;
    moveInto(e.id, from, to, 0);
    qCInfo(lcDownloads) << e.id << "done";
    touch();
    schedule();
}

void Downloads::moveInto(const QString &id, const QString &from, const QString &to, int tries)
{
    Entry *e = find(id);
    if (!e || e->state != u"done" || e->path != from)
        return;
    QDir().mkpath(QFileInfo(to).absolutePath());
    QFile file(from);
    if (file.rename(to)) {
        e->path = to;
        // what else the torrent left in its folder goes (unless another
        // file of the same torrent is still coming there)
        const QString part = partOf(*e);
        const QString hash = torrentOf(e->stream);
        const bool shared = !hash.isEmpty() && std::any_of(m_entries.cbegin(), m_entries.cend(), [&](const Entry &x) {
            return x.id != e->id && x.state == u"downloading" && torrentOf(x.stream) == hash;
        });
        if (QFileInfo(part).isDir() && !shared)
            QDir(part).removeRecursively();
        touch();
        return;
    }
    if (tries < 20) {
        if (tries == 0)
            qCInfo(lcDownloads) << id << "not moved yet:" << file.errorString();
        QTimer::singleShot(500, this, [this, id, from, to, tries] { moveInto(id, from, to, tries + 1); });
        return;
    }
    // (its name in plain letters, once: a disk that takes no other)
    const QString root = QDir::fromNativeSeparators(folder());
    if (to.startsWith(root + QLatin1Char('/'))) {
        const QString plain = root + plainName(to.mid(root.size()));
        if (plain != to && !QFileInfo::exists(plain)) {
            QDir().mkpath(QFileInfo(plain).absolutePath());
            if (QFile(from).rename(plain)) {
                e->path = plain;
                pruneUp(QFileInfo(to).absolutePath(), root);
                touch();
                return;
            }
            pruneUp(QFileInfo(plain).absolutePath(), root);
        }
        pruneUp(QFileInfo(to).absolutePath(), root);
    }
    // (it stays where it is: it plays from there all the same)
    qCWarning(lcDownloads) << id << "could not be moved to" << to << file.errorString();
}

// ---- now and then ------------------------------------------------------------------

void Downloads::tick()
{
    bool any = false;
    for (Entry &e : m_entries) {
        if (e.state != u"downloading")
            continue;
        any = true;
        if (e.job) {
            e.done = e.job->done;
            if (e.job->size > 0)
                e.size = e.job->size;
        }
        if (e.job && e.sampleClock.isValid()) {
            const qint64 ms = e.sampleClock.restart();
            if (ms > 0) {
                const double now = double(e.done - e.sampleBytes) * 1000.0 / double(ms);
                // (smoothed: a number that does not jump about)
                e.rate = e.rate <= 0 ? now : e.rate * 0.6 + now * 0.4;
            }
            e.sampleBytes = e.done;
        }
    }
    if (!any)
        m_tick.stop();
    touch(false);
    if (any && !m_saveLater.isActive())
        m_saveLater.start(15000);
}

void Downloads::touch(bool saveNow)
{
    ++m_revision;
    emit changed();
    if (saveNow)
        m_saveLater.start(400);
}

void Downloads::load()
{
    QFile f(storeFile());
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonArray list = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("downloads")).toArray();
    for (const QJsonValue &v : list) {
        const QJsonObject o = v.toObject();
        Entry e;
        e.id = o.value(QStringLiteral("id")).toString();
        if (e.id.isEmpty())
            continue;
        e.item = o.value(QStringLiteral("item")).toObject().toVariantMap();
        e.stream = o.value(QStringLiteral("stream")).toObject().toVariantMap();
        e.others = o.value(QStringLiteral("others")).toArray().toVariantList();
        e.state = o.value(QStringLiteral("state")).toString();
        e.done = qint64(o.value(QStringLiteral("done")).toDouble());
        e.size = qint64(o.value(QStringLiteral("size")).toDouble());
        e.error = o.value(QStringLiteral("error")).toString();
        e.path = o.value(QStringLiteral("path")).toString();
        e.ext = o.value(QStringLiteral("ext")).toString();
        e.added = qint64(o.value(QStringLiteral("added")).toDouble());
        e.finished = qint64(o.value(QStringLiteral("finished")).toDouble());
        // what was coming goes on (or is looked for again)
        if (e.state == u"downloading")
            e.state = QStringLiteral("queued");
        if (e.state == u"looking")
            e.looking = -1;
        // done, but its file is gone (deleted, or its disk not there)
        if (e.state == u"done" && !QFileInfo::exists(e.path)) {
            e.state = QStringLiteral("failed");
            e.error = QString::fromUtf8(QT_TR_NOOP("Its file is no longer in its folder: Try Again downloads it once more."));
            e.done = 0;
        }
        m_entries << e;
    }
    // what was left of ones no longer here (ARIS closed while one went)
    QSet<QString> kept;
    for (const Entry &e : std::as_const(m_entries))
        if (e.state != u"done" || e.path.startsWith(incomplete() + QLatin1Char('/')))
            kept.insert(QFileInfo(partOf(e)).fileName());
    static const QRegularExpression ours(QStringLiteral("^[0-9a-f]{16}(\\.part)?$"));
    const QFileInfoList left = QDir(incomplete()).entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::Hidden);
    for (const QFileInfo &fi : left) {
        if (!ours.match(fi.fileName()).hasMatch() || kept.contains(fi.fileName()))
            continue;
        if (fi.isDir())
            QDir(fi.absoluteFilePath()).removeRecursively();
        else
            QFile::remove(fi.absoluteFilePath());
    }
}

void Downloads::save()
{
    QJsonArray list;
    for (const Entry &e : std::as_const(m_entries)) {
        list << QJsonObject{{QStringLiteral("id"), e.id},
                            {QStringLiteral("item"), QJsonObject::fromVariantMap(e.item)},
                            {QStringLiteral("stream"), QJsonObject::fromVariantMap(e.stream)},
                            {QStringLiteral("others"), QJsonArray::fromVariantList(e.others)},
                            {QStringLiteral("state"), e.state},
                            {QStringLiteral("done"), double(e.done)},
                            {QStringLiteral("size"), double(e.size)},
                            // (kept in English, said in the language of now)
            {QStringLiteral("error"), e.error.isEmpty() ? QString() : tr(e.error.toUtf8().constData())},
                            {QStringLiteral("path"), e.path},
                            {QStringLiteral("ext"), e.ext},
                            {QStringLiteral("added"), double(e.added)},
                            {QStringLiteral("finished"), double(e.finished)}};
    }
    QSaveFile f(storeFile());
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject{{QStringLiteral("downloads"), list}}).toJson(QJsonDocument::Compact));
    f.commit();
}
