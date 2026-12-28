// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "details.h"

#include "addons.h"
#include "http.h"
#include "library.h"
#include "settings.h"
#include "tageditor.h"
#include "thumbnailer.h"

#include <QPointer>
#include <QThreadPool>
#include <QCoreApplication>
#include <algorithm>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>

namespace {

QString detailsFile()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QStringLiteral("/details.json");
}

// a title as compared: lower case, letters and digits only
QString normalized(const QString &s)
{
    static const QRegularExpression junk(QStringLiteral("[^\\p{L}\\p{N}]+"));
    return s.toLower().replace(junk, QStringLiteral(" ")).simplified();
}

// how alike two titles are (0..1): the words they share
double likeness(const QString &a, const QString &b)
{
    const QStringList x = normalized(a).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    const QStringList y = normalized(b).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    if (x.isEmpty() || y.isEmpty())
        return 0;
    if (x == y)
        return 1;
    int shared = 0;
    for (const QString &w : x)
        if (y.contains(w))
            ++shared;
    return 2.0 * shared / (x.size() + y.size());
}

QString userAgent()
{
    return QCoreApplication::applicationName() + QLatin1Char('/') + QCoreApplication::applicationVersion()
           + QStringLiteral(" (media player; https://github.com/inseyven)");
}

QStringList strings(const QJsonValue &v)
{
    QStringList out;
    for (const QJsonValue &x : v.toArray()) {
        if (x.isObject())
            out << x.toObject().value(QStringLiteral("name")).toString();
        else
            out << x.toString();
    }
    out.removeAll(QString());
    return out;
}

const QString tmdbImages = QStringLiteral("https://image.tmdb.org/t/p/");

} // namespace

Details::Details(Settings *settings, Library *library, Addons *addons, TagEditor *tags, QObject *parent)
    : QObject(parent), m_settings(settings), m_library(library), m_addons(addons), m_tags(tags)
{
    load();
    connect(m_addons, &Addons::searchReady, this, &Details::onSearchReady);
    connect(m_addons, &Addons::metaReady, this, &Details::onMetaReady);
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(1500);
    connect(&m_saveTimer, &QTimer::timeout, this, &Details::save);
    m_mbTimer.setSingleShot(true);
    connect(&m_mbTimer, &QTimer::timeout, this, &Details::nextMb);
    m_coverTimer.setSingleShot(true);
    m_coverTimer.setInterval(1100);
    connect(&m_coverTimer, &QTimer::timeout, this, &Details::nextCover);
    connect(m_settings, &Settings::tmdbKeyChanged, this, [this] {
        checkTmdb();
        // a key set: what the add-ons could not tell is asked again
        for (auto it = m_entries.begin(); it != m_entries.end();) {
            if (it->value(QStringLiteral("missing")).toBool() || it->value(QStringLiteral("source")).toString() != QLatin1String("tmdb"))
                it = m_entries.erase(it);
            else
                ++it;
        }
        ++m_revision;
        emit changed();
        m_saveTimer.start();
    });
    // the covers, once the library has settled (and again after a scan)
    connect(m_library, &Library::changed, this, [this] {
        if (m_settings->webCovers())
            QTimer::singleShot(4000, this, &Details::fetchCovers);
    });
    connect(m_settings, &Settings::webCoversChanged, this, [this] {
        if (m_settings->webCovers())
            fetchCovers();
    });
}

bool Details::tmdb() const
{
    return !m_settings->tmdbKey().trimmed().isEmpty();
}

QString Details::keyOf(const QString &kind, const QString &title, int year) const
{
    return kind + QLatin1Char('|') + normalized(title) + QLatin1Char('|') + QString::number(year > 0 ? year : 0);
}

void Details::load()
{
    QFile f(detailsFile());
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    for (auto it = o.begin(); it != o.end(); ++it) {
        QVariantMap e = it.value().toObject().toVariantMap();
        // (kept before the IMDb id was: an add-on's id is one)
        const QString id = e.value(QStringLiteral("id")).toString();
        if (!e.contains(QStringLiteral("imdb")) && id.startsWith(QLatin1String("tt")))
            e.insert(QStringLiteral("imdb"), id.section(QLatin1Char(':'), 0, 0));
        m_entries.insert(it.key(), e);
    }
    for (const QJsonValue &v : o.value(QStringLiteral("$covers")).toArray())
        m_coversSeen.insert(v.toString());
    m_entries.remove(QStringLiteral("$covers"));
}

void Details::save()
{
    QJsonObject o;
    for (auto it = m_entries.cbegin(); it != m_entries.cend(); ++it)
        o.insert(it.key(), QJsonObject::fromVariantMap(it.value()));
    QJsonArray covers;
    for (const QString &k : m_coversSeen)
        covers.append(k);
    o.insert(QStringLiteral("$covers"), covers);
    QFile f(detailsFile());
    if (f.open(QIODevice::WriteOnly))
        f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
}

QVariantMap Details::of(const QString &kind, const QString &title, int year, const QVariantList &seasons)
{
    if (title.trimmed().isEmpty() || (kind != QLatin1String("movie") && kind != QLatin1String("series")))
        return {};
    const QString key = keyOf(kind, title, year);
    const auto it = m_entries.constFind(key);
    if (it != m_entries.constEnd()) {
        if (!it->value(QStringLiteral("missing")).toBool())
            return *it;
        // nothing found: asked again after a day (a key, an add-on since)
        const qint64 at = it->value(QStringLiteral("fetched")).toLongLong();
        if (QDateTime::currentMSecsSinceEpoch() - at < 24 * 3600 * 1000)
            return {};
    }
    if (!m_settings->webDetails())
        return {};
    Lookup l{key, kind, title, year, {}};
    for (const QVariant &s : seasons)
        l.seasons << s.toInt();
    start(l);
    return {};
}

void Details::refresh(const QString &kind, const QString &title, int year, const QVariantList &seasons)
{
    forget(kind, title, year);
    of(kind, title, year, seasons);
}

void Details::forget(const QString &kind, const QString &title, int year)
{
    if (m_entries.remove(keyOf(kind, title, year)) > 0) {
        ++m_revision;
        emit changed();
        m_saveTimer.start();
    }
}

QVariantMap Details::episode(const QString &title, int year, int season, int episode)
{
    const QVariantMap e = m_entries.value(keyOf(QStringLiteral("series"), title, year));
    for (const QVariant &v : e.value(QStringLiteral("videos")).toList()) {
        const QVariantMap m = v.toMap();
        if (m.value(QStringLiteral("season")).toInt() == season && m.value(QStringLiteral("episode")).toInt() == episode)
            return m;
    }
    return {};
}

void Details::start(const Lookup &l)
{
    if (m_inFlight.contains(l.key))
        return;
    m_inFlight.insert(l.key);
    ++m_pending;
    // (asked from a binding: told once it is done with)
    QTimer::singleShot(0, this, [this] { emit changed(); });
    if (tmdb())
        tmdbSearch(l);
    else
        addonSearch(l);
}

void Details::finish(const QString &key, const QVariantMap &entry)
{
    m_inFlight.remove(key);
    --m_pending;
    QVariantMap e = entry;
    e.insert(QStringLiteral("fetched"), QDateTime::currentMSecsSinceEpoch());
    m_entries.insert(key, e);
    ++m_revision;
    emit changed();
    m_saveTimer.start();
}

// ---- TMDB ----

void Details::checkTmdb()
{
    const auto say = [this](const QString &state) {
        if (m_tmdbState == state)
            return;
        m_tmdbState = state;
        emit tmdbStateChanged();
    };
    const int asked = ++m_tmdbAsked;
    if (!tmdb()) {
        say(QString());
        return;
    }
    say(QStringLiteral("checking"));
    Http::get(tmdbUrl(QStringLiteral("/configuration"), {}), tmdbHeaders(), this, [this, say, asked](int status, const QByteArray &, const QString &) {
        if (asked == m_tmdbAsked) // (not another key's)
            say(status == 200 ? QStringLiteral("ok") : status == 401 ? QStringLiteral("bad") : QStringLiteral("offline"));
    });
}

QStringList Details::tmdbHeaders() const
{
    const QString key = m_settings->tmdbKey().trimmed();
    QStringList h{QStringLiteral("Accept: application/json")};
    // a v4 read access token (a long JWT) goes as a bearer; a v3 key in the url
    if (key.startsWith(QLatin1String("ey")) && key.size() > 60)
        h << QStringLiteral("Authorization: Bearer ") + key;
    return h;
}

QString Details::tmdbUrl(const QString &path, const QStringList &query) const
{
    const QString key = m_settings->tmdbKey().trimmed();
    QStringList q = query;
    if (!(key.startsWith(QLatin1String("ey")) && key.size() > 60))
        q << QStringLiteral("api_key=") + QString::fromLatin1(QUrl::toPercentEncoding(key));
    q << QStringLiteral("language=") + QString::fromLatin1(QUrl::toPercentEncoding(m_settings->detailsLanguage().isEmpty()
                                                                                     ? QStringLiteral("en-US") : m_settings->detailsLanguage()));
    return QStringLiteral("https://api.themoviedb.org/3") + path + QLatin1Char('?') + q.join(QLatin1Char('&'));
}

void Details::tmdbSearch(const Lookup &l)
{
    const bool movie = l.kind == QLatin1String("movie");
    QStringList q{QStringLiteral("query=") + QString::fromLatin1(QUrl::toPercentEncoding(l.title)), QStringLiteral("include_adult=false")};
    if (l.year > 0)
        q << (movie ? QStringLiteral("year=") : QStringLiteral("first_air_date_year=")) + QString::number(l.year);
    const QString url = tmdbUrl(movie ? QStringLiteral("/search/movie") : QStringLiteral("/search/tv"), q);
    Http::get(url, tmdbHeaders(), this, [this, l, movie](int status, const QByteArray &body, const QString &error) {
        if (status != 200) {
            // (a wrong key: the add-ons may still know)
            if (status == 401 || status == 0) {
                m_inFlight.remove(l.key);
                --m_pending;
                addonSearch(l);
                return;
            }
            finish(l.key, {{QStringLiteral("missing"), true}, {QStringLiteral("error"), error}});
            return;
        }
        const QJsonArray results = QJsonDocument::fromJson(body).object().value(QStringLiteral("results")).toArray();
        QString best;
        double bestScore = 0;
        for (const QJsonValue &v : results) {
            const QJsonObject r = v.toObject();
            const QString name = r.value(movie ? QStringLiteral("title") : QStringLiteral("name")).toString();
            const QString original = r.value(movie ? QStringLiteral("original_title") : QStringLiteral("original_name")).toString();
            const QString date = r.value(movie ? QStringLiteral("release_date") : QStringLiteral("first_air_date")).toString();
            double score = std::max(likeness(name, l.title), likeness(original, l.title));
            if (l.year > 0 && date.left(4).toInt() == l.year)
                score += 0.3;
            else if (l.year > 0 && std::abs(date.left(4).toInt() - l.year) == 1)
                score += 0.1;
            score += std::min(0.1, r.value(QStringLiteral("popularity")).toDouble() / 1000);
            if (score > bestScore) {
                bestScore = score;
                best = QString::number(r.value(QStringLiteral("id")).toInt());
            }
        }
        if (best.isEmpty() || bestScore < 0.5) {
            m_inFlight.remove(l.key);
            --m_pending;
            addonSearch(l);
            return;
        }
        tmdbDetails(l, best);
    });
}

void Details::tmdbDetails(const Lookup &l, const QString &id)
{
    const bool movie = l.kind == QLatin1String("movie");
    // (its trailers in the language of the details, else in English)
    const QString lang = m_settings->detailsLanguage().isEmpty() ? QStringLiteral("en") : m_settings->detailsLanguage().left(2);
    const QString videoLanguages = QStringLiteral("include_video_language=") + lang + QStringLiteral(",en,null");
    QStringList q{QStringLiteral("append_to_response=credits,external_ids,videos"), videoLanguages};
    if (!movie && !l.seasons.isEmpty()) {
        // the seasons on disk, their episodes with them (up to a few)
        QStringList parts{QStringLiteral("credits"), QStringLiteral("external_ids"), QStringLiteral("videos")};
        int n = 0;
        for (int s : l.seasons)
            if (s >= 0 && n++ < 8)
                parts << QStringLiteral("season/%1").arg(s);
        q = {QStringLiteral("append_to_response=") + parts.join(QLatin1Char(',')), videoLanguages};
    }
    const QString url = tmdbUrl((movie ? QStringLiteral("/movie/") : QStringLiteral("/tv/")) + id, q);
    Http::get(url, tmdbHeaders(), this, [this, l, id, movie](int status, const QByteArray &body, const QString &error) {
        if (status != 200) {
            finish(l.key, {{QStringLiteral("missing"), true}, {QStringLiteral("error"), error}});
            return;
        }
        const QJsonObject o = QJsonDocument::fromJson(body).object();
        const QString date = o.value(movie ? QStringLiteral("release_date") : QStringLiteral("first_air_date")).toString();
        QVariantMap e{
            {QStringLiteral("source"), QStringLiteral("tmdb")},
            {QStringLiteral("id"), QStringLiteral("tmdb:") + id},
            {QStringLiteral("type"), l.kind},
            {QStringLiteral("name"), o.value(movie ? QStringLiteral("title") : QStringLiteral("name")).toString()},
            {QStringLiteral("originalName"), o.value(movie ? QStringLiteral("original_title") : QStringLiteral("original_name")).toString()},
            {QStringLiteral("year"), date.left(4)},
            {QStringLiteral("released"), date},
            {QStringLiteral("description"), o.value(QStringLiteral("overview")).toString()},
            {QStringLiteral("tagline"), o.value(QStringLiteral("tagline")).toString()},
            {QStringLiteral("genres"), strings(o.value(QStringLiteral("genres")))},
            {QStringLiteral("rating"), o.value(QStringLiteral("vote_average")).toDouble() > 0
                                         ? QString::number(o.value(QStringLiteral("vote_average")).toDouble(), 'f', 1) : QString()},
        };
        // (for subtitles, Trakt: the IMDb id)
        QString imdb = o.value(QStringLiteral("imdb_id")).toString();
        if (imdb.isEmpty())
            imdb = o.value(QStringLiteral("external_ids")).toObject().value(QStringLiteral("imdb_id")).toString();
        e.insert(QStringLiteral("imdb"), imdb);
        e.insert(QStringLiteral("tmdbId"), id.toInt());
        const QString poster = o.value(QStringLiteral("poster_path")).toString();
        const QString backdrop = o.value(QStringLiteral("backdrop_path")).toString();
        e.insert(QStringLiteral("poster"), poster.isEmpty() ? QString() : Addons::imageUrl(tmdbImages + QStringLiteral("w500") + poster));
        e.insert(QStringLiteral("background"), backdrop.isEmpty() ? QString() : Addons::imageUrl(tmdbImages + QStringLiteral("w1280") + backdrop));
        if (movie) {
            const int minutes = o.value(QStringLiteral("runtime")).toInt();
            e.insert(QStringLiteral("runtime"), minutes > 0 ? QStringLiteral("%1 min").arg(minutes) : QString());
        } else {
            e.insert(QStringLiteral("seasonCount"), o.value(QStringLiteral("number_of_seasons")).toInt());
            e.insert(QStringLiteral("episodeCount"), o.value(QStringLiteral("number_of_episodes")).toInt());
            e.insert(QStringLiteral("status"), o.value(QStringLiteral("status")).toString());
        }
        // the cast (a few) and the director (films) or creators (series)
        const QJsonObject credits = o.value(QStringLiteral("credits")).toObject();
        QStringList cast;
        for (const QJsonValue &v : credits.value(QStringLiteral("cast")).toArray()) {
            if (cast.size() >= 8)
                break;
            cast << v.toObject().value(QStringLiteral("name")).toString();
        }
        cast.removeAll(QString());
        e.insert(QStringLiteral("cast"), cast);
        // and their faces, for the cast as faces
        QVariantList people;
        for (const QJsonValue &v : credits.value(QStringLiteral("cast")).toArray()) {
            const QJsonObject c = v.toObject();
            if (people.size() >= 12)
                break;
            const QString name = c.value(QStringLiteral("name")).toString();
            if (name.isEmpty())
                continue;
            const QString path = c.value(QStringLiteral("profile_path")).toString();
            people.append(QVariantMap{{QStringLiteral("name"), name},
                                      {QStringLiteral("role"), c.value(QStringLiteral("character")).toString().left(40)},
                                      {QStringLiteral("picture"), path.isEmpty() ? QString() : Addons::imageUrl(tmdbImages + QStringLiteral("w185") + path)}});
        }
        e.insert(QStringLiteral("people"), people);
        QStringList director;
        if (movie) {
            for (const QJsonValue &v : credits.value(QStringLiteral("crew")).toArray())
                if (v.toObject().value(QStringLiteral("job")).toString() == QLatin1String("Director"))
                    director << v.toObject().value(QStringLiteral("name")).toString();
        } else {
            director = strings(o.value(QStringLiteral("created_by")));
        }
        director.removeAll(QString());
        e.insert(QStringLiteral("director"), director);
        // the credits as a film's end titles: who plays whom, then the crew
        // that makes it (its job: QML says it in words)
        QVariantList lines;
        for (const QJsonValue &v : credits.value(QStringLiteral("cast")).toArray()) {
            const QJsonObject c = v.toObject();
            if (lines.size() >= 10)
                break;
            if (!c.value(QStringLiteral("name")).toString().isEmpty())
                lines.append(QVariantMap{{QStringLiteral("role"), c.value(QStringLiteral("character")).toString().left(40)},
                                         {QStringLiteral("job"), QStringLiteral("cast")},
                                         {QStringLiteral("name"), c.value(QStringLiteral("name")).toString()}});
        }
        if (movie) {
            static const QList<QPair<QString, QString>> jobs{{QStringLiteral("Director"), QStringLiteral("director")},
                                                            {QStringLiteral("Screenplay"), QStringLiteral("writer")},
                                                            {QStringLiteral("Writer"), QStringLiteral("writer")},
                                                            {QStringLiteral("Director of Photography"), QStringLiteral("photography")},
                                                            {QStringLiteral("Original Music Composer"), QStringLiteral("music")}};
            for (const auto &job : jobs) {
                int n = 0;
                for (const QJsonValue &v : credits.value(QStringLiteral("crew")).toArray()) {
                    const QJsonObject c = v.toObject();
                    if (c.value(QStringLiteral("job")).toString() != job.first || n >= 2)
                        continue;
                    const QString name = c.value(QStringLiteral("name")).toString();
                    bool known = false;
                    for (const QVariant &line : std::as_const(lines))
                        known = known || (line.toMap().value(QStringLiteral("job")) == job.second && line.toMap().value(QStringLiteral("name")) == name);
                    if (name.isEmpty() || known)
                        continue;
                    lines.append(QVariantMap{{QStringLiteral("role"), QString()}, {QStringLiteral("job"), job.second}, {QStringLiteral("name"), name}});
                    ++n;
                }
            }
        }
        e.insert(QStringLiteral("credits"), lines);
        // the language it was made in, in its own words
        const QString original = o.value(QStringLiteral("original_language")).toString();
        if (!original.isEmpty() && original != u"xx") {
            QString language = QLocale(original).nativeLanguageName();
            if (!language.isEmpty())
                e.insert(QStringLiteral("language"), language.left(1).toUpper() + language.mid(1));
        }
        // its trailers (YouTube), the official ones first
        QVariantList trailers;
        QList<QJsonObject> found;
        for (const QJsonValue &v : o.value(QStringLiteral("videos")).toObject().value(QStringLiteral("results")).toArray()) {
            const QJsonObject t = v.toObject();
            const QString type = t.value(QStringLiteral("type")).toString();
            if (t.value(QStringLiteral("site")).toString() == u"YouTube" && (type == u"Trailer" || type == u"Teaser"))
                found << t;
        }
        std::stable_sort(found.begin(), found.end(), [](const QJsonObject &a, const QJsonObject &b) {
            const int x = (a.value(QStringLiteral("type")).toString() == u"Trailer" ? 2 : 0) + (a.value(QStringLiteral("official")).toBool() ? 1 : 0);
            const int y = (b.value(QStringLiteral("type")).toString() == u"Trailer" ? 2 : 0) + (b.value(QStringLiteral("official")).toBool() ? 1 : 0);
            return x > y;
        });
        static const QRegularExpression ytId(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
        for (const QJsonObject &t : std::as_const(found)) {
            const QString key = t.value(QStringLiteral("key")).toString();
            if (ytId.match(key).hasMatch() && trailers.size() < 4)
                trailers.append(QVariantMap{{QStringLiteral("ytId"), key}, {QStringLiteral("title"), t.value(QStringLiteral("name")).toString().left(80)},
                                            {QStringLiteral("image"), Addons::imageUrl(QStringLiteral("https://i.ytimg.com/vi/%1/hqdefault.jpg").arg(key))}});
        }
        e.insert(QStringLiteral("trailers"), trailers);
        // the episodes of the seasons asked for
        QVariantList videos;
        for (auto it = o.begin(); it != o.end(); ++it) {
            if (!it.key().startsWith(QLatin1String("season/")))
                continue;
            for (const QJsonValue &v : it.value().toObject().value(QStringLiteral("episodes")).toArray()) {
                const QJsonObject ep = v.toObject();
                const QString still = ep.value(QStringLiteral("still_path")).toString();
                videos.append(QVariantMap{
                    {QStringLiteral("season"), ep.value(QStringLiteral("season_number")).toInt()},
                    {QStringLiteral("episode"), ep.value(QStringLiteral("episode_number")).toInt()},
                    {QStringLiteral("title"), ep.value(QStringLiteral("name")).toString()},
                    {QStringLiteral("overview"), ep.value(QStringLiteral("overview")).toString()},
                    {QStringLiteral("released"), ep.value(QStringLiteral("air_date")).toString()},
                    {QStringLiteral("runtime"), ep.value(QStringLiteral("runtime")).toInt()},
                    {QStringLiteral("thumbnail"), still.isEmpty() ? QString() : Addons::imageUrl(tmdbImages + QStringLiteral("w500") + still)},
                });
            }
        }
        e.insert(QStringLiteral("videos"), videos);
        finish(l.key, e);
    });
}

// ---- the add-ons' catalogs ----

void Details::addonSearch(const Lookup &l)
{
    if (!m_addons->canSearch()) {
        finish(l.key, {{QStringLiteral("missing"), true}});
        return;
    }
    if (!m_inFlight.contains(l.key)) {
        m_inFlight.insert(l.key);
        ++m_pending;
    }
    const int request = m_addons->search(l.title);
    m_searches.insert(request, l);
}

void Details::onSearchReady(int request, const QVariantList &groups, bool done)
{
    const auto it = m_searches.constFind(request);
    if (it == m_searches.constEnd() || !done)
        return;
    const Lookup l = *it;
    m_searches.remove(request);
    QVariantMap best;
    double bestScore = 0;
    for (const QVariant &g : groups) {
        for (const QVariant &v : g.toMap().value(QStringLiteral("items")).toList()) {
            const QVariantMap p = v.toMap();
            if (p.value(QStringLiteral("type")).toString() != l.kind)
                continue;
            double score = likeness(p.value(QStringLiteral("name")).toString(), l.title);
            const int year = p.value(QStringLiteral("year")).toString().left(4).toInt();
            if (l.year > 0 && year == l.year)
                score += 0.3;
            else if (l.year > 0 && year > 0 && std::abs(year - l.year) == 1)
                score += 0.1;
            if (score > bestScore) {
                bestScore = score;
                best = p;
            }
        }
    }
    if (best.isEmpty() || bestScore < 0.6) {
        finish(l.key, {{QStringLiteral("missing"), true}});
        return;
    }
    // its details (the cast, the episodes) from the add-on that knows it
    const int meta = m_addons->meta(l.kind, best.value(QStringLiteral("id")).toString(), best.value(QStringLiteral("addonUrl")).toString());
    Lookup m = l;
    m_metas.insert(meta, m);
    best.insert(QStringLiteral("source"), QStringLiteral("addon"));
    m_entries.insert(l.key, best);   // (the preview meanwhile)
}

void Details::onMetaReady(int request, const QVariantMap &meta, const QString &error)
{
    // a poster for a work of someone's, from the add-on that knows its IMDb id
    if (const auto pp = m_personPosters.constFind(request); pp != m_personPosters.constEnd()) {
        const auto [who, imdb] = *pp;
        m_personPosters.remove(request);
        const QString poster = meta.value(QStringLiteral("poster")).toString();
        if (!error.isEmpty() || poster.isEmpty() || !m_people.contains(who))
            return;
        QVariantMap person = m_people.value(who);
        QVariantList credits = person.value(QStringLiteral("credits")).toList();
        for (QVariant &v : credits) {
            QVariantMap c = v.toMap();
            if (c.value(QStringLiteral("imdb")).toString() == imdb) {
                c.insert(QStringLiteral("poster"), poster);
                v = c;
            }
        }
        person.insert(QStringLiteral("credits"), credits);
        m_people.insert(who, person);
        ++m_revision;
        emit changed();
        return;
    }
    const auto it = m_metas.constFind(request);
    if (it == m_metas.constEnd())
        return;
    const Lookup l = *it;
    m_metas.remove(request);
    QVariantMap e = m_entries.value(l.key);
    if (error.isEmpty() && !meta.isEmpty()) {
        for (auto k = meta.cbegin(); k != meta.cend(); ++k)
            if (!k.value().toString().isEmpty() || k.value().typeId() != QMetaType::QString)
                e.insert(k.key(), k.value());
    }
    e.insert(QStringLiteral("source"), QStringLiteral("addon"));
    e.insert(QStringLiteral("type"), l.kind);
    // (most catalogs name things by their IMDb id)
    const QString id = e.value(QStringLiteral("id")).toString();
    if (id.startsWith(QLatin1String("tt")))
        e.insert(QStringLiteral("imdb"), id.section(QLatin1Char(':'), 0, 0));
    finish(l.key, e);
}

// ---- album covers ----

void Details::fetchCovers()
{
    if (!m_settings->webCovers())
        return;
    for (const QVariant &v : m_library->albums()) {
        const QVariantMap a = v.toMap();
        const QString artist = a.value(QStringLiteral("artist")).toString();
        const QString album = a.value(QStringLiteral("title")).toString();
        if (album.isEmpty() || artist.isEmpty())
            continue;
        const QString key = normalized(artist) + QLatin1Char('|') + normalized(album);
        if (m_coversSeen.contains(key))
            continue;
        bool queued = false;
        for (const QVariantMap &q : m_coverQueue)
            if (q.value(QStringLiteral("key")).toString() == key)
                queued = true;
        if (queued)
            continue;
        // the songs' files (the cover goes beside each)
        QStringList paths;
        for (const QVariant &s : m_library->album(a.value(QStringLiteral("key")).toString()).value(QStringLiteral("songs")).toList())
            paths << s.toMap().value(QStringLiteral("path")).toString();
        paths.removeAll(QString());
        if (paths.isEmpty())
            continue;
        m_coverQueue.append({{QStringLiteral("key"), key}, {QStringLiteral("artist"), artist},
                             {QStringLiteral("album"), album}, {QStringLiteral("paths"), paths}});
    }
    if (!m_coverBusy && !m_coverQueue.isEmpty() && !m_coverTimer.isActive())
        QTimer::singleShot(100, this, &Details::nextCover);
}

void Details::nextCover()
{
    if (m_coverBusy || m_coverQueue.isEmpty())
        return;
    const QVariantMap job = m_coverQueue.takeFirst();
    const QStringList paths = job.value(QStringLiteral("paths")).toStringList();
    const QString key = job.value(QStringLiteral("key")).toString();
    // with a cover of its own (in the file, beside it, or chosen): nothing to look for
    // (opening the file takes its time: not on the interface's thread)
    const QString first = paths.first();
    m_coverBusy = true;
    QPointer<Details> self(this);
    QThreadPool::globalInstance()->start([self, job, key, paths, first] {
        const bool has = QFileInfo::exists(Thumbnailer::coverOverridePath(first)) || !Thumbnailer::frameAt(first, -1, 0.15, 64).isNull();
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, job, key, paths, has] {
            if (!self)
                return;
            if (!has) {
                self->coverSearch(job.value(QStringLiteral("artist")).toString(), job.value(QStringLiteral("album")).toString(), paths);
                return;
            }
            self->m_coverBusy = false;
            self->m_coversSeen.insert(key);
            self->m_saveTimer.start();
            self->m_coverTimer.start();
        }, Qt::QueuedConnection);
    });
}

void Details::coverSearch(const QString &artist, const QString &album, const QStringList &paths)
{
    const QString key = normalized(artist) + QLatin1Char('|') + normalized(album);
    auto quoted = [](const QString &s) {
        QString q = s;
        q.replace(QLatin1Char('"'), QStringLiteral("\\\""));
        return QLatin1Char('"') + q + QLatin1Char('"');
    };
    const QString query = QStringLiteral("artist:%1 AND releasegroup:%2").arg(quoted(artist), quoted(album));
    const QString url = QStringLiteral("https://musicbrainz.org/ws/2/release-group/?fmt=json&limit=5&query=")
                        + QString::fromLatin1(QUrl::toPercentEncoding(query));
    mbGet(url, [this, key, artist, album, paths](int status, const QByteArray &body, const QString &) {
        QString id;
        if (status == 200) {
            double best = 0;
            for (const QJsonValue &v : QJsonDocument::fromJson(body).object().value(QStringLiteral("release-groups")).toArray()) {
                const QJsonObject g = v.toObject();
                double score = likeness(g.value(QStringLiteral("title")).toString(), album);
                QStringList credits;
                for (const QJsonValue &c : g.value(QStringLiteral("artist-credit")).toArray())
                    credits << c.toObject().value(QStringLiteral("name")).toString();
                if (likeness(credits.join(QLatin1Char(' ')), artist) > 0.5)
                    score += 0.5;
                if (score > best) {
                    best = score;
                    id = g.value(QStringLiteral("id")).toString();
                }
            }
            if (best < 0.9)
                id.clear();
        }
        if (id.isEmpty()) {
            m_coversSeen.insert(key);
            m_coverBusy = false;
            m_saveTimer.start();
            m_coverTimer.start();
            return;
        }
        coverFetch(key, QStringLiteral("https://coverartarchive.org/release-group/") + id + QStringLiteral("/front-500"), paths, 0);
    });
}

void Details::coverFetch(const QString &key, const QString &url, const QStringList &paths, int step)
{
    Http::get(url, {QStringLiteral("User-Agent: ") + userAgent()}, this,
              [this, key, url, paths, step](int status, const QByteArray &body, const QString &) {
        QImage image;
        if (status == 200)
            image.loadFromData(body);
        if (image.isNull() && step == 0 && status != 404) {
            // (the 500 px front may be missing: the full one)
            QString full = url;
            full.chop(QStringLiteral("-500").size());
            coverFetch(key, full, paths, 1);
            return;
        }
        if (!image.isNull()) {
            if (image.width() > 1000)
                image = image.scaledToWidth(1000, Qt::SmoothTransformation);
            for (const QString &p : paths) {
                const QString out = Thumbnailer::coverOverridePath(p);
                QDir().mkpath(QFileInfo(out).absolutePath());
                if (image.save(out, "JPG", 92))
                    m_tags->bumpRevision(QUrl::fromLocalFile(p).toString());
            }
            ++m_coversFound;
            ++m_revision;
            emit changed();
        }
        m_coversSeen.insert(key);
        m_coverBusy = false;
        m_saveTimer.start();
        m_coverTimer.start();
    }, 8 * 1024 * 1024);
}

// ---- MusicBrainz, one request a second ----

void Details::mbGet(const QString &url, Http::Done done)
{
    m_mbQueue.append({url, std::move(done)});
    if (!m_mbTimer.isActive())
        nextMb();
}

void Details::nextMb()
{
    if (m_mbQueue.isEmpty())
        return;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (now - m_mbLast < 1100) {
        m_mbTimer.start(int(1100 - (now - m_mbLast)));
        return;
    }
    m_mbLast = now;
    const MbRequest r = m_mbQueue.takeFirst();
    Http::get(r.url, {QStringLiteral("User-Agent: ") + userAgent(), QStringLiteral("Accept: application/json")}, this, r.done);
    if (!m_mbQueue.isEmpty())
        m_mbTimer.start(1100);
}

// ---- albums and artists ----

namespace {
QString quotedTerm(const QString &s)
{
    QString q = s;
    q.replace(QLatin1Char('"'), QStringLiteral("\\\""));
    return QLatin1Char('"') + q + QLatin1Char('"');
}

QStringList topGenres(const QJsonObject &o)
{
    // its genres, else its tags, the most voted first
    QList<QPair<int, QString>> list;
    for (const char *field : {"genres", "tags"}) {
        for (const QJsonValue &v : o.value(QLatin1String(field)).toArray()) {
            const QJsonObject g = v.toObject();
            const QString name = g.value(QStringLiteral("name")).toString();
            if (!name.isEmpty() && g.value(QStringLiteral("count")).toInt() > 0)
                list.append({g.value(QStringLiteral("count")).toInt(), name});
        }
        if (!list.isEmpty())
            break;
    }
    std::stable_sort(list.begin(), list.end(), [](const auto &a, const auto &b) { return a.first > b.first; });
    QStringList out;
    for (const auto &g : std::as_const(list)) {
        QString n = g.second;
        if (!n.isEmpty())
            n[0] = n.at(0).toUpper();
        if (!out.contains(n))
            out << n;
        if (out.size() >= 4)
            break;
    }
    return out;
}

QString wikidataOf(const QJsonObject &o)
{
    for (const QJsonValue &v : o.value(QStringLiteral("relations")).toArray()) {
        const QJsonObject r = v.toObject();
        if (r.value(QStringLiteral("type")).toString() == u"wikidata")
            return r.value(QStringLiteral("url")).toObject().value(QStringLiteral("resource")).toString();
    }
    return {};
}
} // namespace

QVariantMap Details::music(const QString &key, const std::function<void()> &lookup)
{
    const auto it = m_entries.constFind(key);
    if (it != m_entries.constEnd()) {
        if (!it->value(QStringLiteral("missing")).toBool())
            return *it;
        if (QDateTime::currentMSecsSinceEpoch() - it->value(QStringLiteral("fetched")).toLongLong() < 7 * 24 * 3600 * 1000LL)
            return {};
    }
    if (!m_settings->webMusicDetails() || m_inFlight.contains(key))
        return {};
    m_inFlight.insert(key);
    ++m_pending;
    QTimer::singleShot(0, this, [this] { emit changed(); });
    lookup();
    return {};
}

QVariantMap Details::album(const QString &artist, const QString &title)
{
    if (artist.trimmed().isEmpty() || title.trimmed().isEmpty())
        return {};
    const QString key = QStringLiteral("album|") + normalized(artist) + QLatin1Char('|') + normalized(title);
    return music(key, [this, key, artist, title] { albumLookup(key, artist, title); });
}

QVariantMap Details::artist(const QString &name)
{
    if (name.trimmed().isEmpty())
        return {};
    const QString key = QStringLiteral("artist|") + normalized(name);
    return music(key, [this, key, name] { artistLookup(key, name); });
}

void Details::albumLookup(const QString &key, const QString &artist, const QString &title)
{
    const QString query = QStringLiteral("artist:%1 AND releasegroup:%2").arg(quotedTerm(artist), quotedTerm(title));
    mbGet(QStringLiteral("https://musicbrainz.org/ws/2/release-group/?fmt=json&limit=5&query=") + QString::fromLatin1(QUrl::toPercentEncoding(query)),
          [this, key, artist, title](int status, const QByteArray &body, const QString &) {
        QString id;
        double best = 0;
        if (status == 200) {
            for (const QJsonValue &v : QJsonDocument::fromJson(body).object().value(QStringLiteral("release-groups")).toArray()) {
                const QJsonObject g = v.toObject();
                double score = likeness(g.value(QStringLiteral("title")).toString(), title);
                QStringList credits;
                for (const QJsonValue &c : g.value(QStringLiteral("artist-credit")).toArray())
                    credits << c.toObject().value(QStringLiteral("name")).toString();
                if (likeness(credits.join(QLatin1Char(' ')), artist) > 0.5)
                    score += 0.5;
                if (score > best) {
                    best = score;
                    id = g.value(QStringLiteral("id")).toString();
                }
            }
        }
        if (id.isEmpty() || best < 0.9) {
            finish(key, {{QStringLiteral("missing"), true}});
            return;
        }
        mbGet(QStringLiteral("https://musicbrainz.org/ws/2/release-group/%1?fmt=json&inc=genres+tags+url-rels+releases").arg(id),
              [this, key, id](int status, const QByteArray &body, const QString &) {
            if (status != 200) {
                finish(key, {{QStringLiteral("missing"), true}});
                return;
            }
            const QJsonObject g = QJsonDocument::fromJson(body).object();
            const QString released = g.value(QStringLiteral("first-release-date")).toString();
            QVariantMap e{
                {QStringLiteral("source"), QStringLiteral("musicbrainz")},
                {QStringLiteral("mbid"), id},
                {QStringLiteral("released"), released},
                {QStringLiteral("year"), released.left(4)},
                {QStringLiteral("type"), g.value(QStringLiteral("primary-type")).toString()},
                {QStringLiteral("genres"), topGenres(g)},
            };
            // its label: from its first official release
            QString release;
            QString earliest;
            for (const QJsonValue &v : g.value(QStringLiteral("releases")).toArray()) {
                const QJsonObject r = v.toObject();
                const QString date = r.value(QStringLiteral("date")).toString();
                if (r.value(QStringLiteral("status")).toString() != u"Official")
                    continue;
                if (release.isEmpty() || (!date.isEmpty() && (earliest.isEmpty() || date < earliest))) {
                    release = r.value(QStringLiteral("id")).toString();
                    earliest = date;
                }
            }
            const QString wikidata = wikidataOf(g);
            if (release.isEmpty()) {
                wikipedia(wikidata, e, key, false);
                return;
            }
            mbGet(QStringLiteral("https://musicbrainz.org/ws/2/release/%1?fmt=json&inc=labels").arg(release),
                  [this, key, e, wikidata](int status, const QByteArray &body, const QString &) mutable {
                if (status == 200) {
                    const QJsonArray labels = QJsonDocument::fromJson(body).object().value(QStringLiteral("label-info")).toArray();
                    for (const QJsonValue &v : labels) {
                        const QString name = v.toObject().value(QStringLiteral("label")).toObject().value(QStringLiteral("name")).toString();
                        if (!name.isEmpty() && name != u"[no label]") {
                            e.insert(QStringLiteral("label"), name);
                            break;
                        }
                    }
                }
                wikipedia(wikidata, e, key, false);
            });
        });
    });
}

void Details::artistLookup(const QString &key, const QString &name)
{
    mbGet(QStringLiteral("https://musicbrainz.org/ws/2/artist/?fmt=json&limit=5&query=") + QString::fromLatin1(QUrl::toPercentEncoding(QStringLiteral("artist:") + quotedTerm(name))),
          [this, key, name](int status, const QByteArray &body, const QString &) {
        QString id;
        double best = 0;
        if (status == 200) {
            for (const QJsonValue &v : QJsonDocument::fromJson(body).object().value(QStringLiteral("artists")).toArray()) {
                const QJsonObject a = v.toObject();
                const double score = std::max(likeness(a.value(QStringLiteral("name")).toString(), name),
                                              likeness(a.value(QStringLiteral("sort-name")).toString(), name))
                                     + a.value(QStringLiteral("score")).toInt() / 1000.0;
                if (score > best) {
                    best = score;
                    id = a.value(QStringLiteral("id")).toString();
                }
            }
        }
        if (id.isEmpty() || best < 0.95) {
            finish(key, {{QStringLiteral("missing"), true}});
            return;
        }
        mbGet(QStringLiteral("https://musicbrainz.org/ws/2/artist/%1?fmt=json&inc=genres+tags+url-rels").arg(id),
              [this, key, id](int status, const QByteArray &body, const QString &) {
            if (status != 200) {
                finish(key, {{QStringLiteral("missing"), true}});
                return;
            }
            const QJsonObject a = QJsonDocument::fromJson(body).object();
            const QJsonObject life = a.value(QStringLiteral("life-span")).toObject();
            QString area = a.value(QStringLiteral("begin-area")).toObject().value(QStringLiteral("name")).toString();
            const QString country = a.value(QStringLiteral("area")).toObject().value(QStringLiteral("name")).toString();
            if (area.isEmpty())
                area = country;
            else if (!country.isEmpty() && country != area)
                area += QStringLiteral(", ") + country;
            QVariantMap e{
                {QStringLiteral("source"), QStringLiteral("musicbrainz")},
                {QStringLiteral("mbid"), id},
                {QStringLiteral("type"), a.value(QStringLiteral("type")).toString()},
                {QStringLiteral("area"), area},
                {QStringLiteral("begin"), life.value(QStringLiteral("begin")).toString().left(4)},
                {QStringLiteral("end"), life.value(QStringLiteral("ended")).toBool() ? life.value(QStringLiteral("end")).toString().left(4) : QString()},
                {QStringLiteral("genres"), topGenres(a)},
            };
            wikipedia(wikidataOf(a), e, key, true);
        });
    });
}

void Details::wikipedia(const QString &wikidataUrl, QVariantMap entry, const QString &key, bool wantImage)
{
    const QString item = QUrl(wikidataUrl).path().section(QLatin1Char('/'), -1);
    if (!item.startsWith(QLatin1Char('Q'))) {
        finish(key, entry);
        return;
    }
    const QStringList headers{QStringLiteral("User-Agent: ") + userAgent(), QStringLiteral("Accept: application/json")};
    Http::get(QStringLiteral("https://www.wikidata.org/wiki/Special:EntityData/%1.json").arg(item), headers, this,
              [this, item, entry, key, wantImage, headers](int status, const QByteArray &body, const QString &) mutable {
        if (status != 200) {
            finish(key, entry);
            return;
        }
        const QJsonObject e = QJsonDocument::fromJson(body).object().value(QStringLiteral("entities")).toObject().value(item).toObject();
        if (wantImage) {
            // its picture (P18), a file of Wikimedia Commons (in one of the
            // sizes it keeps ready: others are refused)
            const QJsonArray images = e.value(QStringLiteral("claims")).toObject().value(QStringLiteral("P18")).toArray();
            if (!images.isEmpty()) {
                const QString file = images.first().toObject().value(QStringLiteral("mainsnak")).toObject()
                                         .value(QStringLiteral("datavalue")).toObject().value(QStringLiteral("value")).toString();
                if (!file.isEmpty())
                    entry.insert(QStringLiteral("image"), Addons::imageUrl(QStringLiteral("https://commons.wikimedia.org/wiki/Special:FilePath/")
                                                                           + QString::fromLatin1(QUrl::toPercentEncoding(file)) + QStringLiteral("?width=500")));
            }
        }
        // the article in the details' language, else English
        const QJsonObject sitelinks = e.value(QStringLiteral("sitelinks")).toObject();
        QString lang = m_settings->detailsLanguage().section(QLatin1Char('-'), 0, 0).toLower();
        if (lang.isEmpty())
            lang = QStringLiteral("en");
        QString title = sitelinks.value(lang + QStringLiteral("wiki")).toObject().value(QStringLiteral("title")).toString();
        if (title.isEmpty()) {
            lang = QStringLiteral("en");
            title = sitelinks.value(QStringLiteral("enwiki")).toObject().value(QStringLiteral("title")).toString();
        }
        if (title.isEmpty()) {
            finish(key, entry);
            return;
        }
        QString page = title;
        page.replace(QLatin1Char(' '), QLatin1Char('_'));
        Http::get(QStringLiteral("https://%1.wikipedia.org/api/rest_v1/page/summary/%2").arg(lang, QString::fromLatin1(QUrl::toPercentEncoding(page))),
                  headers, this, [this, entry, key](int status, const QByteArray &body, const QString &) mutable {
            if (status == 200) {
                const QJsonObject o = QJsonDocument::fromJson(body).object();
                entry.insert(QStringLiteral("description"), o.value(QStringLiteral("extract")).toString());
                entry.insert(QStringLiteral("descriptionUrl"), o.value(QStringLiteral("content_urls")).toObject()
                                                                   .value(QStringLiteral("desktop")).toObject().value(QStringLiteral("page")).toString());
                if (!entry.contains(QStringLiteral("image"))) {
                    const QString thumb = o.value(QStringLiteral("originalimage")).toObject().value(QStringLiteral("source")).toString();
                    if (!thumb.isEmpty() && entry.value(QStringLiteral("type")).toString() != QString() && entry.contains(QStringLiteral("area")))
                        entry.insert(QStringLiteral("image"), Addons::imageUrl(thumb));
                }
            }
            finish(key, entry);
        });
    });
}

QVariantList Details::findInLibrary(const QString &query) const
{
    const QStringList words = normalized(query).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    if (words.isEmpty())
        return {};
    const auto all = [&words](const QString &hay) {
        const QString h = QLatin1Char(' ') + normalized(hay) + QLatin1Char(' ');
        for (const QString &w : words)
            if (!h.contains(w))
                return false;
        return true;
    };
    QVariantList named, others;
    for (const QVariant &v : m_library->movies()) {
        const QVariantMap m = v.toMap();
        const bool show = m.value(QStringLiteral("kind")).toString() == u"show";
        const QString title = m.value(QStringLiteral("title")).toString();
        const QVariantMap d = m_entries.value(keyOf(show ? QStringLiteral("series") : QStringLiteral("movie"), title,
                                                    m.value(QStringLiteral("year")).toInt()));
        const bool known = !d.value(QStringLiteral("missing")).toBool() && !d.isEmpty();
        const QString poster = known ? d.value(QStringLiteral("poster")).toString() : QString();
        if (all(title) || (known && all(d.value(QStringLiteral("name")).toString() + QLatin1Char(' ') + d.value(QStringLiteral("originalName")).toString()))) {
            named.append(QVariantMap{{QStringLiteral("item"), m}, {QStringLiteral("poster"), poster}, {QStringLiteral("why"), QString()}});
            continue;
        }
        if (!known)
            continue;
        // whom: one of its people; what: its genres
        QString why;
        for (const char *field : {"cast", "director"}) {
            for (const QString &p : d.value(QLatin1String(field)).toStringList())
                if (why.isEmpty() && all(p))
                    why = p;
        }
        if (why.isEmpty() && all(d.value(QStringLiteral("genres")).toStringList().join(QLatin1Char(' '))))
            why = d.value(QStringLiteral("genres")).toStringList().join(QStringLiteral(", "));
        if (!why.isEmpty())
            others.append(QVariantMap{{QStringLiteral("item"), m}, {QStringLiteral("poster"), poster}, {QStringLiteral("why"), why}});
    }
    return named + others;
}

// ---- people ----

QList<QVariantMap> Details::works(bool local) const
{
    QList<QVariantMap> out;
    const auto peopleOf = [](const QVariantMap &d) {
        // [{name, role}]: the credits' parts when there are, else the names
        QVariantList cast;
        QSet<QString> seen;
        for (const QVariant &v : d.value(QStringLiteral("people")).toList()) {
            const QVariantMap p = v.toMap();
            seen.insert(p.value(QStringLiteral("name")).toString());
            cast.append(QVariantMap{{QStringLiteral("name"), p.value(QStringLiteral("name"))}, {QStringLiteral("role"), p.value(QStringLiteral("role"))},
                                    {QStringLiteral("picture"), p.value(QStringLiteral("picture"))}});
        }
        for (const QVariant &v : d.value(QStringLiteral("credits")).toList()) {
            const QVariantMap c = v.toMap();
            const QString n = c.value(QStringLiteral("name")).toString();
            if (c.value(QStringLiteral("job")).toString() == u"cast" && !n.isEmpty() && !seen.contains(n)) {
                seen.insert(n);
                cast.append(QVariantMap{{QStringLiteral("name"), n}, {QStringLiteral("role"), c.value(QStringLiteral("role"))}});
            }
        }
        for (const QString &n : d.value(QStringLiteral("cast")).toStringList())
            if (!n.isEmpty() && !seen.contains(n)) {
                seen.insert(n);
                cast.append(QVariantMap{{QStringLiteral("name"), n}});
            }
        return cast;
    };
    if (local) {
        for (const QVariant &v : m_library->movies()) {
            const QVariantMap m = v.toMap();
            const bool show = m.value(QStringLiteral("kind")).toString() == u"show";
            const QString title = m.value(QStringLiteral("title")).toString();
            const QVariantMap d = m_entries.value(keyOf(show ? QStringLiteral("series") : QStringLiteral("movie"), title,
                                                        m.value(QStringLiteral("year")).toInt()));
            if (d.isEmpty() || d.value(QStringLiteral("missing")).toBool())
                continue;
            out.append(QVariantMap{
                {QStringLiteral("title"), d.value(QStringLiteral("name")).toString().isEmpty() ? title : d.value(QStringLiteral("name")).toString()},
                {QStringLiteral("year"), d.value(QStringLiteral("year")).toString().left(4).toInt() > 0 ? d.value(QStringLiteral("year")).toString().left(4).toInt()
                                                                                                         : m.value(QStringLiteral("year")).toInt()},
                {QStringLiteral("kind"), show ? QStringLiteral("series") : QStringLiteral("movie")},
                {QStringLiteral("poster"), d.value(QStringLiteral("poster"))},
                {QStringLiteral("page"), show ? QStringLiteral("show|") + m.value(QStringLiteral("show")).toString()
                                              : QStringLiteral("film|") + m.value(QStringLiteral("url")).toString()},
                {QStringLiteral("cast"), peopleOf(d)},
                {QStringLiteral("director"), d.value(QStringLiteral("director"))},
            });
        }
        return out;
    }
    if (!m_addons)
        return out;
    for (const QVariantMap &d : m_addons->knownDetails()) {
        const QString type = d.value(QStringLiteral("type")).toString();
        if (type != u"movie" && type != u"series")
            continue;
        out.append(QVariantMap{
            {QStringLiteral("title"), d.value(QStringLiteral("name"))},
            {QStringLiteral("year"), d.value(QStringLiteral("year")).toString().left(4).toInt()},
            {QStringLiteral("kind"), type},
            {QStringLiteral("poster"), d.value(QStringLiteral("poster"))},
            {QStringLiteral("addon"), d.value(QStringLiteral("addonUrl"))},
            {QStringLiteral("page"), QStringLiteral("addon|%1|%2|%3").arg(type, d.value(QStringLiteral("id")).toString(),
                                                                          d.value(QStringLiteral("addonUrl")).toString())},
            {QStringLiteral("cast"), peopleOf(d)},
            {QStringLiteral("director"), d.value(QStringLiteral("director"))},
        });
    }
    return out;
}

QVariantList Details::peopleMatching(const QString &query) const
{
    const QStringList words = normalized(query).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    if (words.isEmpty() || normalized(query).size() < 3)
        return {};
    // every word of the query at the start of one of the name's
    const auto fits = [&words](const QString &name) {
        const QStringList parts = normalized(name).split(QLatin1Char(' '), Qt::SkipEmptyParts);
        for (const QString &w : words) {
            bool found = false;
            for (const QString &p : parts)
                if (p.startsWith(w)) { found = true; break; }
            if (!found)
                return false;
        }
        return true;
    };
    QHash<QString, QVariantMap> found;
    QStringList order;
    for (bool local : {true, false}) {
        QSet<QString> seenWorks;
        for (const QVariantMap &w : works(local)) {
            const QString wk = normalized(w.value(QStringLiteral("title")).toString()) + QLatin1Char('|') + w.value(QStringLiteral("year")).toString();
            if (seenWorks.contains(wk))
                continue;
            seenWorks.insert(wk);
            const auto add = [&](const QString &name, const QString &job, const QString &picture) {
                if (name.isEmpty() || !fits(name))
                    return;
                const QString k = normalized(name);
                QVariantMap p = found.value(k);
                if (p.isEmpty()) {
                    p = {{QStringLiteral("name"), name}, {QStringLiteral("job"), job}, {QStringLiteral("count"), 0}, {QStringLiteral("picture"), QString()}};
                    order << k;
                }
                p.insert(QStringLiteral("count"), p.value(QStringLiteral("count")).toInt() + 1);
                if (p.value(QStringLiteral("picture")).toString().isEmpty() && !picture.isEmpty())
                    p.insert(QStringLiteral("picture"), picture);
                found.insert(k, p);
            };
            for (const QVariant &c : w.value(QStringLiteral("cast")).toList())
                add(c.toMap().value(QStringLiteral("name")).toString(), QStringLiteral("cast"), c.toMap().value(QStringLiteral("picture")).toString());
            for (const QString &n : w.value(QStringLiteral("director")).toStringList())
                add(n, QStringLiteral("director"), QString());
        }
    }
    QVariantList out;
    for (const QString &k : order) {
        QVariantMap p = found.value(k);
        if (p.value(QStringLiteral("picture")).toString().isEmpty())
            p.insert(QStringLiteral("picture"), m_people.value(k).value(QStringLiteral("picture")));
        out.append(p);
    }
    std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("count")).toInt() > b.toMap().value(QStringLiteral("count")).toInt();
    });
    return out.mid(0, 5);
}

QVariantMap Details::personCount(const QString &name) const
{
    const QVariantMap p = person(name);
    return {{QStringLiteral("local"), p.value(QStringLiteral("local")).toList().size()},
            {QStringLiteral("online"), p.value(QStringLiteral("online")).toList().size() + p.value(QStringLiteral("web")).toList().size()}};
}

QVariantMap Details::person(const QString &name) const
{
    const QString who = normalized(name);
    if (who.isEmpty())
        return {};
    QVariantMap out{{QStringLiteral("name"), name}};
    QString picture, job;
    QHash<QString, int> partners;
    QSet<QString> seen;   // normalized title | year
    const auto workKey = [](const QVariantMap &w) {
        return normalized(w.value(QStringLiteral("title")).toString()) + QLatin1Char('|') + w.value(QStringLiteral("year")).toString();
    };
    for (bool local : {true, false}) {
        QVariantList list;
        for (const QVariantMap &w : works(local)) {
            QString role;
            bool in = false;
            for (const QVariant &c : w.value(QStringLiteral("cast")).toList()) {
                const QVariantMap m = c.toMap();
                if (normalized(m.value(QStringLiteral("name")).toString()) == who) {
                    in = true;
                    role = m.value(QStringLiteral("role")).toString();
                    if (picture.isEmpty())
                        picture = m.value(QStringLiteral("picture")).toString();
                    if (job.isEmpty())
                        job = QStringLiteral("cast");
                }
            }
            for (const QString &d : w.value(QStringLiteral("director")).toStringList())
                if (normalized(d) == who) {
                    in = true;
                    if (role.isEmpty())
                        role = tr("Director");
                    if (job.isEmpty())
                        job = QStringLiteral("director");
                }
            if (!in || seen.contains(workKey(w)))
                continue;
            seen.insert(workKey(w));
            QVariantMap item = w;
            item.insert(QStringLiteral("role"), role);
            // who else is in it
            for (const QVariant &c : w.value(QStringLiteral("cast")).toList().mid(0, 8)) {
                const QString n = c.toMap().value(QStringLiteral("name")).toString();
                if (!n.isEmpty() && normalized(n) != who)
                    ++partners[n];
            }
            for (const QString &d : w.value(QStringLiteral("director")).toStringList())
                if (normalized(d) != who)
                    ++partners[d];
            item.remove(QStringLiteral("cast"));
            item.remove(QStringLiteral("director"));
            list.append(item);
        }
        out.insert(local ? QStringLiteral("local") : QStringLiteral("online"), list);
    }
    // the rest of their filmography, from TMDB
    const QVariantMap web = m_people.value(who);
    QVariantList rest;
    for (const QVariant &v : web.value(QStringLiteral("credits")).toList()) {
        QVariantMap c = v.toMap();
        if (seen.contains(normalized(c.value(QStringLiteral("title")).toString()) + QLatin1Char('|') + c.value(QStringLiteral("year")).toString()))
            continue;
        seen.insert(normalized(c.value(QStringLiteral("title")).toString()) + QLatin1Char('|') + c.value(QStringLiteral("year")).toString());
        // (its IMDb id known: its page from the add-ons that know it; else a search)
        const QString imdb = c.value(QStringLiteral("imdb")).toString();
        const bool known = !imdb.isEmpty() && m_addons->knowsMeta(c.value(QStringLiteral("kind")).toString(), imdb);
        c.insert(QStringLiteral("page"), !known ? QStringLiteral("search|") + c.value(QStringLiteral("title")).toString()
                                                        : QStringLiteral("addon|%1|%2|").arg(c.value(QStringLiteral("kind")).toString(), imdb));
        rest.append(c);
    }
    out.insert(QStringLiteral("web"), rest);
    if (picture.isEmpty())
        picture = web.value(QStringLiteral("picture")).toString();
    if (job.isEmpty())
        job = web.value(QStringLiteral("job")).toString();
    out.insert(QStringLiteral("picture"), picture);
    out.insert(QStringLiteral("job"), job);
    QList<QPair<int, QString>> ranked;
    for (auto it = partners.cbegin(); it != partners.cend(); ++it)
        if (it.value() > 1)
            ranked.append({it.value(), it.key()});
    std::sort(ranked.begin(), ranked.end(), [](const auto &a, const auto &b) { return a.first > b.first || (a.first == b.first && a.second < b.second); });
    QVariantList p;
    for (const auto &r : ranked.mid(0, 4))
        p.append(QVariantMap{{QStringLiteral("name"), r.second}, {QStringLiteral("count"), r.first}});
    out.insert(QStringLiteral("partners"), p);
    if (out.value(QStringLiteral("local")).toList().isEmpty() && out.value(QStringLiteral("online")).toList().isEmpty() && rest.isEmpty())
        out.insert(QStringLiteral("empty"), true);
    return out;
}

void Details::lookUpPerson(const QString &name)
{
    const QString who = normalized(name);
    if (who.isEmpty() || m_peopleAsked.contains(who))
        return;
    // without a key of TMDB: Wikidata, open to all (when details from the web are on)
    if (!tmdb()) {
        if (m_settings->webDetails()) {
            m_peopleAsked.insert(who);
            wikidataPerson(name);
        }
        return;
    }
    m_peopleAsked.insert(who);
    const QString url = tmdbUrl(QStringLiteral("/search/person"),
                                {QStringLiteral("query=") + QString::fromLatin1(QUrl::toPercentEncoding(name)), QStringLiteral("include_adult=false")});
    Http::get(url, tmdbHeaders(), this, [this, who, name](int status, const QByteArray &body, const QString &) {
        if (status != 200)
            return;
        // the one of that name (the best known, if several)
        QJsonObject best;
        for (const QJsonValue &v : QJsonDocument::fromJson(body).object().value(QStringLiteral("results")).toArray()) {
            const QJsonObject r = v.toObject();
            if (normalized(r.value(QStringLiteral("name")).toString()) == who
                && (best.isEmpty() || r.value(QStringLiteral("popularity")).toDouble() > best.value(QStringLiteral("popularity")).toDouble()))
                best = r;
        }
        if (best.isEmpty())
            return;
        const QString id = QString::number(best.value(QStringLiteral("id")).toInt());
        const QString path = best.value(QStringLiteral("profile_path")).toString();
        const QString picture = path.isEmpty() ? QString() : Addons::imageUrl(tmdbImages + QStringLiteral("w342") + path);
        const QString job = best.value(QStringLiteral("known_for_department")).toString() == u"Directing" ? QStringLiteral("director") : QStringLiteral("cast");
        Http::get(tmdbUrl(QStringLiteral("/person/") + id + QStringLiteral("/combined_credits"), {}), tmdbHeaders(), this,
                  [this, who, picture, job](int status, const QByteArray &body, const QString &) {
            if (status != 200)
                return;
            const QJsonObject o = QJsonDocument::fromJson(body).object();
            struct C { double pop; QVariantMap m; };
            QList<C> all;
            QSet<QString> seen;
            const auto take = [&](const QJsonArray &list, bool crew) {
                for (const QJsonValue &v : list) {
                    const QJsonObject c = v.toObject();
                    if (crew && c.value(QStringLiteral("job")).toString() != u"Director")
                        continue;
                    const bool movie = c.value(QStringLiteral("media_type")).toString() == u"movie";
                    if (!movie && c.value(QStringLiteral("media_type")).toString() != u"tv")
                        continue;
                    // (talk shows and the like: not their work)
                    if (!movie && c.value(QStringLiteral("episode_count")).toInt() == 1 && c.value(QStringLiteral("character")).toString().contains(QLatin1String("Self")))
                        continue;
                    const QString title = c.value(movie ? QStringLiteral("title") : QStringLiteral("name")).toString();
                    const int year = c.value(movie ? QStringLiteral("release_date") : QStringLiteral("first_air_date")).toString().left(4).toInt();
                    if (title.isEmpty() || seen.contains(title + QString::number(year)))
                        continue;
                    seen.insert(title + QString::number(year));
                    const QString poster = c.value(QStringLiteral("poster_path")).toString();
                    all.append({c.value(QStringLiteral("popularity")).toDouble(), QVariantMap{
                        {QStringLiteral("title"), title}, {QStringLiteral("year"), year},
                        {QStringLiteral("kind"), movie ? QStringLiteral("movie") : QStringLiteral("series")},
                        {QStringLiteral("role"), crew ? tr("Director") : c.value(QStringLiteral("character")).toString().left(40)},
                        {QStringLiteral("poster"), poster.isEmpty() ? QString() : Addons::imageUrl(tmdbImages + QStringLiteral("w342") + poster)}}});
                }
            };
            take(o.value(QStringLiteral("cast")).toArray(), false);
            take(o.value(QStringLiteral("crew")).toArray(), true);
            // the best known first, a few dozen at most
            std::stable_sort(all.begin(), all.end(), [](const C &a, const C &b) { return a.pop > b.pop; });
            QVariantList credits;
            for (const C &c : all.mid(0, 40))
                credits.append(c.m);
            m_people.insert(who, {{QStringLiteral("picture"), picture}, {QStringLiteral("job"), job}, {QStringLiteral("credits"), credits}});
            ++m_revision;
            emit changed();
        });
    });
}

// ---- someone's films and series from Wikidata (no key needed) ----

void Details::wikidataPerson(const QString &name)
{
    const QString who = normalized(name);
    // (a name in quotes in the query: nothing of it can close them)
    QString quoted = name.trimmed();
    quoted.remove(QLatin1Char('"')).remove(QLatin1Char('\\')).remove(QLatin1Char('\n'));
    const QString lang = m_settings->detailsLanguage().left(2).toLower();
    const QString langs = (lang.isEmpty() || lang == u"en" ? QString() : lang + QLatin1Char(',')) + QStringLiteral("en,mul");
    const QString query = QStringLiteral(
        "SELECT ?p ?work ?workLabel ?date ?imdb ?kind ?job ?links ?image WHERE {"
        " VALUES ?name { \"%1\"@en \"%1\"@mul }"
        " ?p rdfs:label ?name ; wdt:P31 wd:Q5 ."
        " OPTIONAL { ?p wdt:P18 ?image }"
        " { ?work wdt:P161 ?p . BIND(\"cast\" AS ?job) } UNION { ?work wdt:P57 ?p . BIND(\"director\" AS ?job) }"
        " VALUES (?type ?kind) { (wd:Q11424 \"movie\") (wd:Q202866 \"movie\") (wd:Q24862 \"movie\") (wd:Q506240 \"movie\")"
        " (wd:Q5398426 \"series\") (wd:Q581714 \"series\") (wd:Q1259759 \"series\") (wd:Q63952888 \"series\") }"
        " ?work wdt:P31 ?type ."
        " OPTIONAL { ?work wdt:P577 ?date }"
        " OPTIONAL { ?work wdt:P345 ?imdb }"
        " ?work wikibase:sitelinks ?links ."
        " SERVICE wikibase:label { bd:serviceParam wikibase:language \"%2\". }"
        "} LIMIT 600").arg(quoted, langs);
    const QString url = QStringLiteral("https://query.wikidata.org/sparql?format=json&query=")
                        + QString::fromLatin1(QUrl::toPercentEncoding(query));
    const QStringList headers{QStringLiteral("User-Agent: ") + userAgent(), QStringLiteral("Accept: application/sparql-results+json")};
    Http::get(url, headers, this, [this, who](int status, const QByteArray &body, const QString &) {
        if (status != 200) {
            m_peopleAsked.remove(who);   // (asked again next time)
            return;
        }
        const QJsonArray rows = QJsonDocument::fromJson(body).object().value(QStringLiteral("results")).toObject()
                                    .value(QStringLiteral("bindings")).toArray();
        const auto val = [](const QJsonObject &r, const char *k) {
            return r.value(QLatin1String(k)).toObject().value(QStringLiteral("value")).toString();
        };
        // several of that name: the one with the most works
        QHash<QString, int> count;
        for (const QJsonValue &v : rows)
            ++count[val(v.toObject(), "p")];
        QString person;
        for (auto it = count.cbegin(); it != count.cend(); ++it)
            if (person.isEmpty() || it.value() > count.value(person))
                person = it.key();
        if (person.isEmpty())
            return;
        struct W { int links; QVariantMap m; };
        QHash<QString, W> works;   // work → the best of its rows
        QString picture;
        int acting = 0, directing = 0;
        for (const QJsonValue &v : rows) {
            const QJsonObject r = v.toObject();
            if (val(r, "p") != person)
                continue;
            if (picture.isEmpty() && !val(r, "image").isEmpty()) {
                const QString file = QUrl(val(r, "image")).path().section(QLatin1Char('/'), -1);
                picture = Addons::imageUrl(QStringLiteral("https://commons.wikimedia.org/wiki/Special:FilePath/") + file
                                           + QStringLiteral("?width=500"));
            }
            const QString work = val(r, "work");
            const QString title = val(r, "workLabel");
            // (no label in any of the languages: its id, of no use)
            if (title.isEmpty() || (title.startsWith(QLatin1Char('Q')) && title.mid(1).toLongLong() > 0))
                continue;
            const bool director = val(r, "job") == u"director";
            (director ? directing : acting) += 1;
            const int year = val(r, "date").left(4).toInt();
            // (not out, nor dated: talk of one, not a work yet)
            if (year <= 0 && !works.contains(work))
                continue;
            auto it = works.find(work);
            if (it == works.end()) {
                QString imdb = val(r, "imdb");
                if (!imdb.startsWith(QLatin1String("tt")))
                    imdb.clear();
                works.insert(work, {val(r, "links").toInt(), QVariantMap{
                    {QStringLiteral("title"), title}, {QStringLiteral("year"), year},
                    {QStringLiteral("kind"), val(r, "kind")},
                    {QStringLiteral("role"), director ? tr("Director") : QString()},
                    {QStringLiteral("imdb"), imdb}, {QStringLiteral("poster"), QString()}}});
            } else {
                // (the first year it came out)
                const int was = it->m.value(QStringLiteral("year")).toInt();
                if (year > 0 && (was == 0 || year < was))
                    it->m.insert(QStringLiteral("year"), year);
                if (director)
                    it->m.insert(QStringLiteral("role"), tr("Director"));
            }
        }
        // the best known first (the Wikipedias that have an article on it), a few dozen at most
        QList<W> all = works.values();
        std::stable_sort(all.begin(), all.end(), [](const W &a, const W &b) { return a.links > b.links; });
        QVariantList credits;
        QSet<QString> seen;
        for (const W &w : std::as_const(all)) {
            const QString key = normalized(w.m.value(QStringLiteral("title")).toString()) + QLatin1Char('|') + w.m.value(QStringLiteral("year")).toString();
            if (seen.contains(key))
                continue;
            seen.insert(key);
            credits.append(w.m);
            if (credits.size() >= 40)
                break;
        }
        m_people.insert(who, {{QStringLiteral("picture"), picture},
                              {QStringLiteral("job"), directing > acting ? QStringLiteral("director") : QStringLiteral("cast")},
                              {QStringLiteral("credits"), credits}});
        ++m_revision;
        emit changed();
        // their posters, from the add-ons that know their IMDb ids
        for (const QVariant &v : std::as_const(credits)) {
            const QVariantMap c = v.toMap();
            const QString imdb = c.value(QStringLiteral("imdb")).toString();
            if (!imdb.isEmpty() && m_addons->knowsMeta(c.value(QStringLiteral("kind")).toString(), imdb))
                m_personPosters.insert(m_addons->meta(c.value(QStringLiteral("kind")).toString(), imdb, QString()), {who, imdb});
        }
    });
}
