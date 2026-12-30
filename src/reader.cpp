// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "reader.h"

#include "addons.h"
#include "cbz.h"
#include "http.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLoggingCategory>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>
#include <atomic>
#include <memory>
#include <mutex>

Q_LOGGING_CATEGORY(lcReader, "visiv.reader")

#ifdef Q_OS_WIN
#include <windows.h>
#endif

namespace {

constexpr qint64 kCacheLimit = 800ll * 1024 * 1024;  // the web pages kept a while
constexpr qint64 kPageLimit = 32ll * 1024 * 1024;    // one page
constexpr int kPrefetchAtOnce = 3;
constexpr qint64 kCheckEveryMs = 6ll * 3600 * 1000;

QString appData(const QString &name)
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QLatin1Char('/') + name;
}

QString hashOf(const QString &s)
{
    return QString::fromLatin1(QCryptographicHash::hash(s.toUtf8(), QCryptographicHash::Sha1).toHex().left(20));
}

qint64 now() { return QDateTime::currentMSecsSinceEpoch(); }

// the pictures the provider may show: tokens handed out by the reader
// (nothing else on the disk or the web is reachable through it)
std::mutex g_lock;
QHash<QString, Reader::Source> g_sources;
QHash<QString, QString> g_tokenOf; // a source's identity → its token
quint64 g_serial = 0;

QString identity(const Reader::Source &s)
{
    switch (s.kind) {
    case Reader::Source::Web: return QStringLiteral("w|") + s.url + QLatin1Char('|') + s.headers.join(QLatin1Char('\n'));
    case Reader::Source::File: return QStringLiteral("f|") + s.path;
    case Reader::Source::Zip: return QStringLiteral("z|") + s.path + QLatin1Char('|') + s.entry;
    }
    return {};
}

// a picture's extension from its first bytes
QString extensionOf(const QByteArray &data)
{
    if (data.startsWith("\xFF\xD8"))
        return QStringLiteral("jpg");
    if (data.startsWith("\x89PNG"))
        return QStringLiteral("png");
    if (data.startsWith("GIF8"))
        return QStringLiteral("gif");
    if (data.size() > 12 && data.startsWith("RIFF") && data.mid(8, 4) == "WEBP")
        return QStringLiteral("webp");
    if (data.startsWith("BM"))
        return QStringLiteral("bmp");
    return {};
}

QString baseName(const QString &path)
{
    QFileInfo fi(path);
    return fi.isDir() ? fi.fileName() : fi.completeBaseName();
}

// "Chapter 12", "c012", "Vol. 2" → 12, 12, 2 (the first number), or 0
double numberIn(const QString &name)
{
    static const QRegularExpression n(QStringLiteral("(\\d+(?:[.,]\\d+)?)"));
    const auto m = n.match(name);
    return m.hasMatch() ? m.captured(1).replace(QLatin1Char(','), QLatin1Char('.')).toDouble() : 0;
}

} // namespace

// ---- the works ----------------------------------------------------------------------

Reader::Reader(Addons *addons, QObject *parent)
    : QObject(parent), m_addons(addons)
{
    connect(this, &Reader::shelfChanged, this, [this] { m_shelfKept = false; });
    m_defaults = {
        {QStringLiteral("mode"), QStringLiteral("page")},
        {QStringLiteral("fit"), QStringLiteral("height")},
        {QStringLiteral("ambience"), QStringLiteral("none")},
        {QStringLiteral("level"), 0.8},
        {QStringLiteral("motion"), true},
        {QStringLiteral("room"), QStringLiteral("night")},
        {QStringLiteral("stripWidth"), 0.62},
        {QStringLiteral("autoSpeed"), 8},
    };
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(1500);
    connect(&m_saveTimer, &QTimer::timeout, this, &Reader::save);
    load();

    connect(m_addons, &Addons::pagesReady, this, [this](int request, const QVariantMap &pages, const QString &error) {
        if (!m_addonRequests.contains(request))
            return;
        const int ours = m_addonRequests.take(request);
        // a download's
        for (Job &j : m_jobs) {
            if (j.request != request || j.state != u"loading")
                continue;
            j.request = 0;
            if (!error.isEmpty()) {
                j.state = QStringLiteral("failed");
                j.error = error;
                m_busy = false;
                emit downloadsChanged();
                emit downloadFinished(j.name, error);
                pump();
                return;
            }
            j.pages = pages.value(QStringLiteral("pages")).toList();
            j.total = int(j.pages.size());
            emit downloadsChanged();
            pump();
            return;
        }
        // a chapter opened
        if (!m_opening.contains(ours))
            return;
        m_opening.remove(ours);
        if (!error.isEmpty()) {
            emit opened(ours, {}, error);
            return;
        }
        QStringList sources;
        for (const QVariant &v : pages.value(QStringLiteral("pages")).toList()) {
            const QVariantMap p = v.toMap();
            Source s;
            s.kind = Source::Web;
            s.url = p.value(QStringLiteral("url")).toString();
            s.headers = p.value(QStringLiteral("headers")).toStringList();
            sources << QStringLiteral("image://arispage/") + token(s);
        }
        emit opened(ours, {{QStringLiteral("pages"), sources},
                           {QStringLiteral("layout"), pages.value(QStringLiteral("layout"))},
                           {QStringLiteral("direction"), pages.value(QStringLiteral("direction"))},
                           {QStringLiteral("offline"), false}}, {});
    });
    connect(m_addons, &Addons::metaReady, this, [this](int request, const QVariantMap &meta, const QString &) {
        if (!m_checkRequests.contains(request))
            return;
        m_checkRequests.remove(request);
        if (!meta.isEmpty())
            noteDetails(meta);
        if (--m_checking <= 0) {
            m_checking = 0;
            m_checked = now();
            saveSoon();
        }
    });

    m_updateTimer.setInterval(20 * 60 * 1000);
    connect(&m_updateTimer, &QTimer::timeout, this, [this] {
        if (now() - m_checked > kCheckEveryMs)
            checkUpdates();
    });
    m_updateTimer.start();
    // (a while after starting: the add-ons are read by then)
    QTimer::singleShot(45000, this, [this] {
        if (now() - m_checked > kCheckEveryMs)
            checkUpdates();
    });
    QTimer::singleShot(0, this, &Reader::scan);
    QTimer::singleShot(30000, this, &Reader::prune);
}

Reader::~Reader()
{
    if (m_saveTimer.isActive())
        save();
}

// a picture of this session (a page of the user's own file): its token is
// gone at the next start, so it is never kept
static bool sessionPicture(const QString &url)
{
    return url.startsWith(QLatin1String("image://arispage/"));
}

QString Reader::keyOf(const QString &type, const QString &id, const QString &addonUrl)
{
    return type + QLatin1Char('|') + id + QLatin1Char('|') + addonUrl;
}

void Reader::load()
{
    QFile f(appData(QStringLiteral("reading.json")));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    m_works = o.value(QStringLiteral("works")).toObject();
    // (kept by an earlier version: a session's picture, gone now)
    for (auto it = m_works.begin(); it != m_works.end(); ++it) {
        QJsonObject w = it.value().toObject();
        bool changed = false;
        for (const QString k : {QStringLiteral("poster"), QStringLiteral("background")})
            if (sessionPicture(w.value(k).toString())) {
                w.remove(k);
                changed = true;
            }
        if (changed)
            it.value() = w;
    }
    m_progress = o.value(QStringLiteral("progress")).toObject();
    m_prefs = o.value(QStringLiteral("prefs")).toObject();
    const QVariantMap d = o.value(QStringLiteral("defaults")).toObject().toVariantMap();
    for (auto it = d.cbegin(); it != d.cend(); ++it)
        m_defaults.insert(it.key(), it.value());
    m_updates = o.value(QStringLiteral("updates")).toArray().toVariantList();
    for (const QJsonValue &v : o.value(QStringLiteral("folders")).toArray())
        m_folders << v.toString();
    for (const QJsonValue &v : o.value(QStringLiteral("files")).toArray())
        m_files << v.toString();
    m_downloaded = o.value(QStringLiteral("downloaded")).toObject();
    m_checked = qint64(o.value(QStringLiteral("checked")).toDouble());
}

void Reader::save() const
{
    QSaveFile f(appData(QStringLiteral("reading.json")));
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject{
        {QStringLiteral("works"), m_works},
        {QStringLiteral("progress"), m_progress},
        {QStringLiteral("prefs"), m_prefs},
        {QStringLiteral("defaults"), QJsonObject::fromVariantMap(m_defaults)},
        {QStringLiteral("updates"), QJsonArray::fromVariantList(m_updates)},
        {QStringLiteral("folders"), QJsonArray::fromStringList(m_folders)},
        {QStringLiteral("files"), QJsonArray::fromStringList(m_files)},
        {QStringLiteral("downloaded"), m_downloaded},
        {QStringLiteral("checked"), double(m_checked)},
    }).toJson(QJsonDocument::Compact));
    f.commit();
}

void Reader::saveSoon()
{
    m_shelfKept = false;
    m_saveTimer.start();
}

QVariantMap Reader::work(const QString &key) const
{
    const QJsonObject w = m_works.value(key).toObject();
    if (w.isEmpty()) {
        if (isLocal(key)) {
            const QVariantMap l = localWork(key);
            if (!l.isEmpty())
                return l;
        }
        return {};
    }
    QVariantMap out = w.toVariantMap();
    // (the user's own file: its cover, from the file, this session)
    if (isLocal(key) && out.value(QStringLiteral("poster")).toString().isEmpty())
        out.insert(QStringLiteral("poster"), localWork(key).value(QStringLiteral("poster")));
    return out;
}

bool Reader::kept(const QString &key) const
{
    return m_works.value(key).toObject().value(QStringLiteral("kept")).toBool();
}

// a work met (opened, read, kept): its record made or brought up to date
void Reader::touch(const QString &key, const QVariantMap &meta)
{
    QJsonObject w = m_works.value(key).toObject();
    const bool local = isLocal(key);
    const QStringList parts = key.split(QLatin1Char('|'));
    w.insert(QStringLiteral("key"), key);
    w.insert(QStringLiteral("type"), local ? QStringLiteral("local") : parts.value(0));
    w.insert(QStringLiteral("id"), parts.value(1));
    w.insert(QStringLiteral("addonUrl"), local ? QString() : parts.mid(2).join(QLatin1Char('|')));
    w.insert(QStringLiteral("local"), local);
    for (const char *name : {"name", "poster", "author", "background", "description", "readingDirection"}) {
        const QString k = QString::fromLatin1(name);
        const QString v = meta.value(k).toString();
        if (!v.isEmpty() && !sessionPicture(v))
            w.insert(k, v.left(k == u"description" ? 2000 : 500));
    }
    if (!w.contains(QStringLiteral("addedAt")))
        w.insert(QStringLiteral("addedAt"), double(now()));
    m_works.insert(key, w);
}

void Reader::keep(const QVariantMap &meta, bool on)
{
    QString key = meta.value(QStringLiteral("key")).toString();
    if (key.isEmpty())
        key = keyOf(meta.value(QStringLiteral("type")).toString(), meta.value(QStringLiteral("id")).toString(),
                    meta.value(QStringLiteral("addonUrl")).toString());
    touch(key, meta);
    QJsonObject w = m_works.value(key).toObject();
    w.insert(QStringLiteral("kept"), on);
    m_works.insert(key, w);
    if (meta.contains(QStringLiteral("chapters")))
        noteDetails(meta);
    saveSoon();
    emit shelfChanged();
}

bool Reader::onShelf(const QString &key) const
{
    return kept(key) || !m_progress.value(key).toObject().isEmpty();
}

void Reader::setNsfw(const QVariantMap &meta, bool on)
{
    QString key = meta.value(QStringLiteral("key")).toString();
    if (key.isEmpty())
        key = keyOf(meta.value(QStringLiteral("type")).toString(), meta.value(QStringLiteral("id")).toString(),
                    meta.value(QStringLiteral("addonUrl")).toString());
    if (key.isEmpty())
        return;
    touch(key, meta);
    QJsonObject w = m_works.value(key).toObject();
    if (on)
        w.insert(QStringLiteral("nsfw"), true);
    else
        w.remove(QStringLiteral("nsfw"));
    m_works.insert(key, w);
    saveSoon();
    emit shelfChanged();
}

QStringList Reader::nsfwKeys() const
{
    QStringList out;
    for (auto it = m_works.constBegin(); it != m_works.constEnd(); ++it)
        if (it.value().toObject().value(QStringLiteral("nsfw")).toBool())
            out << it.key();
    return out;
}

void Reader::removeFromShelf(const QString &key)
{
    // (one marked NSFW keeps its mark: met again, it is still blurred)
    QJsonObject w = m_works.value(key).toObject();
    if (w.value(QStringLiteral("nsfw")).toBool()) {
        w.insert(QStringLiteral("kept"), false);
        w.remove(QStringLiteral("lastAt"));
        w.remove(QStringLiteral("last"));
        m_works.insert(key, w);
    } else {
        m_works.remove(key);
    }
    m_progress.remove(key);
    const int before = int(m_updates.size());
    m_updates.erase(std::remove_if(m_updates.begin(), m_updates.end(),
                                   [&](const QVariant &u) { return u.toMap().value(QStringLiteral("key")).toString() == key; }),
                    m_updates.end());
    saveSoon();
    emit shelfChanged();
    if (int(m_updates.size()) != before)
        emit updatesChanged();
}

void Reader::noteDetails(const QVariantMap &meta)
{
    const QString key = keyOf(meta.value(QStringLiteral("type")).toString(), meta.value(QStringLiteral("id")).toString(),
                              meta.value(QStringLiteral("addonUrl")).toString());
    // (only the works met keep their chapters: the others are asked again)
    if (!m_works.contains(key))
        return;
    touch(key, meta);
    QJsonObject w = m_works.value(key).toObject();
    const QVariantList chapters = meta.value(QStringLiteral("chapters")).toList();
    QSet<QString> known;
    for (const QJsonValue &c : w.value(QStringLiteral("chapters")).toArray())
        known.insert(c.toObject().value(QStringLiteral("id")).toString());
    QJsonArray kept;
    bool changed = false;
    for (const QVariant &v : chapters) {
        const QVariantMap c = v.toMap();
        kept.append(QJsonObject{{QStringLiteral("id"), c.value(QStringLiteral("id")).toString()},
                                {QStringLiteral("title"), c.value(QStringLiteral("title")).toString()},
                                {QStringLiteral("number"), c.value(QStringLiteral("number")).toDouble()},
                                {QStringLiteral("volume"), c.value(QStringLiteral("volume")).toString()},
                                {QStringLiteral("released"), c.value(QStringLiteral("released")).toString()}});
        // new since it was last asked (not the first time: then all are)
        if (!known.isEmpty() && !known.contains(c.value(QStringLiteral("id")).toString()) && w.value(QStringLiteral("kept")).toBool()) {
            m_updates.prepend(QVariantMap{
                {QStringLiteral("key"), key},
                {QStringLiteral("name"), w.value(QStringLiteral("name")).toString()},
                {QStringLiteral("poster"), w.value(QStringLiteral("poster")).toString()},
                {QStringLiteral("type"), w.value(QStringLiteral("type")).toString()},
                {QStringLiteral("id"), w.value(QStringLiteral("id")).toString()},
                {QStringLiteral("addonUrl"), w.value(QStringLiteral("addonUrl")).toString()},
                {QStringLiteral("chapter"), c},
                {QStringLiteral("at"), double(now())},
            });
            changed = true;
        }
    }
    if (!chapters.isEmpty())
        w.insert(QStringLiteral("chapters"), kept);
    m_works.insert(key, w);
    while (m_updates.size() > 60)
        m_updates.removeLast();
    saveSoon();
    emit shelfChanged();
    if (changed)
        emit updatesChanged();
}

QVariantList Reader::chaptersOf(const QString &key) const
{
    if (isLocal(key))
        return localWork(key).value(QStringLiteral("chapters")).toList();
    return m_works.value(key).toObject().value(QStringLiteral("chapters")).toArray().toVariantList();
}

// (asked for by many things at once: made again only when it changed)
QVariantList Reader::shelf() const
{
    if (m_shelfKept)
        return m_shelf;
    QVariantList out;
    for (auto it = m_works.constBegin(); it != m_works.constEnd(); ++it) {
        const QJsonObject w = it.value().toObject();
        const QString key = it.key();
        const QJsonObject progress = m_progress.value(key).toObject();
        // on the shelf: kept, or begun
        if (!w.value(QStringLiteral("kept")).toBool() && progress.isEmpty())
            continue;
        QVariantMap e = w.toVariantMap();
        e.remove(QStringLiteral("chapters"));
        const QVariantList chapters = chaptersOf(key);
        int read = 0;
        for (const QVariant &c : chapters)
            read += progress.value(c.toMap().value(QStringLiteral("id")).toString()).toObject().value(QStringLiteral("read")).toBool() ? 1 : 0;
        e.insert(QStringLiteral("chapterCount"), chapters.size());
        e.insert(QStringLiteral("readCount"), read);
        int fresh = 0;
        for (const QVariant &u : m_updates)
            fresh += u.toMap().value(QStringLiteral("key")).toString() == key ? 1 : 0;
        e.insert(QStringLiteral("newCount"), fresh);
        if (isLocal(key) && (e.value(QStringLiteral("name")).toString().isEmpty()
                             || e.value(QStringLiteral("poster")).toString().isEmpty())) {
            const QVariantMap l = localWork(key);
            if (e.value(QStringLiteral("name")).toString().isEmpty())
                e.insert(QStringLiteral("name"), l.value(QStringLiteral("name")));
            if (e.value(QStringLiteral("poster")).toString().isEmpty())
                e.insert(QStringLiteral("poster"), l.value(QStringLiteral("poster")));
        }
        out.append(e);
    }
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const double tx = qMax(x.value(QStringLiteral("lastAt")).toDouble(), x.value(QStringLiteral("addedAt")).toDouble());
        const double ty = qMax(y.value(QStringLiteral("lastAt")).toDouble(), y.value(QStringLiteral("addedAt")).toDouble());
        return tx > ty;
    });
    m_shelf = out;
    m_shelfKept = true;
    return out;
}

QVariantMap Reader::current() const
{
    const QVariantList s = shelf();
    for (const QVariant &v : s) {
        const QVariantMap w = v.toMap();
        const QVariantMap last = w.value(QStringLiteral("last")).toMap();
        if (!last.isEmpty() && w.value(QStringLiteral("lastAt")).toDouble() > 0)
            return w;
    }
    return {};
}

// ---- reading -------------------------------------------------------------------------

QString Reader::token(const Source &s)
{
    std::lock_guard<std::mutex> g(g_lock);
    const QString id = identity(s);
    const auto it = g_tokenOf.constFind(id);
    if (it != g_tokenOf.constEnd())
        return it.value();
    const QString t = QStringLiteral("p") + QString::number(++g_serial);
    g_sources.insert(t, s);
    g_tokenOf.insert(id, t);
    return t;
}

bool Reader::source(const QString &token, Source *out)
{
    std::lock_guard<std::mutex> g(g_lock);
    const auto it = g_sources.constFind(token);
    if (it == g_sources.constEnd())
        return false;
    *out = it.value();
    return true;
}

QString Reader::pageCacheFile(const QString &url)
{
    static const QString dir = [] {
        const QString d = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/reading-pages");
        QDir().mkpath(d);
        return d;
    }();
    return dir + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha1).toHex());
}

QString Reader::chapterDir(const QString &key, const QString &chapterId) const
{
    return appData(QStringLiteral("reading/") + hashOf(key) + QLatin1Char('/') + hashOf(chapterId));
}

void Reader::read(const QVariantMap &workIn, const QVariantMap &chapter, const QVariantList &chapters)
{
    // the work met: on the shelf from now on, its chapters known (for the
    // counts, and for the new ones later)
    QString key = workIn.value(QStringLiteral("key")).toString();
    if (key.isEmpty())
        key = keyOf(workIn.value(QStringLiteral("type")).toString(), workIn.value(QStringLiteral("id")).toString(),
                    workIn.value(QStringLiteral("addonUrl")).toString());
    QVariantMap work = workIn;
    work.insert(QStringLiteral("key"), key);
    if (!key.isEmpty()) {
        touch(key, work);
        if (!isLocal(key) && !chapters.isEmpty() && m_works.value(key).toObject().value(QStringLiteral("chapters")).toArray().isEmpty()) {
            QVariantMap meta = work;
            meta.insert(QStringLiteral("chapters"), chapters);
            noteDetails(meta);
        }
        saveSoon();
    }
    emit readRequested(work, chapter, chapters);
}

int Reader::open(const QVariantMap &workIn, const QVariantMap &chapter)
{
    const int request = m_next++;
    QString key = workIn.value(QStringLiteral("key")).toString();
    if (key.isEmpty())
        key = keyOf(workIn.value(QStringLiteral("type")).toString(), workIn.value(QStringLiteral("id")).toString(),
                    workIn.value(QStringLiteral("addonUrl")).toString());
    const QString chapterId = chapter.value(QStringLiteral("id")).toString();
    const auto answer = [this, request](const QStringList &sources, const QString &error, bool offline) {
        QMetaObject::invokeMethod(this, [this, request, sources, error, offline] {
            if (!error.isEmpty())
                emit opened(request, {}, error);
            else
                emit opened(request, {{QStringLiteral("pages"), sources}, {QStringLiteral("offline"), offline},
                                      {QStringLiteral("layout"), QString()}, {QStringLiteral("direction"), QString()}}, {});
        }, Qt::QueuedConnection);
    };
    // the user's own file or folder
    if (isLocal(key)) {
        QString error;
        const QStringList pages = localPages(chapterId, &error);
        answer(pages, pages.isEmpty() ? (error.isEmpty() ? tr("There are no pictures in it.") : error) : QString(), true);
        return request;
    }
    // downloaded: from the disk, the add-on not asked
    const QJsonObject d = m_downloaded.value(key).toObject().value(chapterId).toObject();
    if (!d.isEmpty()) {
        const QString dir = chapterDir(key, chapterId);
        QStringList sources;
        for (const QJsonValue &v : d.value(QStringLiteral("files")).toArray()) {
            Source s;
            s.kind = Source::File;
            s.path = dir + QLatin1Char('/') + v.toString();
            if (QFileInfo::exists(s.path))
                sources << QStringLiteral("image://arispage/") + token(s);
        }
        if (!sources.isEmpty()) {
            answer(sources, {}, true);
            return request;
        }
    }
    m_opening.insert(request, {workIn, chapter});
    const int asked = m_addons->pages(workIn.value(QStringLiteral("type")).toString(), chapterId,
                                      workIn.value(QStringLiteral("addonUrl")).toString());
    m_addonRequests.insert(asked, request);
    return request;
}

void Reader::prefetch(const QStringList &sources)
{
    for (const QString &s : sources) {
        const QString t = s.section(QLatin1Char('/'), -1);
        Source src;
        if (!source(t, &src) || src.kind != Source::Web || m_prefetching.contains(t) || m_prefetchQueue.contains(t))
            continue;
        if (QFileInfo::exists(pageCacheFile(src.url)))
            continue;
        m_prefetchQueue << t;
    }
    // (the nearest first, a few at once)
    while (m_prefetchQueue.size() > 12)
        m_prefetchQueue.removeLast();
    pumpPrefetch();
}

bool Reader::storePage(const QString &url, const QByteArray &body)
{
    if (extensionOf(body).isEmpty())
        return false;
    QSaveFile out(pageCacheFile(url));
    return out.open(QIODevice::WriteOnly) && out.write(body) == body.size() && out.commit();
}

void Reader::pumpPrefetch()
{
    while (m_prefetching.size() < kPrefetchAtOnce && !m_prefetchQueue.isEmpty()) {
        const QString t = m_prefetchQueue.takeFirst();
        Source src;
        if (!source(t, &src))
            continue;
        m_prefetching.insert(t);
        Http::get(src.url, src.headers, this, [this, t, url = src.url](int status, const QByteArray &body, const QString &) {
            m_prefetching.remove(t);
            if (status == 200)
                storePage(url, body);
            pumpPrefetch();
        }, kPageLimit, 30000, Http::Lane::Pictures);
    }
}

void Reader::setProgress(const QVariantMap &workIn, const QVariantMap &chapter, int page, int pages, const QStringList &pictures)
{
    QString key = workIn.value(QStringLiteral("key")).toString();
    if (key.isEmpty())
        key = keyOf(workIn.value(QStringLiteral("type")).toString(), workIn.value(QStringLiteral("id")).toString(),
                    workIn.value(QStringLiteral("addonUrl")).toString());
    const QString chapterId = chapter.value(QStringLiteral("id")).toString();
    if (key.isEmpty() || chapterId.isEmpty() || pages <= 0)
        return;
    const bool wasOnShelf = m_works.contains(key);
    touch(key, workIn);
    QJsonObject all = m_progress.value(key).toObject();
    QJsonObject p = all.value(chapterId).toObject();
    const bool wasRead = p.value(QStringLiteral("read")).toBool();
    page = qBound(0, page, pages - 1);
    p.insert(QStringLiteral("page"), page);
    p.insert(QStringLiteral("pages"), pages);
    p.insert(QStringLiteral("at"), double(now()));
    if (page >= pages - 1)
        p.insert(QStringLiteral("read"), true);
    all.insert(chapterId, p);
    m_progress.insert(key, all);
    QJsonObject w = m_works.value(key).toObject();
    w.insert(QStringLiteral("lastAt"), double(now()));
    w.insert(QStringLiteral("last"), QJsonObject{
        {QStringLiteral("chapterId"), chapterId},
        {QStringLiteral("title"), chapter.value(QStringLiteral("title")).toString()},
        {QStringLiteral("number"), chapter.value(QStringLiteral("number")).toDouble()},
        {QStringLiteral("page"), page},
        {QStringLiteral("pages"), pages},
        {QStringLiteral("pictures"), [&pictures] {
             // (what each picture is, not its token: those end with the session)
             QJsonArray out;
             for (const QString &p : pictures) {
                 Source s;
                 if (!p.startsWith(QLatin1String("image://arispage/")) || !source(p.mid(17).section(QLatin1Char('?'), 0, 0), &s))
                     continue;
                 out.append(QJsonObject{{QStringLiteral("kind"), int(s.kind)}, {QStringLiteral("url"), s.url},
                                        {QStringLiteral("headers"), QJsonArray::fromStringList(s.headers)},
                                        {QStringLiteral("path"), s.path}, {QStringLiteral("entry"), s.entry},
                                        {QStringLiteral("method"), double(s.method)}, {QStringLiteral("compressed"), double(s.compressed)},
                                        {QStringLiteral("size"), double(s.size)}, {QStringLiteral("offset"), double(s.offset)}});
             }
             return out;
         }()},
    });
    // (a local work: its chapters noted, for the shelf's counts)
    m_works.insert(key, w);
    // read now: its note of a new chapter goes
    if (p.value(QStringLiteral("read")).toBool() && !wasRead)
        dismissUpdate(key, chapterId);
    saveSoon();
    // (the shelf is said again at the chapter's ends, not at every page)
    if (!wasOnShelf || page == 0 || page >= pages - 1 || (p.value(QStringLiteral("read")).toBool() && !wasRead))
        emit shelfChanged();
}

QStringList Reader::deskPictures(const QString &key) const
{
    QStringList out;
    const QJsonArray list = m_works.value(key).toObject().value(QStringLiteral("last")).toObject().value(QStringLiteral("pictures")).toArray();
    for (const QJsonValue &v : list) {
        const QJsonObject o = v.toObject();
        if (o.isEmpty())
            continue;
        Source s;
        s.kind = Source::Kind(o.value(QStringLiteral("kind")).toInt());
        s.url = o.value(QStringLiteral("url")).toString();
        for (const QJsonValue &h : o.value(QStringLiteral("headers")).toArray())
            s.headers << h.toString();
        s.path = o.value(QStringLiteral("path")).toString();
        s.entry = o.value(QStringLiteral("entry")).toString();
        s.method = quint32(o.value(QStringLiteral("method")).toDouble());
        s.compressed = quint32(o.value(QStringLiteral("compressed")).toDouble());
        s.size = quint32(o.value(QStringLiteral("size")).toDouble());
        s.offset = quint32(o.value(QStringLiteral("offset")).toDouble());
        if (s.kind == Source::Web ? s.url.isEmpty() : s.path.isEmpty())
            continue;
        out << QStringLiteral("image://arispage/") + token(s);
    }
    return out;
}

QVariantMap Reader::progressOf(const QString &key, const QString &chapterId) const
{
    return m_progress.value(key).toObject().value(chapterId).toObject().toVariantMap();
}

QVariantMap Reader::readMap(const QString &key) const
{
    QVariantMap out;
    const QJsonObject all = m_progress.value(key).toObject();
    for (auto it = all.constBegin(); it != all.constEnd(); ++it)
        if (it.value().toObject().value(QStringLiteral("read")).toBool())
            out.insert(it.key(), true);
    return out;
}

void Reader::setRead(const QString &key, const QStringList &chapterIds, bool read)
{
    QJsonObject all = m_progress.value(key).toObject();
    for (const QString &id : chapterIds) {
        QJsonObject p = all.value(id).toObject();
        if (read) {
            p.insert(QStringLiteral("read"), true);
            p.insert(QStringLiteral("at"), double(now()));
            all.insert(id, p);
            dismissUpdate(key, id);
        } else {
            all.remove(id);
        }
    }
    m_progress.insert(key, all);
    saveSoon();
    emit shelfChanged();
}

void Reader::dismissUpdate(const QString &key, const QString &chapterId)
{
    const int before = int(m_updates.size());
    m_updates.erase(std::remove_if(m_updates.begin(), m_updates.end(), [&](const QVariant &u) {
        const QVariantMap m = u.toMap();
        return m.value(QStringLiteral("key")).toString() == key
               && m.value(QStringLiteral("chapter")).toMap().value(QStringLiteral("id")).toString() == chapterId;
    }), m_updates.end());
    if (int(m_updates.size()) != before) {
        saveSoon();
        emit updatesChanged();
        emit shelfChanged();
    }
}

void Reader::checkUpdates()
{
    if (m_checking > 0)
        return;
    for (auto it = m_works.constBegin(); it != m_works.constEnd(); ++it) {
        const QJsonObject w = it.value().toObject();
        if (!w.value(QStringLiteral("kept")).toBool() || w.value(QStringLiteral("local")).toBool())
            continue;
        const int r = m_addons->meta(w.value(QStringLiteral("type")).toString(), w.value(QStringLiteral("id")).toString(),
                                     w.value(QStringLiteral("addonUrl")).toString());
        m_checkRequests.insert(r, it.key());
        ++m_checking;
    }
    if (m_checking == 0) {
        m_checked = now();
        saveSoon();
    }
}

QVariantMap Reader::prefs(const QString &key, const QString &suggestedLayout, const QString &suggestedDirection) const
{
    QVariantMap out = m_defaults;
    // what the add-on (or the work) proposes, before what the user chose
    const QString workDirection = m_works.value(key).toObject().value(QStringLiteral("readingDirection")).toString();
    const QString type = key.section(QLatin1Char('|'), 0, 0);
    out.insert(QStringLiteral("direction"), !suggestedDirection.isEmpty() ? suggestedDirection
                                            : !workDirection.isEmpty()    ? workDirection
                                            : type == u"manga"            ? QStringLiteral("rtl")
                                                                          : QStringLiteral("ltr"));
    if (suggestedLayout == u"strip")
        out.insert(QStringLiteral("mode"), QStringLiteral("strip"));
    const QVariantMap own = m_prefs.value(key).toObject().toVariantMap();
    for (auto it = own.cbegin(); it != own.cend(); ++it)
        out.insert(it.key(), it.value());
    // (the room picked for it, or everyone's: there is one of its own)
    out.insert(QStringLiteral("roomChosen"), own.contains(QStringLiteral("room"))
                                                 || m_defaults.value(QStringLiteral("room")).toString() != u"night");
    return out;
}

void Reader::setPref(const QString &key, const QString &name, const QVariant &value)
{
    static const QStringList known{QStringLiteral("mode"), QStringLiteral("direction"), QStringLiteral("fit"),
                                   QStringLiteral("ambience"), QStringLiteral("level"), QStringLiteral("motion"),
                                   QStringLiteral("room"), QStringLiteral("stripWidth"), QStringLiteral("autoSpeed"),
                                   // (translated on this computer: lens.h)
                                   QStringLiteral("translate"), QStringLiteral("tFrom"), QStringLiteral("tTo"),
                                   QStringLiteral("tEngine"), QStringLiteral("tNames")};
    if (!known.contains(name))
        return;
    QJsonObject p = m_prefs.value(key).toObject();
    p.insert(name, QJsonValue::fromVariant(value));
    m_prefs.insert(key, p);
    saveSoon();
    emit prefsChanged();
}

void Reader::keepAwake(bool on)
{
#ifdef Q_OS_WIN
    SetThreadExecutionState(on ? ES_CONTINUOUS | ES_DISPLAY_REQUIRED | ES_SYSTEM_REQUIRED : ES_CONTINUOUS);
#else
    Q_UNUSED(on)
#endif
}

void Reader::setDefault(const QString &name, const QVariant &value)
{
    m_defaults.insert(name, value);
    saveSoon();
    emit prefsChanged();
}

// ---- the user's files ------------------------------------------------------------------

bool Reader::isComicFile(const QString &path)
{
    const QString s = QFileInfo(path).suffix().toLower();
    return s == u"cbz" || s == u"zip";
}

void Reader::addFolder(const QString &pathIn)
{
    const QString path = QDir::cleanPath(QDir::fromNativeSeparators(pathIn));
    if (path.isEmpty() || m_folders.contains(path) || !QFileInfo(path).isDir())
        return;
    m_folders << path;
    saveSoon();
    scan();
}

void Reader::removeFolder(const QString &path)
{
    if (m_folders.removeAll(path) == 0)
        return;
    saveSoon();
    scan();
}

QString Reader::chooseFolder()
{
    const QString dir = QFileDialog::getExistingDirectory(nullptr, tr("Add a Folder to Read From"));
    if (dir.isEmpty())
        return {};
    addFolder(dir);
    return dir;
}

QString Reader::chooseFile()
{
    const QString file = QFileDialog::getOpenFileName(nullptr, tr("Open a Comic"), QString(),
                                                      tr("Comic archives (*.cbz *.zip)"));
    return file.isEmpty() ? QString() : openPath(file);
}

QString Reader::openPath(const QString &pathIn)
{
    const QString path = QDir::cleanPath(QDir::fromNativeSeparators(pathIn));
    const QFileInfo fi(path);
    if (!fi.exists() || (!fi.isDir() && !isComicFile(path)))
        return {};
    if (!m_files.contains(path)) {
        m_files.prepend(path);
        while (m_files.size() > 200)
            m_files.removeLast();
        saveSoon();
    }
    scan();
    return QStringLiteral("local|") + path + QLatin1Char('|');
}

bool Reader::openComic(const QString &path)
{
    const QString file = QDir::cleanPath(QDir::fromNativeSeparators(path));
    // (a .zip can hold anything: only one of pictures)
    if (!QFileInfo(file).isFile() || !isComicFile(file) || Cbz::pictures(file).isEmpty())
        return false;
    const QString key = openPath(file);
    const QVariantMap work = localDetails(key);
    const QVariantList chapters = work.value(QStringLiteral("chapters")).toList();
    if (chapters.isEmpty())
        return false;
    read(work, chapters.first().toMap(), chapters);
    return true;
}

void Reader::rescan()
{
    scan();
}

namespace {

// the chapters of a folder: its archives, else its folders of pictures, else
// itself (when it holds pictures)
QVariantList chaptersIn(const QString &dir)
{
    QVariantList out;
    const QFileInfoList entries = QDir(dir).entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::Readable);
    QStringList archives, folders;
    bool pictures = false;
    for (const QFileInfo &e : entries) {
        if (e.isDir()) {
            // (a folder with pictures in it)
            const QStringList inside = QDir(e.absoluteFilePath()).entryList(QDir::Files);
            if (std::any_of(inside.cbegin(), inside.cend(), [](const QString &f) { return Cbz::isPicture(f); }))
                folders << e.absoluteFilePath();
        } else if (Reader::isComicFile(e.fileName())) {
            archives << e.absoluteFilePath();
        } else if (Cbz::isPicture(e.fileName())) {
            pictures = true;
        }
    }
    QStringList chosen = !archives.isEmpty() ? archives : folders;
    std::sort(chosen.begin(), chosen.end(), Cbz::naturalLess);
    for (const QString &c : chosen)
        out.append(QVariantMap{{QStringLiteral("id"), c}, {QStringLiteral("title"), baseName(c)},
                               {QStringLiteral("number"), numberIn(baseName(c))}});
    if (out.isEmpty() && pictures)
        out.append(QVariantMap{{QStringLiteral("id"), dir}, {QStringLiteral("title"), baseName(dir)}, {QStringLiteral("number"), 0}});
    return out;
}

// the first page of a chapter (a folder of pictures or an archive): its cover
QString firstPicture(const QString &chapterPath)
{
    if (QFileInfo(chapterPath).isDir()) {
        QStringList files = QDir(chapterPath).entryList(QDir::Files | QDir::Readable);
        files.erase(std::remove_if(files.begin(), files.end(), [](const QString &f) { return !Cbz::isPicture(f) || f.startsWith(QLatin1Char('.')); }),
                    files.end());
        if (files.isEmpty())
            return {};
        std::sort(files.begin(), files.end(), Cbz::naturalLess);
        Reader::Source s;
        s.kind = Reader::Source::File;
        s.path = chapterPath + QLatin1Char('/') + files.first();
        return QStringLiteral("image://arispage/") + Reader::tokenFor(s);
    }
    const QList<Cbz::Entry> pictures = Cbz::pictures(chapterPath);
    if (pictures.isEmpty())
        return {};
    const Cbz::Entry &e = pictures.first();
    Reader::Source s;
    s.kind = Reader::Source::Zip;
    s.path = chapterPath;
    s.entry = e.name;
    s.method = e.method;
    s.compressed = e.compressed;
    s.size = e.size;
    s.offset = e.offset;
    return QStringLiteral("image://arispage/") + Reader::tokenFor(s);
}

QVariantMap localWorkAt(const QString &path, const QString &kind)
{
    const QFileInfo fi(path);
    QVariantList chapters;
    if (fi.isDir())
        chapters = chaptersIn(path);
    else if (Reader::isComicFile(path))
        chapters.append(QVariantMap{{QStringLiteral("id"), path}, {QStringLiteral("title"), baseName(path)}, {QStringLiteral("number"), 0}});
    if (chapters.isEmpty())
        return {};
    return {{QStringLiteral("key"), QStringLiteral("local|") + path + QLatin1Char('|')},
            {QStringLiteral("type"), QStringLiteral("local")},
            {QStringLiteral("id"), path},
            {QStringLiteral("name"), baseName(path)},
            {QStringLiteral("path"), path},
            {QStringLiteral("local"), true},
            {QStringLiteral("kind"), kind},
            {QStringLiteral("folder"), fi.isDir() ? fi.absolutePath() : fi.absolutePath()},
            {QStringLiteral("chapters"), chapters},
            {QStringLiteral("poster"), firstPicture(chapters.first().toMap().value(QStringLiteral("id")).toString())}};
}

} // namespace

void Reader::scan()
{
    if (m_scanning)
        return;
    m_scanning = true;
    emit localChanged();
    const QStringList folders = m_folders, files = m_files;
    QPointer<Reader> self(this);
    QThreadPool::globalInstance()->start([self, folders, files] {
        QVariantList works;
        QSet<QString> seen;
        for (const QString &root : folders) {
            // the folder itself, when it is one work (pictures or chapters in it)…
            const QFileInfoList entries = QDir(root).entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot | QDir::Readable,
                                                                   QDir::Name);
            bool any = false;
            for (const QFileInfo &e : entries) {
                // …else each archive and each folder in it, one work each
                if (!e.isDir() && !Reader::isComicFile(e.fileName()))
                    continue;
                const QVariantMap w = localWorkAt(e.absoluteFilePath(), QStringLiteral("folder"));
                if (!w.isEmpty() && !seen.contains(w.value(QStringLiteral("key")).toString())) {
                    seen.insert(w.value(QStringLiteral("key")).toString());
                    QVariantMap x = w;
                    x.insert(QStringLiteral("root"), root);
                    works.append(x);
                    any = true;
                }
                if (works.size() > 2000)
                    break;
            }
            if (!any) {
                QVariantMap w = localWorkAt(root, QStringLiteral("folder"));
                if (!w.isEmpty()) {
                    w.insert(QStringLiteral("root"), root);
                    works.append(w);
                    seen.insert(w.value(QStringLiteral("key")).toString());
                }
            }
        }
        for (const QString &f : files) {
            const QVariantMap w = localWorkAt(f, QStringLiteral("file"));
            if (!w.isEmpty() && !seen.contains(w.value(QStringLiteral("key")).toString())) {
                seen.insert(w.value(QStringLiteral("key")).toString());
                works.append(w);
            }
        }
        std::sort(works.begin(), works.end(), [](const QVariant &a, const QVariant &b) {
            return Cbz::naturalLess(a.toMap().value(QStringLiteral("name")).toString(), b.toMap().value(QStringLiteral("name")).toString());
        });
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, works] {
            if (!self)
                return;
            self->m_localWorks = works;
            self->m_scanning = false;
            emit self->localChanged();
            emit self->shelfChanged(); // (local works' counts)
        }, Qt::QueuedConnection);
    });
}

QVariantMap Reader::localWork(const QString &key) const
{
    for (const QVariant &v : m_localWorks)
        if (v.toMap().value(QStringLiteral("key")).toString() == key)
            return v.toMap();
    // (not scanned yet, or not in a folder: read now)
    const QString path = key.mid(6, key.size() - 7);
    return localWorkAt(path, QStringLiteral("file"));
}

QVariantMap Reader::localDetails(const QString &key) const
{
    QVariantMap w = localWork(key);
    if (w.isEmpty())
        return {};
    const QJsonObject rec = m_works.value(key).toObject();
    if (rec.contains(QStringLiteral("name")) && !rec.value(QStringLiteral("name")).toString().isEmpty())
        w.insert(QStringLiteral("name"), rec.value(QStringLiteral("name")).toString());
    // (its first page: its cover)
    const QVariantList chapters = w.value(QStringLiteral("chapters")).toList();
    if (!chapters.isEmpty()) {
        QString error;
        const QStringList first = localPages(chapters.first().toMap().value(QStringLiteral("id")).toString(), &error);
        if (!first.isEmpty())
            w.insert(QStringLiteral("poster"), first.first());
    }
    return w;
}

QStringList Reader::localPages(const QString &chapterPath, QString *error) const
{
    QStringList out;
    const QFileInfo fi(chapterPath);
    if (fi.isDir()) {
        QStringList files = QDir(chapterPath).entryList(QDir::Files | QDir::Readable);
        files.erase(std::remove_if(files.begin(), files.end(), [](const QString &f) { return !Cbz::isPicture(f) || f.startsWith(QLatin1Char('.')); }),
                    files.end());
        std::sort(files.begin(), files.end(), Cbz::naturalLess);
        for (const QString &f : files) {
            Source s;
            s.kind = Source::File;
            s.path = chapterPath + QLatin1Char('/') + f;
            out << QStringLiteral("image://arispage/") + token(s);
        }
        return out;
    }
    if (isComicFile(chapterPath)) {
        for (const Cbz::Entry &e : Cbz::pictures(chapterPath, error)) {
            Source s;
            s.kind = Source::Zip;
            s.path = chapterPath;
            s.entry = e.name;
            s.method = e.method;
            s.compressed = e.compressed;
            s.size = e.size;
            s.offset = e.offset;
            out << QStringLiteral("image://arispage/") + token(s);
        }
        return out;
    }
    if (error)
        *error = tr("This file is not a comic Aris can read.");
    return out;
}

// ---- offline -------------------------------------------------------------------------------

void Reader::download(const QVariantMap &workIn, const QVariantList &chapters)
{
    QString key = workIn.value(QStringLiteral("key")).toString();
    if (key.isEmpty())
        key = keyOf(workIn.value(QStringLiteral("type")).toString(), workIn.value(QStringLiteral("id")).toString(),
                    workIn.value(QStringLiteral("addonUrl")).toString());
    if (isLocal(key))
        return;
    touch(key, workIn);
    for (const QVariant &v : chapters) {
        const QVariantMap c = v.toMap();
        const QString id = c.value(QStringLiteral("id")).toString();
        if (id.isEmpty() || downloaded(key, id)
            || std::any_of(m_jobs.cbegin(), m_jobs.cend(), [&](const Job &j) { return j.key == key && j.chapterId == id && j.state != u"failed"; }))
            continue;
        m_jobs.erase(std::remove_if(m_jobs.begin(), m_jobs.end(), [&](const Job &j) { return j.key == key && j.chapterId == id; }),
                     m_jobs.end());
        Job j;
        j.key = key;
        j.chapterId = id;
        j.name = workIn.value(QStringLiteral("name")).toString();
        const double n = c.value(QStringLiteral("number")).toDouble();
        j.title = c.value(QStringLiteral("title")).toString();
        if (j.title.isEmpty())
            j.title = n > 0 ? tr("Chapter %1").arg(n) : tr("Chapter");
        j.type = workIn.value(QStringLiteral("type")).toString();
        j.id = workIn.value(QStringLiteral("id")).toString();
        j.addonUrl = workIn.value(QStringLiteral("addonUrl")).toString();
        m_jobs.append(j);
    }
    saveSoon();
    emit downloadsChanged();
    pump();
}

void Reader::pump()
{
    // the job at work: its pages, one after another
    for (Job &j : m_jobs) {
        if (j.state != u"loading")
            continue;
        if (j.request != 0 || j.pages.isEmpty())
            return; // (its pages are being asked)
        if (j.done >= j.total) {
            // done: kept, said
            QJsonArray files;
            const QDir dir(chapterDir(j.key, j.chapterId));
            QStringList names = dir.entryList(QDir::Files);
            std::sort(names.begin(), names.end(), Cbz::naturalLess);
            for (const QString &n : names)
                files.append(n);
            QJsonObject all = m_downloaded.value(j.key).toObject();
            all.insert(j.chapterId, QJsonObject{{QStringLiteral("title"), j.title}, {QStringLiteral("name"), j.name},
                                                {QStringLiteral("files"), files}, {QStringLiteral("bytes"), double(j.bytes)},
                                                {QStringLiteral("at"), double(now())}});
            m_downloaded.insert(j.key, all);
            j.state = QStringLiteral("done");
            const QString name = j.name + QStringLiteral(" · ") + j.title;
            m_jobs.erase(std::remove_if(m_jobs.begin(), m_jobs.end(), [](const Job &x) { return x.state == u"done"; }), m_jobs.end());
            m_busy = false;
            saveSoon();
            emit downloadsChanged();
            emit downloadFinished(name, {});
            pump();
            return;
        }
        const QVariantMap page = j.pages.at(j.done).toMap();
        const QString url = page.value(QStringLiteral("url")).toString();
        const QStringList headers = page.value(QStringLiteral("headers")).toStringList();
        const QString key = j.key, chapterId = j.chapterId;
        const int index = j.done;
        const QString cached = pageCacheFile(url);
        const auto store = [this, key, chapterId, index](const QByteArray &body, const QString &error) {
            auto it = std::find_if(m_jobs.begin(), m_jobs.end(), [&](const Job &x) { return x.key == key && x.chapterId == chapterId; });
            if (it == m_jobs.end() || it->state != u"loading")
                return; // (cancelled)
            const QString ext = extensionOf(body);
            if (ext.isEmpty()) {
                it->state = QStringLiteral("failed");
                it->error = error.isEmpty() ? tr("A page could not be downloaded.") : error;
                m_busy = false;
                emit downloadsChanged();
                emit downloadFinished(it->name + QStringLiteral(" · ") + it->title, it->error);
                pump();
                return;
            }
            const QString dir = chapterDir(key, chapterId);
            QDir().mkpath(dir);
            QSaveFile out(dir + QStringLiteral("/%1.").arg(index + 1, 4, 10, QLatin1Char('0')) + ext);
            if (out.open(QIODevice::WriteOnly)) {
                out.write(body);
                out.commit();
            }
            it->done = index + 1;
            it->bytes += body.size();
            emit downloadsChanged();
            pump();
        };
        // (already fetched for reading: from the cache)
        QFile f(cached);
        if (f.open(QIODevice::ReadOnly)) {
            const QByteArray body = f.readAll();
            QMetaObject::invokeMethod(this, [store, body] { store(body, {}); }, Qt::QueuedConnection);
            return;
        }
        Http::get(url, headers, this, [store](int status, const QByteArray &body, const QString &error) {
            store(status == 200 ? body : QByteArray(), status ? QStringLiteral("HTTP %1").arg(status) : error);
        }, kPageLimit, 30000);
        return;
    }
    // the next one queued
    if (m_busy)
        return;
    for (Job &j : m_jobs) {
        if (j.state != u"queued")
            continue;
        j.state = QStringLiteral("loading");
        m_busy = true;
        j.request = m_addons->pages(j.type, j.chapterId, j.addonUrl);
        m_addonRequests.insert(j.request, 0);
        emit downloadsChanged();
        return;
    }
}

bool Reader::downloaded(const QString &key, const QString &chapterId) const
{
    return m_downloaded.value(key).toObject().contains(chapterId);
}

QVariantMap Reader::downloadStates(const QString &key) const
{
    QVariantMap out;
    const QJsonObject done = m_downloaded.value(key).toObject();
    for (auto it = done.constBegin(); it != done.constEnd(); ++it)
        out.insert(it.key(), QStringLiteral("done"));
    for (const Job &j : m_jobs)
        if (j.key == key)
            out.insert(j.chapterId, j.state);
    return out;
}

void Reader::cancelDownload(const QString &key, const QString &chapterId)
{
    const auto it = std::find_if(m_jobs.begin(), m_jobs.end(), [&](const Job &j) { return j.key == key && j.chapterId == chapterId; });
    if (it == m_jobs.end())
        return;
    if (it->state == u"loading")
        m_busy = false;
    m_jobs.erase(it);
    QDir(chapterDir(key, chapterId)).removeRecursively();
    emit downloadsChanged();
    pump();
}

void Reader::removeDownload(const QString &key, const QString &chapterId)
{
    cancelDownload(key, chapterId);
    QJsonObject all = m_downloaded.value(key).toObject();
    if (!all.contains(chapterId))
        return;
    all.remove(chapterId);
    if (all.isEmpty())
        m_downloaded.remove(key);
    else
        m_downloaded.insert(key, all);
    QDir(chapterDir(key, chapterId)).removeRecursively();
    saveSoon();
    emit downloadsChanged();
}

QVariantList Reader::downloads() const
{
    QVariantList out;
    for (const Job &j : m_jobs)
        out.append(QVariantMap{{QStringLiteral("key"), j.key}, {QStringLiteral("chapterId"), j.chapterId},
                               {QStringLiteral("name"), j.name}, {QStringLiteral("title"), j.title},
                               {QStringLiteral("state"), j.state}, {QStringLiteral("done"), j.done},
                               {QStringLiteral("total"), j.total}, {QStringLiteral("bytes"), double(j.bytes)},
                               {QStringLiteral("error"), j.error}});
    QVariantList done;
    for (auto it = m_downloaded.constBegin(); it != m_downloaded.constEnd(); ++it) {
        const QJsonObject chapters = it.value().toObject();
        for (auto c = chapters.constBegin(); c != chapters.constEnd(); ++c) {
            const QJsonObject d = c.value().toObject();
            done.append(QVariantMap{{QStringLiteral("key"), it.key()}, {QStringLiteral("chapterId"), c.key()},
                                    {QStringLiteral("name"), d.value(QStringLiteral("name")).toString()},
                                    {QStringLiteral("title"), d.value(QStringLiteral("title")).toString()},
                                    {QStringLiteral("state"), QStringLiteral("done")},
                                    {QStringLiteral("done"), d.value(QStringLiteral("files")).toArray().size()},
                                    {QStringLiteral("total"), d.value(QStringLiteral("files")).toArray().size()},
                                    {QStringLiteral("bytes"), d.value(QStringLiteral("bytes")).toDouble()},
                                    {QStringLiteral("at"), d.value(QStringLiteral("at")).toDouble()}});
        }
    }
    std::sort(done.begin(), done.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("at")).toDouble() > b.toMap().value(QStringLiteral("at")).toDouble();
    });
    return out + done;
}

double Reader::downloadedBytes() const
{
    double total = 0;
    for (auto it = m_downloaded.constBegin(); it != m_downloaded.constEnd(); ++it) {
        const QJsonObject chapters = it.value().toObject();
        for (auto c = chapters.constBegin(); c != chapters.constEnd(); ++c)
            total += c.value().toObject().value(QStringLiteral("bytes")).toDouble();
    }
    return total;
}

// the web pages kept: the oldest go past the limit
void Reader::prune()
{
    QThreadPool::globalInstance()->start([] {
        const QString dir = QFileInfo(pageCacheFile(QStringLiteral("x"))).absolutePath();
        QFileInfoList files = QDir(dir).entryInfoList(QDir::Files, QDir::Time | QDir::Reversed);
        qint64 total = 0;
        for (const QFileInfo &f : files)
            total += f.size();
        for (const QFileInfo &f : files) {
            if (total <= kCacheLimit)
                break;
            total -= f.size();
            QFile::remove(f.absoluteFilePath());
        }
    });
}

// ---- the pages' pictures -------------------------------------------------------------------

namespace {

struct PageState
{
    std::mutex lock;
    QObject *response = nullptr;
    std::atomic<bool> cancelled{false};
};

class PageResponse : public QQuickImageResponse
{
public:
    QImage image;
    QString error;
    std::shared_ptr<PageState> state = std::make_shared<PageState>();
    PageResponse() { state->response = this; }
    ~PageResponse() override
    {
        std::lock_guard<std::mutex> g(state->lock);
        state->response = nullptr;
        state->cancelled = true;
    }
    QQuickTextureFactory *textureFactory() const override { return QQuickTextureFactory::textureFactoryForImage(image); }
    QString errorString() const override { return error; }
    void cancel() override { state->cancelled = true; }
};

void deliver(const std::shared_ptr<PageState> &state, const QImage &image, const QString &error)
{
    std::lock_guard<std::mutex> g(state->lock);
    if (!state->response)
        return;
    QMetaObject::invokeMethod(state->response, [state, image, error] {
        PageResponse *r = nullptr;
        {
            std::lock_guard<std::mutex> g2(state->lock);
            r = static_cast<PageResponse *>(state->response);
        }
        if (!r)
            return;
        r->image = image;
        r->error = error;
        emit r->finished();
    }, Qt::QueuedConnection);
}

} // namespace

PageImageProvider::PageImageProvider()
{
    m_pool.setMaxThreadCount(3);
}

QQuickImageResponse *PageImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *response = new PageResponse;
    const std::shared_ptr<PageState> state = response->state;
    Reader::Source src;
    if (!Reader::source(id.section(QLatin1Char('?'), 0, 0), &src)) {
        deliver(state, {}, QStringLiteral("no such page"));
        return response;
    }
    QThreadPool *pool = &m_pool;
    pool->start([state, src, requestedSize, pool] {
        if (state->cancelled) {
            deliver(state, {}, QStringLiteral("cancelled"));
            return;
        }
        QByteArray data;
        QString error;
        if (src.kind == Reader::Source::File) {
            QFile f(src.path);
            if (f.open(QIODevice::ReadOnly) && f.size() <= kPageLimit * 2)
                data = f.readAll();
        } else if (src.kind == Reader::Source::Zip) {
            Cbz::Entry e;
            e.name = src.entry;
            e.method = quint16(src.method);
            e.compressed = src.compressed;
            e.size = src.size;
            e.offset = src.offset;
            data = Cbz::read(src.path, e, &error);
        } else {
            QFile f(Reader::pageCacheFile(src.url));
            if (f.open(QIODevice::ReadOnly))
                data = f.readAll();
        }
        if (!data.isEmpty()) {
            const QImage image = decodeAddonImage(data, requestedSize);
            deliver(state, image, image.isNull() ? QStringLiteral("not a picture") : QString());
            return;
        }
        if (src.kind != Reader::Source::Web) {
            deliver(state, {}, error.isEmpty() ? QStringLiteral("cannot read the page") : error);
            return;
        }
        // from the web (on the GUI thread, where the web access lives), kept on disk
        QMetaObject::invokeMethod(QCoreApplication::instance(), [state, src, requestedSize, pool] {
            if (state->cancelled) {
                deliver(state, {}, QStringLiteral("cancelled"));
                return;
            }
            Http::get(src.url, src.headers, QCoreApplication::instance(),
                      [state, src, requestedSize, pool](int status, const QByteArray &body, const QString &error) {
                if (status != 200 || body.isEmpty()) {
                    deliver(state, {}, status ? QStringLiteral("HTTP %1").arg(status) : error);
                    return;
                }
                pool->start([state, src, body, requestedSize] {
                    const QImage image = decodeAddonImage(body, requestedSize);
                    if (!image.isNull()) {
                        QSaveFile out(Reader::pageCacheFile(src.url));
                        if (out.open(QIODevice::WriteOnly)) {
                            out.write(body);
                            out.commit();
                        }
                    }
                    deliver(state, image, image.isNull() ? QStringLiteral("not a picture") : QString());
                });
            }, kPageLimit, 30000, Http::Lane::Pictures);
        }, Qt::QueuedConnection);
    });
    return response;
}
