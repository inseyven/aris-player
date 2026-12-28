// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "library.h"
#include "addons.h"
#include "decodeworker.h"
#include "folders.h"
#include "settings.h"

#include <QCollator>
#include <QDataStream>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>

#include <algorithm>
#include <mutex>
#include <thread>

extern "C" {
#include <libavformat/avformat.h>
#include <libavutil/dict.h>
}

Q_LOGGING_CATEGORY(lcLibrary, "visiv.library", QtInfoMsg)

namespace {

constexpr quint32 kCacheMagic = 0x564C5131; // "VLQ1"
constexpr quint32 kCacheVersion = 5; // (5: tags read by their exact key)

QDataStream &operator<<(QDataStream &s, const MediaItem &m)
{
    return s << m.path << m.size << m.mtime << qint8(m.kind) << m.title << m.artist << m.albumArtist << m.album
             << m.genre << m.track << m.disc << m.year << m.duration << m.width << m.height << m.show << m.season
             << m.episode;
}

QDataStream &operator>>(QDataStream &s, MediaItem &m)
{
    qint8 kind = 0;
    s >> m.path >> m.size >> m.mtime >> kind >> m.title >> m.artist >> m.albumArtist >> m.album >> m.genre >> m.track
        >> m.disc >> m.year >> m.duration >> m.width >> m.height >> m.show >> m.season >> m.episode;
    m.kind = char(kind);
    return s;
}

QString dataDir()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir;
}

// accent and case insensitive key for sorting and searching
QString fold(const QString &s)
{
    QString d = s.normalized(QString::NormalizationForm_D);
    QString out;
    out.reserve(d.size());
    for (const QChar c : d)
        if (c.category() != QChar::Mark_NonSpacing)
            out.append(c.toLower());
    return out;
}

QString tag(AVDictionary *a, AVDictionary *b, const char *key)
{
    // the key itself first: with suffixes allowed, "album" found
    // "album_artist" when that came first in the file
    const AVDictionaryEntry *e = nullptr;
    for (AVDictionary *d : {a, b}) {
        if (!d)
            continue;
        e = av_dict_get(d, key, nullptr, 0);
        if (e && *e->value)
            return QString::fromUtf8(e->value).trimmed();
    }
    for (AVDictionary *d : {a, b}) {
        if (!d)
            continue;
        e = av_dict_get(d, key, nullptr, AV_DICT_IGNORE_SUFFIX);
        if (e && *e->value)
            return QString::fromUtf8(e->value).trimmed();
    }
    return {};
}

int leadingInt(const QString &s)
{
    static const QRegularExpression re(QStringLiteral("^\\s*(\\d+)"));
    const auto m = re.match(s);
    return m.hasMatch() ? m.captured(1).toInt() : 0;
}

// "Show.Name.S02E05.Episode.1080p" / "Movie.Title.2021.2160p.HDR" -> names
void parseVideoName(const QString &base, MediaItem &m)
{
    static const QRegularExpression episodeRe(
        QStringLiteral("^(.*?)[ ._\\-\\[\\(]+[sS](\\d{1,2})[ ._\\-]?[eE](\\d{1,3})"));
    static const QRegularExpression episodeRe2(QStringLiteral("^(.*?)[ ._\\-]+(\\d{1,2})x(\\d{2,3})(?:\\D|$)"));
    static const QRegularExpression yearRe(QStringLiteral("^(.*?)[ ._\\-\\(\\[]+((?:19|20)\\d\\d)(?:[ ._\\-\\)\\]]|$)"));
    static const QRegularExpression junkRe(QStringLiteral(
        "[ ._\\-\\[\\(]+(?:2160p|1080p|720p|480p|4k|uhd|bluray|blu-ray|brrip|bdrip|webrip|web-dl|webdl|web|hdtv|"
        "dvdrip|hdr10?\\+?|hdr|dv|x264|x265|h264|h265|hevc|avc|aac|ac3|dts|atmos|truehd|remux|proper|repack|"
        "extended|unrated|10bit|8bit)(?:[ ._\\-\\]\\)]|$).*$"),
        QRegularExpression::CaseInsensitiveOption);
    const auto clean = [](QString s) {
        s.replace(QLatin1Char('.'), QLatin1Char(' ')).replace(QLatin1Char('_'), QLatin1Char(' '));
        // drop "Site.com | " style prefixes
        const qsizetype bar = s.indexOf(QLatin1Char('|'));
        if (bar >= 0)
            s = s.mid(bar + 1);
        return s.simplified().remove(QRegularExpression(QStringLiteral("[\\-\\s]+$")));
    };

    auto ep = episodeRe.match(base);
    if (!ep.hasMatch())
        ep = episodeRe2.match(base);
    if (ep.hasMatch() && !ep.captured(1).trimmed().isEmpty()) {
        m.show = clean(ep.captured(1));
        m.season = ep.captured(2).toInt();
        m.episode = ep.captured(3).toInt();
        QString rest = base.mid(ep.capturedEnd(3));
        rest.remove(junkRe);
        rest = clean(rest).remove(QRegularExpression(QStringLiteral("^[\\s\\-–—:]+")));
        m.title = rest.isEmpty() ? QStringLiteral("%1 %2").arg(QObject::tr("Episode")).arg(m.episode) : rest;
        return;
    }
    const auto y = yearRe.match(base);
    if (y.hasMatch() && !y.captured(1).trimmed().isEmpty()) {
        m.title = clean(y.captured(1));
        m.year = y.captured(2).toInt();
        return;
    }
    QString t = base;
    t.remove(junkRe);
    m.title = clean(t);
    if (m.title.isEmpty())
        m.title = base;
}

MediaItem readMedia(const QFileInfo &fi, char kind)
{
    MediaItem m;
    m.path = QDir::cleanPath(fi.absoluteFilePath());
    m.size = fi.size();
    m.mtime = fi.lastModified().toMSecsSinceEpoch();
    m.kind = kind;

    // (read by the decoding helper: a file that breaks FFmpeg ends that)
    const QVariantMap p = DecodeWorker::probe(m.path);
    m.title = p.value(QStringLiteral("title")).toString();
    m.artist = p.value(QStringLiteral("artist")).toString();
    m.albumArtist = p.value(QStringLiteral("albumArtist")).toString();
    m.album = p.value(QStringLiteral("album")).toString();
    m.genre = p.value(QStringLiteral("genre")).toString();
    m.track = p.value(QStringLiteral("track")).toInt();
    m.disc = p.value(QStringLiteral("disc")).toInt();
    m.year = p.value(QStringLiteral("year")).toInt();
    m.duration = p.value(QStringLiteral("duration")).toDouble();
    m.width = p.value(QStringLiteral("width")).toInt();
    m.height = p.value(QStringLiteral("height")).toInt();

    if (kind == 'v') {
        // container titles of videos are mostly release names or a camera's
        // default: the file name says what it is (and show / season / episode / year)
        parseVideoName(fi.completeBaseName(), m);
    } else if (m.title.isEmpty()) {
        m.title = fi.completeBaseName();
    }
    if (kind == 'a' && m.album.isEmpty())
        m.album = fi.dir().dirName();
    return m;
}

} // namespace

QVariantMap probeHere(const QString &path)
{
    QVariantMap out;
    AVFormatContext *ctx = nullptr;
    AVDictionary *opts = nullptr;
    av_dict_set(&opts, "probesize", "2000000", 0);
    av_dict_set(&opts, "analyzeduration", "1000000", 0);
    const QByteArray file = path.toUtf8();
    if (avformat_open_input(&ctx, file.constData(), nullptr, &opts) == 0) {
        avformat_find_stream_info(ctx, nullptr);
        AVDictionary *streamTags = ctx->nb_streams > 0 ? ctx->streams[0]->metadata : nullptr;
        out.insert(QStringLiteral("title"), tag(ctx->metadata, streamTags, "title"));
        out.insert(QStringLiteral("artist"), tag(ctx->metadata, streamTags, "artist"));
        QString albumArtist = tag(ctx->metadata, streamTags, "album_artist");
        if (albumArtist.isEmpty())
            albumArtist = tag(ctx->metadata, streamTags, "albumartist");
        out.insert(QStringLiteral("albumArtist"), albumArtist);
        out.insert(QStringLiteral("album"), tag(ctx->metadata, streamTags, "album"));
        out.insert(QStringLiteral("genre"), tag(ctx->metadata, streamTags, "genre"));
        out.insert(QStringLiteral("track"), leadingInt(tag(ctx->metadata, streamTags, "track")));
        out.insert(QStringLiteral("disc"), leadingInt(tag(ctx->metadata, streamTags, "disc")));
        int year = leadingInt(tag(ctx->metadata, streamTags, "date"));
        if (year < 1000)
            year = leadingInt(tag(ctx->metadata, streamTags, "year"));
        out.insert(QStringLiteral("year"), year);
        if (ctx->duration > 0)
            out.insert(QStringLiteral("duration"), ctx->duration / double(AV_TIME_BASE));
        for (unsigned i = 0; i < ctx->nb_streams; ++i) {
            const AVStream *st = ctx->streams[i];
            if (st->codecpar->codec_type == AVMEDIA_TYPE_VIDEO && !(st->disposition & AV_DISPOSITION_ATTACHED_PIC)) {
                out.insert(QStringLiteral("width"), st->codecpar->width);
                out.insert(QStringLiteral("height"), st->codecpar->height);
                break;
            }
        }
        avformat_close_input(&ctx);
    }
    av_dict_free(&opts);
    return out;
}

// ---- setup ------------------------------------------------------------------

static QString titleFromUrl(const QString &u)
{
    const QUrl url(u);
    return url.isLocalFile() ? QFileInfo(url.toLocalFile()).completeBaseName() : url.host() + url.path();
}


Library::Library(Settings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
{
    // (what played last, worked out: forgotten before anyone hears of a change)
    for (const auto change : {&Library::historyChanged, &Library::changed})
        connect(this, change, this, [this] { m_recentsKnown = false; });
    loadCache();
    loadState();
    if (m_history.isEmpty()) {
        // first run with history: what Home already lists, as "Earlier"
        for (const QString &u : settings->recentFiles())
            m_history.append({u, titleFromUrl(u), 0});
    }
    rebuild();
    connect(settings, &Settings::foldersChanged, this, &Library::rescan);
    // scan shortly after start, once the window is up
    QTimer::singleShot(1500, this, &Library::rescan);
}

Library::~Library()
{
    m_cancel = true;
}

void Library::loadCache()
{
    QFile f(dataDir() + QStringLiteral("/library.cache"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    QDataStream s(&f);
    quint32 magic = 0, version = 0;
    s >> magic >> version;
    if (magic != kCacheMagic || version != kCacheVersion)
        return;
    qint32 count = 0;
    s >> count;
    for (qint32 i = 0; i < count && s.status() == QDataStream::Ok; ++i) {
        MediaItem m;
        s >> m;
        m_cache.insert(m.path, m);
    }
}

void Library::saveCache() const
{
    QSaveFile f(dataDir() + QStringLiteral("/library.cache"));
    if (!f.open(QIODevice::WriteOnly))
        return;
    QDataStream s(&f);
    s << kCacheMagic << kCacheVersion << qint32(m_cache.size());
    for (const MediaItem &m : m_cache)
        s << m;
    f.commit();
}

void Library::loadState()
{
    QFile f(dataDir() + QStringLiteral("/library-state.json"));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    for (const QJsonValue &v : o.value(QStringLiteral("history")).toArray()) {
        const QJsonObject h = v.toObject();
        m_history.append({h.value(QStringLiteral("url")).toString(), h.value(QStringLiteral("title")).toString(),
                          qint64(h.value(QStringLiteral("time")).toDouble()),
                          h.value(QStringLiteral("duration")).toDouble(), h.value(QStringLiteral("position")).toDouble()});
    }
    m_streams = o.value(QStringLiteral("streams")).toArray().toVariantList();
    for (const QJsonValue &v : o.value(QStringLiteral("watched")).toArray())
        m_watched.insert(v.toString());
    for (const QJsonValue &v : o.value(QStringLiteral("unwatched")).toArray())
        m_unwatched.insert(v.toString());
    const QJsonObject edits = o.value(QStringLiteral("edits")).toObject();
    for (auto it = edits.constBegin(); it != edits.constEnd(); ++it)
        m_edits.insert(it.key(), it.value().toObject().toVariantMap());
}


void Library::saveState() const
{
    QJsonArray history;
    for (const HistoryEntry &h : m_history)
        history.append(QJsonObject{{QStringLiteral("url"), h.url}, {QStringLiteral("title"), h.title},
                                   {QStringLiteral("time"), double(h.time)},
                                   {QStringLiteral("duration"), h.duration}, {QStringLiteral("position"), h.position}});
    QSaveFile f(dataDir() + QStringLiteral("/library-state.json"));
    if (!f.open(QIODevice::WriteOnly))
        return;
    QJsonObject edits;
    for (auto it = m_edits.constBegin(); it != m_edits.constEnd(); ++it)
        edits.insert(it.key(), QJsonObject::fromVariantMap(it.value()));
    QJsonArray watched, unwatched;
    for (const QString &u : m_watched)
        watched.append(u);
    for (const QString &u : m_unwatched)
        unwatched.append(u);
    f.write(QJsonDocument(QJsonObject{{QStringLiteral("history"), history},
                                      {QStringLiteral("streams"), QJsonArray::fromVariantList(m_streams)},
                                      {QStringLiteral("watched"), watched},
                                      {QStringLiteral("unwatched"), unwatched},
                                      {QStringLiteral("edits"), edits}})
                .toJson(QJsonDocument::Compact));
    f.commit();
}

// ---- scanning ---------------------------------------------------------------

void Library::rescan()
{
    const int generation = ++m_scanGeneration;
    m_cancel = false;
    if (!m_scanning) {
        m_scanning = true;
        emit scanningChanged();
    }
    m_done = 0;
    m_total = 0;
    emit progressChanged();

    struct Shared {
        std::atomic<int> done{0};
        std::atomic<int> total{0};
    };
    auto shared = std::make_shared<Shared>();
    auto *poll = new QTimer(this);
    poll->setInterval(250);
    connect(poll, &QTimer::timeout, this, [this, shared, generation, poll] {
        if (generation != m_scanGeneration) {
            poll->deleteLater();
            return;
        }
        m_done = shared->done;
        m_total = shared->total;
        emit progressChanged();
    });
    poll->start();

    const QStringList folders = m_settings->folders();
    const QHash<QString, MediaItem> cache = m_cache;
    std::thread([this, folders, cache, generation, shared, poll] {
        // 1. the files
        struct Job { QFileInfo info; char kind; };
        QVector<Job> jobs;
        for (const QString &root : folders) {
            QDirIterator it(root, QDir::Files | QDir::Readable | QDir::NoDotAndDotDot, QDirIterator::Subdirectories);
            while (it.hasNext() && !m_cancel) {
                it.next();
                const QFileInfo fi = it.fileInfo();
                if (fi.isHidden() || fi.absoluteFilePath().contains(QLatin1String("/.")))
                    continue;
                const QString kind = Folders::kindOf(fi.suffix());
                if (kind == u"audio" || kind == u"video")
                    jobs.append({fi, kind == u"audio" ? 'a' : 'v'});
            }
        }
        shared->total = int(jobs.size());

        // 2. metadata, reusing unchanged files
        QHash<QString, MediaItem> result;
        result.reserve(jobs.size());
        std::mutex lock;
        std::atomic<int> next{0};
        const auto work = [&] {
            for (int i = next++; i < jobs.size() && !m_cancel; i = next++) {
                const Job &job = jobs.at(i);
                const QString path = QDir::cleanPath(job.info.absoluteFilePath());
                const auto cached = cache.constFind(path);
                MediaItem m;
                if (cached != cache.constEnd() && cached->size == job.info.size()
                    && cached->mtime == job.info.lastModified().toMSecsSinceEpoch())
                    m = *cached;
                else
                    m = readMedia(job.info, job.kind);
                {
                    std::lock_guard<std::mutex> g(lock);
                    result.insert(path, std::move(m));
                }
                ++shared->done;
            }
        };
        const int threads = std::clamp(int(std::thread::hardware_concurrency()) / 2, 2, 8);
        std::vector<std::thread> pool;
        for (int t = 0; t < threads; ++t)
            pool.emplace_back(work);
        for (auto &t : pool)
            t.join();

        if (m_cancel)
            return;
        QMetaObject::invokeMethod(this, [this, result, generation, poll] {
            poll->deleteLater();
            if (generation != m_scanGeneration)
                return;
            finishScan(result);
        }, Qt::QueuedConnection);
    }).detach();
}

void Library::finishScan(QHash<QString, MediaItem> items)
{
    m_cache = std::move(items);
    saveCache();
    rebuild();
    m_scanning = false;
    m_done = m_total;
    emit progressChanged();
    emit scanningChanged();
    qCInfo(lcLibrary) << "library:" << m_songs.size() << "songs," << videoCount() << "videos";
}

void Library::rebuild()
{
    // only what is inside the current folders
    const QStringList folders = m_settings->folders();
    const auto inFolders = [&folders](const QString &path) {
        for (const QString &f : folders)
            if (path == f || path.startsWith(f.endsWith(QLatin1Char('/')) ? f : f + QLatin1Char('/')))
                return true;
        return false;
    };

    m_items.clear();
    for (const MediaItem &m : std::as_const(m_cache)) {
        if (!inFolders(m.path))
            continue;
        m_items.append(m);
        if (m_edits.contains(m.path))
            applyEdits(m_items.last());
    }

    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    const auto artistOf = [](const MediaItem &m) {
        return !m.albumArtist.isEmpty() ? m.albumArtist : (!m.artist.isEmpty() ? m.artist : tr("Unknown Artist"));
    };
    std::sort(m_items.begin(), m_items.end(), [&](const MediaItem &a, const MediaItem &b) {
        if (a.kind != b.kind)
            return a.kind < b.kind;
        if (a.kind == 'a') {
            if (int c = collator.compare(artistOf(a), artistOf(b)))
                return c < 0;
            if (int c = collator.compare(a.album, b.album))
                return c < 0;
            if (a.disc != b.disc)
                return a.disc < b.disc;
            if (a.track != b.track)
                return a.track < b.track;
            return collator.compare(a.title, b.title) < 0;
        }
        if (int c = collator.compare(a.show, b.show))
            return c < 0;
        if (a.season != b.season)
            return a.season < b.season;
        if (a.episode != b.episode)
            return a.episode < b.episode;
        return collator.compare(a.title, b.title) < 0;
    });

    m_songs.clear(); m_movies.clear(); m_episodes.clear(); m_clips.clear();
    m_albums.clear(); m_artists.clear(); m_genres.clear(); m_shows.clear(); m_byPath.clear();
    for (int i = 0; i < m_items.size(); ++i) {
        const MediaItem &m = m_items.at(i);
        m_byPath.insert(m.path, i);
        if (m.kind == 'a') {
            m_songs.append(i);
            m_albums[fold(artistOf(m)) + QChar(0x1f) + fold(m.album)].append(i);
            m_artists[artistOf(m)].append(i);
            if (!m.genre.isEmpty())
                m_genres[m.genre].append(i);
        } else if (!m.show.isEmpty()) {
            m_episodes.append(i);
            m_shows[m.show].append(i);
        } else if (m.duration >= 40 * 60 || (m.duration <= 0 && m.size > 700ll * 1024 * 1024)) {
            m_movies.append(i);
        } else {
            m_clips.append(i);
        }
    }
    ++m_revision;
    emit changed();
}

// ---- maps for QML -----------------------------------------------------------

static QString fileUrl(const QString &path) { return QUrl::fromLocalFile(path).toString(); }

QVariantMap Library::songMap(int i) const
{
    const MediaItem &m = m_items.at(i);
    const QString artist = !m.artist.isEmpty() ? m.artist : (!m.albumArtist.isEmpty() ? m.albumArtist : tr("Unknown Artist"));
    const QString albumArtist = !m.albumArtist.isEmpty() ? m.albumArtist : artist;
    return {
        {QStringLiteral("url"), fileUrl(m.path)},
        {QStringLiteral("path"), m.path},
        {QStringLiteral("title"), m.title},
        {QStringLiteral("artist"), artist},
        {QStringLiteral("album"), m.album},
        {QStringLiteral("albumKey"), fold(albumArtist) + QChar(0x1f) + fold(m.album)},
        {QStringLiteral("albumArtist"), albumArtist},
        {QStringLiteral("genre"), m.genre},
        {QStringLiteral("track"), m.track},
        {QStringLiteral("disc"), m.disc},
        {QStringLiteral("year"), m.year},
        {QStringLiteral("duration"), m.duration},
    };
}

// "Drama; Comedy" (a file's tag) → ["Drama", "Comedy"]
static QStringList genresOf(const QString &tag)
{
    QStringList out;
    for (const QString &g : tag.split(QRegularExpression(QStringLiteral("\\s*[;,/]\\s*")), Qt::SkipEmptyParts))
        if (!out.contains(g.trimmed(), Qt::CaseInsensitive))
            out << g.trimmed();
    return out;
}

// a title still looking like a release name ("Site.com | Film.Name.2023"):
// what that says (a library scanned before the names were read this way)
static QString tidyTitle(const QString &title, const QString &show)
{
    if (!show.isEmpty() || title.isEmpty())
        return title;
    const bool raw = title.contains(QLatin1Char('|')) || (title.count(QLatin1Char('.')) >= 2 && !title.contains(QLatin1Char(' ')));
    if (!raw)
        return title;
    MediaItem named;
    parseVideoName(title, named);
    return named.show.isEmpty() ? named.title : named.show + QStringLiteral(" · ") + named.title;
}

QVariantMap Library::videoMap(int i) const
{
    const MediaItem &m = m_items.at(i);
    return {
        {QStringLiteral("url"), fileUrl(m.path)},
        {QStringLiteral("path"), m.path},
        {QStringLiteral("title"), tidyTitle(m.title, m.show)},
        {QStringLiteral("year"), m.year},
        {QStringLiteral("duration"), m.duration},
        {QStringLiteral("width"), m.width},
        {QStringLiteral("height"), m.height},
        {QStringLiteral("show"), m.show},
        {QStringLiteral("season"), m.season},
        {QStringLiteral("episode"), m.episode},
        {QStringLiteral("kind"), !m.show.isEmpty() ? QStringLiteral("episode") : QStringLiteral("video")},
        {QStringLiteral("genres"), genresOf(m.genre)},
        {QStringLiteral("added"), m.mtime},
    };
}

QVariantList Library::albums() const
{
    QVariantList out;
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    QVector<QString> keys = m_albums.keys().toVector();
    std::sort(keys.begin(), keys.end(), [&](const QString &a, const QString &b) {
        const MediaItem &x = m_items.at(m_albums.value(a).first());
        const MediaItem &y = m_items.at(m_albums.value(b).first());
        if (int c = collator.compare(x.album, y.album))
            return c < 0;
        return a < b;
    });
    for (const QString &key : keys) {
        const QVector<int> &tracks = m_albums.value(key);
        const QVariantMap first = songMap(tracks.first());
        int year = 0;
        double duration = 0;
        for (int i : tracks) {
            year = std::max(year, m_items.at(i).year);
            duration += m_items.at(i).duration;
        }
        out.append(QVariantMap{
            {QStringLiteral("key"), key},
            {QStringLiteral("title"), first.value(QStringLiteral("album"))},
            {QStringLiteral("artist"), first.value(QStringLiteral("albumArtist"))},
            {QStringLiteral("year"), year},
            {QStringLiteral("count"), int(tracks.size())},
            {QStringLiteral("duration"), duration},
            {QStringLiteral("cover"), first.value(QStringLiteral("url"))},
        });
    }
    return out;
}

QVariantMap Library::album(const QString &key) const
{
    const QVector<int> tracks = m_albums.value(key);
    if (tracks.isEmpty())
        return {};
    QVariantList songs;
    int year = 0;
    double duration = 0;
    QString genre;
    for (int i : tracks) {
        songs.append(songMap(i));
        year = std::max(year, m_items.at(i).year);
        duration += m_items.at(i).duration;
        if (genre.isEmpty())
            genre = m_items.at(i).genre;
    }
    const QVariantMap first = songs.first().toMap();
    return {
        {QStringLiteral("key"), key},
        {QStringLiteral("title"), first.value(QStringLiteral("album"))},
        {QStringLiteral("artist"), first.value(QStringLiteral("albumArtist"))},
        {QStringLiteral("year"), year},
        {QStringLiteral("genre"), genre},
        {QStringLiteral("duration"), duration},
        {QStringLiteral("cover"), first.value(QStringLiteral("url"))},
        {QStringLiteral("songs"), songs},
    };
}

QVariantList Library::artists() const
{
    QVariantList out;
    QStringList names = m_artists.keys();
    QCollator collator;
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(names.begin(), names.end(), [&](const QString &a, const QString &b) { return collator.compare(a, b) < 0; });
    for (const QString &name : names) {
        const QVector<int> &tracks = m_artists.value(name);
        QSet<QString> albums;
        for (int i : tracks)
            albums.insert(fold(m_items.at(i).album));
        out.append(QVariantMap{
            {QStringLiteral("name"), name},
            {QStringLiteral("albums"), int(albums.size())},
            {QStringLiteral("songs"), int(tracks.size())},
            {QStringLiteral("cover"), fileUrl(m_items.at(tracks.first()).path)},
        });
    }
    return out;
}

QVariantMap Library::artist(const QString &name) const
{
    const QVector<int> tracks = m_artists.value(name);
    QVariantList songs;
    QStringList albumKeys;
    for (int i : tracks) {
        const QVariantMap s = songMap(i);
        songs.append(s);
        const QString key = s.value(QStringLiteral("albumKey")).toString();
        if (!albumKeys.contains(key))
            albumKeys.append(key);
    }
    QVariantList albums;
    const QVariantList all = this->albums();
    for (const QVariant &a : all)
        if (albumKeys.contains(a.toMap().value(QStringLiteral("key")).toString()))
            albums.append(a);
    return {{QStringLiteral("name"), name}, {QStringLiteral("albums"), albums}, {QStringLiteral("songs"), songs},
            {QStringLiteral("cover"), tracks.isEmpty() ? QString() : fileUrl(m_items.at(tracks.first()).path)}};
}

QVariantList Library::songs(const QString &sort) const
{
    QVector<int> order = m_songs;
    if (sort == u"title" || sort == u"recent") {
        QCollator collator;
        collator.setNumericMode(true);
        collator.setCaseSensitivity(Qt::CaseInsensitive);
        if (sort == u"title")
            std::sort(order.begin(), order.end(), [&](int a, int b) { return collator.compare(m_items.at(a).title, m_items.at(b).title) < 0; });
        else
            std::sort(order.begin(), order.end(), [&](int a, int b) { return m_items.at(a).mtime > m_items.at(b).mtime; });
    }
    QVariantList out;
    out.reserve(order.size());
    for (int i : order)
        out.append(songMap(i));
    return out;
}

QVariantList Library::genres() const
{
    QVariantList out;
    QStringList names = m_genres.keys();
    QCollator collator;
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(names.begin(), names.end(), [&](const QString &a, const QString &b) { return collator.compare(a, b) < 0; });
    for (const QString &name : names) {
        const QVector<int> &tracks = m_genres.value(name);
        out.append(QVariantMap{{QStringLiteral("name"), name}, {QStringLiteral("songs"), int(tracks.size())},
                               {QStringLiteral("cover"), fileUrl(m_items.at(tracks.first()).path)}});
    }
    return out;
}

QVariantMap Library::genre(const QString &name) const
{
    QVariantList songs;
    for (int i : m_genres.value(name))
        songs.append(songMap(i));
    return {{QStringLiteral("name"), name}, {QStringLiteral("songs"), songs}};
}

QVariantList Library::movies() const
{
    QVariantList out;
    for (int i : m_movies)
        out.append(videoMap(i));
    QStringList shows = m_shows.keys();
    for (const QString &show : shows) {
        const QVector<int> &eps = m_shows.value(show);
        QSet<int> seasons;
        // (its first year, its genres, its latest episode added)
        int year = 0;
        qint64 added = 0;
        QStringList genres;
        for (int i : eps) {
            const MediaItem &e = m_items.at(i);
            seasons.insert(e.season);
            if (e.year > 0 && (year == 0 || e.year < year))
                year = e.year;
            added = std::max(added, e.mtime);
            for (const QString &g : genresOf(e.genre))
                if (!genres.contains(g, Qt::CaseInsensitive))
                    genres << g;
        }
        out.append(QVariantMap{
            {QStringLiteral("kind"), QStringLiteral("show")},
            {QStringLiteral("title"), show},
            {QStringLiteral("show"), show},
            {QStringLiteral("count"), int(eps.size())},
            {QStringLiteral("seasons"), int(seasons.size())},
            {QStringLiteral("seasonList"), [&] { QVariantList l; for (int s : seasons) l << s; return l; }()},
            {QStringLiteral("url"), fileUrl(m_items.at(eps.first()).path)},
            {QStringLiteral("year"), year},
            {QStringLiteral("genres"), genres},
            {QStringLiteral("added"), added},
        });
    }
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(out.begin(), out.end(), [&](const QVariant &a, const QVariant &b) {
        return collator.compare(a.toMap().value(QStringLiteral("title")).toString(),
                                b.toMap().value(QStringLiteral("title")).toString()) < 0;
    });
    return out;
}

QVariantMap Library::show(const QString &name) const
{
    QVariantList seasons;
    QVariantList current;
    int season = -1;
    const QVector<int> eps = m_shows.value(name);
    for (int i : eps) {
        const MediaItem &m = m_items.at(i);
        if (m.season != season && !current.isEmpty()) {
            seasons.append(QVariantMap{{QStringLiteral("season"), season}, {QStringLiteral("episodes"), current}});
            current.clear();
        }
        season = m.season;
        current.append(videoMap(i));
    }
    if (!current.isEmpty())
        seasons.append(QVariantMap{{QStringLiteral("season"), season}, {QStringLiteral("episodes"), current}});
    return {{QStringLiteral("name"), name}, {QStringLiteral("seasons"), seasons}, {QStringLiteral("count"), int(eps.size())},
            {QStringLiteral("cover"), eps.isEmpty() ? QString() : fileUrl(m_items.at(eps.first()).path)}};
}

QVariantList Library::clips() const
{
    QVariantList out;
    for (int i : m_clips)
        out.append(videoMap(i));
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("title")).toString().compare(b.toMap().value(QStringLiteral("title")).toString(),
                                                                          Qt::CaseInsensitive) < 0;
    });
    return out;
}

QVariantMap Library::search(const QString &query) const
{
    const QStringList words = fold(query).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    if (words.isEmpty())
        return {};
    const auto matches = [&words](const QString &hay) {
        const QString h = fold(hay);
        for (const QString &w : words)
            if (!h.contains(w))
                return false;
        return true;
    };
    QVariantList songs, videos, albums, artists, playlists;
    for (int i : m_songs) {
        const MediaItem &m = m_items.at(i);
        if (songs.size() < 100 && matches(m.title + QLatin1Char(' ') + m.artist + QLatin1Char(' ') + m.album))
            songs.append(songMap(i));
    }
    for (const QVector<int> *list : {&m_movies, &m_episodes, &m_clips})
        for (int i : *list) {
            const MediaItem &m = m_items.at(i);
            if (videos.size() < 100 && matches(m.title + QLatin1Char(' ') + m.show + QLatin1Char(' ') + QFileInfo(m.path).completeBaseName()))
                videos.append(videoMap(i));
        }
    for (const QVariant &a : this->albums()) {
        const QVariantMap m = a.toMap();
        if (albums.size() < 50 && matches(m.value(QStringLiteral("title")).toString() + QLatin1Char(' ') + m.value(QStringLiteral("artist")).toString()))
            albums.append(a);
    }
    for (const QVariant &a : this->artists())
        if (artists.size() < 50 && matches(a.toMap().value(QStringLiteral("name")).toString()))
            artists.append(a);
    for (const QVariant &p : this->playlists())
        if (matches(p.toMap().value(QStringLiteral("name")).toString()))
            playlists.append(p);
    return {{QStringLiteral("songs"), songs}, {QStringLiteral("videos"), videos}, {QStringLiteral("albums"), albums},
            {QStringLiteral("artists"), artists}, {QStringLiteral("playlists"), playlists}};
}

void Library::applyEdits(MediaItem &m) const
{
    const QVariantMap e = m_edits.value(m.path);
    const auto text = [&e](const char *key, QString &field) {
        const QString v = e.value(QLatin1String(key)).toString();
        if (!v.isEmpty())
            field = v;
    };
    const auto number = [&e](const char *key, int &field) {
        const int v = leadingInt(e.value(QLatin1String(key)).toString());
        if (v > 0)
            field = v;
    };
    text("title", m.title);
    text("artist", m.artist);
    text("album_artist", m.albumArtist);
    text("album", m.album);
    text("genre", m.genre);
    text("show", m.show);
    number("track", m.track);
    number("disc", m.disc);
    number("date", m.year);
    number("season_number", m.season);
    number("episode_sort", m.episode);
}

void Library::setEdits(const QString &path, const QVariantMap &fields)
{
    const QString key = QDir::cleanPath(QDir::fromNativeSeparators(path));
    if (fields.isEmpty() ? !m_edits.contains(key) : m_edits.value(key) == fields)
        return;
    if (fields.isEmpty())
        m_edits.remove(key);
    else
        m_edits.insert(key, fields);
    saveState();
    rebuild();
}

void Library::refreshFile(const QString &path)
{
    const QString key = QDir::cleanPath(QDir::fromNativeSeparators(path));
    const QFileInfo fi(key);
    const QString kind = Folders::kindOf(fi.suffix());
    if (!fi.exists() || (kind != u"audio" && kind != u"video"))
        return;
    m_cache.insert(key, readMedia(fi, kind == u"audio" ? 'a' : 'v'));
    saveCache();
    rebuild();
}

QVariantMap Library::moveToTrash(const QVariantList &urls)
{
    int moved = 0, failed = 0;
    QString error;
    for (const QVariant &v : urls) {
        const QUrl url(v.toString());
        if (!url.isLocalFile())
            continue;
        const QString key = QDir::cleanPath(url.toLocalFile());
        QFile file(key);
        if (!file.exists() || !file.moveToTrash()) {
            ++failed;
            if (error.isEmpty())
                error = file.exists() ? file.errorString() : tr("It is not there any more.");
            continue;
        }
        ++moved;
        m_cache.remove(key);
        removeFromHistory(url.toString());
    }
    if (moved > 0) {
        saveCache();
        rebuild();
    }
    qCInfo(lcLibrary) << "to the recycle bin:" << moved << "moved," << failed << "not";
    return {{QStringLiteral("moved"), moved}, {QStringLiteral("failed"), failed}, {QStringLiteral("error"), error}};
}

QVariantMap Library::info(const QString &url) const
{
    const QUrl u(url);
    QString path = u.isLocalFile() ? u.toLocalFile() : url; // queue entries can be plain paths
    path = QDir::cleanPath(QDir::fromNativeSeparators(path));
    const int i = m_byPath.value(path, -1);
    if (i < 0)
        return {};
    return m_items.at(i).kind == 'a' ? songMap(i) : videoMap(i);
}

// ---- history ----------------------------------------------------------------

void Library::notePlayed(const QUrl &url, const QString &title, double duration)
{
    const QString u = url.toString();
    // (nor VS mode's test pictures)
    if (u.isEmpty() || (u.contains(QLatin1String("/aris-patterns/")) && u.endsWith(QLatin1String(".mkv"))))
        return;
    double position = 0;
    for (const HistoryEntry &h : std::as_const(m_history))
        if (h.url == u)
            position = h.position;
    m_history.erase(std::remove_if(m_history.begin(), m_history.end(), [&u](const HistoryEntry &h) { return h.url == u; }),
                    m_history.end());
    m_history.prepend({u, title, QDateTime::currentMSecsSinceEpoch(), duration, position});
    while (m_history.size() > 300)
        m_history.removeLast();
    saveState();
    ++m_historyRevision;
    emit historyChanged();
}

void Library::notePosition(const QUrl &url, double position, double duration)
{
    const QString u = url.toString();
    for (HistoryEntry &h : m_history) {
        if (h.url != u)
            continue;
        if (duration > 0)
            h.duration = duration;
        // the end counts as watched
        h.position = (h.duration > 0 && position > h.duration - 20) ? h.duration : position;
        saveState();
        if (m_held) {
            m_heldNews = true;
            return;
        }
        ++m_historyRevision;
        emit historyChanged();
        return;
    }
}

void Library::setHeld(bool on)
{
    if (m_held == on)
        return;
    m_held = on;
    emit heldChanged();
    if (!on && m_heldNews) {
        m_heldNews = false;
        ++m_historyRevision;
        emit historyChanged();
    }
}

QVariantMap Library::progress(const QString &url) const
{
    double position = 0, duration = 0;
    for (const HistoryEntry &h : m_history) {
        if (h.url != url)
            continue;
        position = h.position;
        duration = h.duration;
        break;
    }
    if (duration <= 0) {
        const QUrl u(url);
        const int i = u.isLocalFile() ? m_byPath.value(QDir::cleanPath(u.toLocalFile()), -1) : -1;
        if (i >= 0)
            duration = m_items.at(i).duration;
    }
    const bool seen = duration > 0 && position > 0 && position / duration >= 0.95;
    const bool watched = m_watched.contains(url) || (seen && !m_unwatched.contains(url));
    return {{QStringLiteral("position"), position}, {QStringLiteral("duration"), duration},
            {QStringLiteral("watched"), watched},
            // left halfway: something to resume
            {QStringLiteral("started"), !watched && position > 30 && duration > 0 && position / duration < 0.95}};
}

bool Library::isWatched(const QString &url) const
{
    return progress(url).value(QStringLiteral("watched")).toBool();
}

void Library::setWatched(const QString &url, bool watched)
{
    setWatchedAll({url}, watched);
}

void Library::setWatchedAll(const QVariantList &urls, bool watched)
{
    for (const QVariant &v : urls) {
        const QString url = v.toString();
        if (watched) {
            m_watched.insert(url);
            m_unwatched.remove(url);
        } else {
            m_watched.remove(url);
            m_unwatched.insert(url);
            // (and its position goes back to the start)
            for (HistoryEntry &h : m_history)
                if (h.url == url)
                    h.position = 0;
        }
    }
    saveState();
    ++m_historyRevision;
    emit historyChanged();
    QStringList list;
    for (const QVariant &v : urls)
        list << v.toString();
    emit watchedMarked(list, watched);
}

QVariantList Library::recents() const
{
    if (m_recentsKnown)
        return m_recents;
    m_recents = recentsNow();
    // (until something changes, or this turn of the interface ends)
    m_recentsKnown = true;
    QMetaObject::invokeMethod(const_cast<Library *>(this), [this] { m_recentsKnown = false; m_recents.clear(); }, Qt::QueuedConnection);
    return m_recents;
}
QVariantList Library::recentsNow() const
{
    // (what a file's name says, read once)
    static QHash<QString, MediaItem> read;
    QHash<QString, int> byPath;
    for (int i = 0; i < m_items.size(); ++i)
        byPath.insert(m_items.at(i).path, i);
    QVariantList out;
    for (const HistoryEntry &h : m_history) {
        const QUrl url(h.url);
        QString kind = QStringLiteral("stream");
        // the file's name (a torrent's file or a link's, too)
        const QFileInfo file(url.isLocalFile() ? url.toLocalFile() : url.path());
        if (url.isLocalFile()) {
            const QString k = Folders::kindOf(file.suffix());
            kind = k.isEmpty() ? QStringLiteral("video") : k;
        }
        // what it is, also for what plays from a torrent or a link
        const QString media = url.isLocalFile() ? kind : Folders::kindOf(file.suffix());
        // the library knows better titles (tags) than the history
        QString title = h.title;
        QString subtitle;
        double duration = h.duration;
        // the film's (or the series') name and year, to look its pictures up
        MediaItem named;
        const int i = url.isLocalFile() ? byPath.value(QDir::cleanPath(url.toLocalFile()), -1) : -1;
        if (i >= 0) {
            const MediaItem &m = m_items.at(i);
            title = m.title;
            named = m;
            if (m.duration > 0)
                duration = m.duration;
            if (m.kind == 'a')
                subtitle = QStringList{m.artist, m.album}.filter(QRegularExpression(QStringLiteral("."))).join(QStringLiteral(" · "));
            else if (!m.show.isEmpty())
                subtitle = tr("%1 · Season %2, episode %3").arg(m.show).arg(m.season).arg(m.episode);
        } else if (media == u"video" && !file.completeBaseName().isEmpty()) {
            const QString base = file.completeBaseName();
            auto known = read.constFind(base);
            if (known == read.constEnd()) {
                if (read.size() > 2000)
                    read.clear();
                parseVideoName(base, named);
                known = read.insert(base, named);
            }
            named = *known;
            // only its file's name known ("Film.2009.1080p.mp4"): what that says
            if (title.isEmpty() || title == file.fileName() || title == file.completeBaseName())
                title = named.show.isEmpty() ? named.title : named.show + QStringLiteral(" · ") + named.title;
        }
        out.append(QVariantMap{{QStringLiteral("url"), h.url}, {QStringLiteral("title"), title},
                               {QStringLiteral("subtitle"), subtitle},
                               {QStringLiteral("time"), QDateTime::fromMSecsSinceEpoch(h.time)},
                               {QStringLiteral("kind"), kind},
                               {QStringLiteral("media"), media},
                               {QStringLiteral("name"), named.title},
                               {QStringLiteral("year"), named.year},
                               {QStringLiteral("show"), named.show},
                               {QStringLiteral("season"), named.season},
                               {QStringLiteral("episode"), named.episode},
                               {QStringLiteral("duration"), duration},
                               {QStringLiteral("position"), h.position},
                               {QStringLiteral("path"), url.isLocalFile() ? url.toLocalFile() : QString()}});
    }
    return out;
}

void Library::clearHistory()
{
    m_history.clear();
    saveState();
    ++m_historyRevision;
    emit historyChanged();
}

void Library::removeFromHistory(const QString &url)
{
    m_history.erase(std::remove_if(m_history.begin(), m_history.end(), [&url](const HistoryEntry &h) { return h.url == url; }),
                    m_history.end());
    saveState();
    ++m_historyRevision;
    emit historyChanged();
}

// ---- streams ----------------------------------------------------------------

void Library::addStream(const QString &name, const QString &url)
{
    const QString u = url.trimmed();
    if (u.isEmpty())
        return;
    removeStream(u);
    m_streams.prepend(QVariantMap{{QStringLiteral("name"), name.trimmed().isEmpty() ? u : name.trimmed()},
                                  {QStringLiteral("url"), u}});
    saveState();
    emit streamsChanged();
}

void Library::removeStream(const QString &url)
{
    for (int i = int(m_streams.size()) - 1; i >= 0; --i)
        if (m_streams.at(i).toMap().value(QStringLiteral("url")).toString() == url)
            m_streams.removeAt(i);
    saveState();
    emit streamsChanged();
}

// ---- playlists --------------------------------------------------------------

QString Library::playlistDir() const
{
    const QString dir = dataDir() + QStringLiteral("/playlists");
    QDir().mkpath(dir);
    return dir;
}

static QStringList readM3u(const QString &file)
{
    QStringList out;
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return out;
    const QString base = QFileInfo(file).absolutePath();
    while (!f.atEnd()) {
        const QString line = QString::fromUtf8(f.readLine()).trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;
        if (line.contains(QLatin1String("://")))
            out.append(line);
        else
            out.append(QUrl::fromLocalFile(QDir(base).absoluteFilePath(line)).toString());
    }
    return out;
}

// where a list from the web came from ("" none)
static QString sourceOf(const QString &file)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
        return {};
    f.readLine();
    const QString line = QString::fromUtf8(f.readLine()).trimmed();
    return line.startsWith(QLatin1String("#ARIS-SOURCE:")) ? line.mid(13) : QString();
}

// what the links in the playlists are: their lines before them (#EXTINF, as
// any player reads it, and ours: who by, its picture)
void Library::readLinks() const
{
    if (m_linksRead)
        return;
    m_linksRead = true;
    const QFileInfoList files = QDir(playlistDir()).entryInfoList({QStringLiteral("*.m3u8")}, QDir::Files);
    for (const QFileInfo &fi : files) {
        QFile f(fi.absoluteFilePath());
        if (!f.open(QIODevice::ReadOnly | QIODevice::Text))
            continue;
        Link link;
        while (!f.atEnd()) {
            const QString line = QString::fromUtf8(f.readLine()).trimmed();
            if (line.startsWith(QLatin1String("#EXTINF:"))) {
                const qsizetype comma = line.indexOf(QLatin1Char(','));
                link.duration = std::max(0.0, line.mid(8, comma - 8).toDouble());
                link.title = comma > 0 ? line.mid(comma + 1) : QString();
            } else if (line.startsWith(QLatin1String("#ARIS-BY:"))) {
                link.by = line.mid(9);
            } else if (line.startsWith(QLatin1String("#ARIS-ART:"))) {
                link.art = line.mid(10);
            } else if (!line.isEmpty() && !line.startsWith(QLatin1Char('#'))) {
                if (!link.title.isEmpty() && line.contains(QLatin1String("://")))
                    m_links.insert(line, link);
                link = {};
            }
        }
    }
}

void Library::noteLinks(const QVariantList &items)
{
    readLinks();
    for (const QVariant &v : items) {
        const QVariantMap m = v.toMap();
        Link link;
        link.title = m.value(QStringLiteral("title")).toString().simplified();
        link.by = m.value(QStringLiteral("by")).toString().simplified();
        link.art = m.value(QStringLiteral("art")).toString().simplified();
        link.duration = m.value(QStringLiteral("duration")).toDouble();
        if (!link.title.isEmpty())
            m_links.insert(QUrl(m.value(QStringLiteral("url")).toString()).toString(), link);
    }
}

QVariantMap Library::linkInfo(const QString &url) const
{
    readLinks();
    const auto it = m_links.constFind(url);
    if (it == m_links.cend())
        return {};
    return {{QStringLiteral("title"), it->title}, {QStringLiteral("artist"), it->by}, {QStringLiteral("art"), Addons::imageUrl(it->art)}, {QStringLiteral("duration"), it->duration}};
}

QVariantList Library::playlists() const
{
    QVariantList out;
    const QFileInfoList files = QDir(playlistDir()).entryInfoList({QStringLiteral("*.m3u8")}, QDir::Files, QDir::Name | QDir::IgnoreCase);
    for (const QFileInfo &fi : files) {
        const QStringList items = readM3u(fi.absoluteFilePath());
        out.append(QVariantMap{{QStringLiteral("name"), fi.completeBaseName()}, {QStringLiteral("count"), int(items.size())},
                               {QStringLiteral("cover"), items.isEmpty() ? QString() : items.first()},
                               {QStringLiteral("art"), items.isEmpty() ? QString() : linkInfo(items.first()).value(QStringLiteral("art")).toString()},
                               {QStringLiteral("modified"), fi.lastModified()}});
    }
    return out;
}

QVariantMap Library::playlist(const QString &name) const
{
    const QStringList urls = readM3u(playlistDir() + QLatin1Char('/') + name + QStringLiteral(".m3u8"));
    QHash<QString, int> byPath;
    for (int i = 0; i < m_items.size(); ++i)
        byPath.insert(m_items.at(i).path, i);
    QVariantList items;
    double duration = 0;
    for (const QString &u : urls) {
        const QUrl url(u);
        const int i = url.isLocalFile() ? byPath.value(QDir::cleanPath(url.toLocalFile()), -1) : -1;
        QVariantMap m = i >= 0 ? (m_items.at(i).kind == 'a' ? songMap(i) : videoMap(i)) : QVariantMap{
            {QStringLiteral("url"), u},
            {QStringLiteral("title"), url.isLocalFile() ? QFileInfo(url.toLocalFile()).completeBaseName() : u},
            {QStringLiteral("path"), url.isLocalFile() ? url.toLocalFile() : QString()}};
        if (i < 0 && !url.isLocalFile())
            m.insert(linkInfo(u));
        duration += m.value(QStringLiteral("duration")).toDouble();
        items.append(m);
    }
    return {{QStringLiteral("name"), name}, {QStringLiteral("items"), items}, {QStringLiteral("duration"), duration},
            {QStringLiteral("cover"), urls.isEmpty() ? QString() : urls.first()},
            {QStringLiteral("source"), sourceOf(playlistDir() + QLatin1Char('/') + name + QStringLiteral(".m3u8"))}};
}

static QString cleanName(const QString &name)
{
    QString clean = name;
    clean.remove(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|\\x00-\\x1f]")));
    clean = clean.simplified().left(120);
    // (Windows drops a dot at the end: the file would have another name)
    while (clean.endsWith(QLatin1Char('.')) || clean.endsWith(QLatin1Char(' ')))
        clean.chop(1);
    return clean;
}

bool Library::writePlaylist(const QString &clean, const QString &source, const QVariantList &urls)
{
    readLinks();
    QSaveFile f(playlistDir() + QLatin1Char('/') + clean + QStringLiteral(".m3u8"));
    if (!f.open(QIODevice::WriteOnly | QIODevice::Text))
        return false;
    f.write("#EXTM3U\n");
    if (!source.isEmpty())
        f.write("#ARIS-SOURCE:" + source.toUtf8() + '\n');
    for (const QVariant &v : urls) {
        const QUrl url(v.toString());
        const QString line = url.isLocalFile() ? QDir::toNativeSeparators(url.toLocalFile()) : url.toString();
        // (what a link is, for it to be known by its name)
        if (const auto it = m_links.constFind(line); !url.isLocalFile() && it != m_links.cend()) {
            f.write("#EXTINF:" + QByteArray::number(it->duration > 0 ? qRound(it->duration) : -1) + ',' + it->title.toUtf8() + '\n');
            if (!it->by.isEmpty())
                f.write("#ARIS-BY:" + it->by.toUtf8() + '\n');
            if (!it->art.isEmpty())
                f.write("#ARIS-ART:" + it->art.toUtf8() + '\n');
        }
        f.write(line.toUtf8() + '\n');
    }
    const bool ok = f.commit();
    ++m_playlistRevision;
    emit playlistsChanged();
    return ok;
}

bool Library::savePlaylist(const QString &name, const QVariantList &urls)
{
    const QString clean = cleanName(name);
    if (clean.isEmpty())
        return false;
    return writePlaylist(clean, sourceOf(playlistDir() + QLatin1Char('/') + clean + QStringLiteral(".m3u8")), urls);
}

QString Library::importPlaylist(const QString &name, const QString &source, const QVariantList &items)
{
    QString clean = cleanName(name);
    if (clean.isEmpty())
        clean = QStringLiteral("YouTube");
    const QString base = clean;
    for (int n = 2; QFile::exists(playlistDir() + QLatin1Char('/') + clean + QStringLiteral(".m3u8")); ++n)
        clean = QStringLiteral("%1 (%2)").arg(base).arg(n);
    noteLinks(items);
    QVariantList urls;
    for (const QVariant &v : items)
        urls << v.toMap().value(QStringLiteral("url"));
    return writePlaylist(clean, source, urls) ? clean : QString();
}

int Library::refreshPlaylist(const QString &name, const QVariantList &items)
{
    const QString file = playlistDir() + QLatin1Char('/') + name + QStringLiteral(".m3u8");
    const QString source = sourceOf(file);
    if (source.isEmpty() || items.isEmpty())
        return 0;
    const QStringList before = readM3u(file);
    const QSet<QString> had(before.cbegin(), before.cend());
    noteLinks(items);
    QVariantList urls;
    int fresh = 0;
    for (const QVariant &v : items) {
        const QString u = v.toMap().value(QStringLiteral("url")).toString();
        urls << u;
        fresh += had.contains(u) ? 0 : 1;
    }
    // (and nothing is taken away: what was added here, or is gone there, after them)
    QSet<QString> there;
    for (const QVariant &u : std::as_const(urls))
        there.insert(u.toString());
    for (const QString &u : before)
        if (!there.contains(u))
            urls << u;
    writePlaylist(name, source, urls);
    return fresh;
}

void Library::appendToPlaylist(const QString &name, const QVariantList &urls)
{
    QVariantList all;
    for (const QString &u : readM3u(playlistDir() + QLatin1Char('/') + name + QStringLiteral(".m3u8")))
        all.append(u);
    all += urls;
    savePlaylist(name, all);
}

void Library::deletePlaylist(const QString &name)
{
    QFile::remove(playlistDir() + QLatin1Char('/') + name + QStringLiteral(".m3u8"));
    ++m_playlistRevision;
    emit playlistsChanged();
}

QString Library::showNameOf(const QString &path)
{
    MediaItem m;
    parseVideoName(QFileInfo(path).completeBaseName(), m);
    return m.episode > 0 ? m.show : QString();
}
