// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "trakt.h"

#include "addons.h"
#include "details.h"
#include "http.h"
#include "library.h"
#include "mpvplayer.h"
#include "settings.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QLoggingCategory>
#include <QRegularExpression>

Q_LOGGING_CATEGORY(lcTrakt, "visiv.trakt")

namespace {
QString folded(const QString &s)
{
    static const QRegularExpression junk(QStringLiteral("[^\\p{L}\\p{N}]+"));
    return s.toLower().replace(junk, QStringLiteral(" ")).simplified();
}
constexpr const char *kRedirect = "urn:ietf:wg:oauth:2.0:oob";
}

Trakt::Trakt(Settings *settings, MpvPlayer *player, Addons *addons, Library *library, Details *details, QObject *parent)
    : QObject(parent), m_settings(settings), m_player(player), m_addons(addons), m_library(library), m_details(details)
{
    m_pollTimer.setSingleShot(true);
    connect(&m_pollTimer, &QTimer::timeout, this, &Trakt::poll);
    for (auto signal : {&Settings::traktClientIdChanged, &Settings::traktClientSecretChanged, &Settings::traktUserChanged,
                        &Settings::traktAccessTokenChanged})
        connect(m_settings, signal, this, &Trakt::changed);

    // marked by hand here: told to Trakt
    connect(m_library, &Library::watchedMarked, this, [this](const QStringList &urls, bool watched) {
        if (!m_applying && connected())
            pushMarks(urls, watched);
    });

    // scrobbling: started, paused, stopped
    connect(m_player, &MpvPlayer::fileLoaded, this, [this] {
        if (!m_playing.isEmpty() && m_said != u"stop")
            scrobble(QStringLiteral("stop"));
        m_playingUrl = m_player->url().toString();
        m_playing = QJsonObject();
        m_said.clear();
        // (an add-on's item is known a moment later)
        QTimer::singleShot(1500, this, [this, url = m_playingUrl] {
            if (url != m_playingUrl || !connected() || !m_settings->traktScrobble())
                return;
            m_playing = itemOf(QUrl(url));
            if (!m_playing.isEmpty() && m_player->playing())
                scrobble(QStringLiteral("start"));
        });
    });
    connect(m_player, &MpvPlayer::timeChanged, this, [this] {
        if (m_player->duration() > 0) {
            m_lastTime = m_player->time();
            m_lastDuration = m_player->duration();
        }
    });
    connect(m_player, &MpvPlayer::pausedChanged, this, [this] {
        if (m_playing.isEmpty() || m_player->idle())
            return;
        scrobble(m_player->paused() ? QStringLiteral("pause") : QStringLiteral("start"));
    });
    connect(m_player, &MpvPlayer::endOfFile, this, [this] {
        if (!m_playing.isEmpty() && m_said != u"stop")
            scrobble(QStringLiteral("stop"));
    });

    // brought from Trakt now and then
    m_syncTimer.setInterval(6 * 3600 * 1000);
    connect(&m_syncTimer, &QTimer::timeout, this, &Trakt::syncNow);
    m_syncTimer.start();
    QTimer::singleShot(20000, this, [this] {
        if (connected() && QDateTime::currentMSecsSinceEpoch() - synced() > 3 * 3600 * 1000)
            syncNow();
    });
}

bool Trakt::configured() const
{
    return !m_settings->traktClientId().trimmed().isEmpty() && !m_settings->traktClientSecret().trimmed().isEmpty();
}

bool Trakt::connected() const
{
    return configured() && !m_settings->traktAccessToken().isEmpty();
}

QString Trakt::user() const
{
    return connected() ? m_settings->traktUser() : QString();
}

double Trakt::synced() const
{
    return m_settings->traktSynced();
}

QString Trakt::base() const
{
    const QString test = qEnvironmentVariable("VISIV_TRAKT_API");
    return test.isEmpty() ? QStringLiteral("https://api.trakt.tv") : test;
}

QStringList Trakt::headers(bool auth) const
{
    QStringList h{QStringLiteral("Content-Type: application/json"), QStringLiteral("trakt-api-version: 2"),
                  QStringLiteral("trakt-api-key: ") + m_settings->traktClientId().trimmed(),
                  QStringLiteral("User-Agent: ") + QCoreApplication::applicationName() + QLatin1Char('/') + QCoreApplication::applicationVersion()};
    if (auth && !m_settings->traktAccessToken().isEmpty())
        h << QStringLiteral("Authorization: Bearer ") + m_settings->traktAccessToken();
    return h;
}

void Trakt::request(const QByteArray &method, const QString &path, const QJsonObject &body,
                    std::function<void(int, const QJsonDocument &)> done, bool auth)
{
    const QByteArray data = method == "GET" ? QByteArray() : QJsonDocument(body).toJson(QJsonDocument::Compact);
    Http::send(method, base() + path, headers(auth), data, this,
               [this, done, path](int status, const QByteArray &answer, const QString &error) {
        if (status == 0 || status >= 500)
            qCWarning(lcTrakt) << path << status << error;
        if (status == 401 && !m_settings->traktAccessToken().isEmpty() && path != u"/oauth/token") {
            // (the session ended there: signed out)
            qCWarning(lcTrakt) << "the session ended";
        }
        if (done)
            done(status, QJsonDocument::fromJson(answer));
    });
}

void Trakt::setStatus(const QString &s)
{
    if (m_status == s)
        return;
    m_status = s;
    emit changed();
}

// ---- signing in: a code typed on trakt.tv ----

void Trakt::connectAccount()
{
    if (!configured())
        return;
    setStatus(QString());
    request("POST", QStringLiteral("/oauth/device/code"), {{QStringLiteral("client_id"), m_settings->traktClientId().trimmed()}},
            [this](int status, const QJsonDocument &doc) {
        const QJsonObject o = doc.object();
        if (status != 200 || o.value(QStringLiteral("device_code")).toString().isEmpty()) {
            setStatus(status == 401 || status == 403 ? tr("Trakt did not accept the Client ID.") : tr("Trakt did not answer."));
            return;
        }
        m_deviceCode = o.value(QStringLiteral("device_code")).toString();
        m_userCode = o.value(QStringLiteral("user_code")).toString();
        m_verifyUrl = o.value(QStringLiteral("verification_url")).toString();
        m_pollUntil = QDateTime::currentMSecsSinceEpoch() + o.value(QStringLiteral("expires_in")).toInt(600) * 1000LL;
        m_pollTimer.setInterval(std::max(1, o.value(QStringLiteral("interval")).toInt(5)) * 1000);
        m_pollTimer.start();
        emit changed();
    }, false);
}

void Trakt::cancelConnect()
{
    m_pollTimer.stop();
    m_deviceCode.clear();
    m_userCode.clear();
    m_verifyUrl.clear();
    emit changed();
}

void Trakt::poll()
{
    if (m_deviceCode.isEmpty())
        return;
    if (QDateTime::currentMSecsSinceEpoch() > m_pollUntil) {
        cancelConnect();
        setStatus(tr("The code expired: connect again."));
        return;
    }
    const QJsonObject body{{QStringLiteral("code"), m_deviceCode},
                           {QStringLiteral("client_id"), m_settings->traktClientId().trimmed()},
                           {QStringLiteral("client_secret"), m_settings->traktClientSecret().trimmed()}};
    request("POST", QStringLiteral("/oauth/device/token"), body, [this](int status, const QJsonDocument &doc) {
        if (m_deviceCode.isEmpty())
            return; // cancelled meanwhile
        const QJsonObject o = doc.object();
        if (status == 200 && !o.value(QStringLiteral("access_token")).toString().isEmpty()) {
            m_settings->setTraktAccessToken(o.value(QStringLiteral("access_token")).toString());
            m_settings->setTraktRefreshToken(o.value(QStringLiteral("refresh_token")).toString());
            m_settings->setTraktExpires(double(o.value(QStringLiteral("created_at")).toInteger(QDateTime::currentSecsSinceEpoch())
                                               + o.value(QStringLiteral("expires_in")).toInteger(7776000)) * 1000.0);
            cancelConnect();
            fetchUser();
            syncNow();
            return;
        }
        if (status == 400 || status == 429) { // waiting for the code; or asked too often
            if (status == 429)
                m_pollTimer.setInterval(m_pollTimer.interval() + 1000);
            m_pollTimer.start();
            return;
        }
        cancelConnect();
        setStatus(status == 418 ? tr("The code was refused on Trakt.")
                  : status == 410 ? tr("The code expired: connect again.")
                  : status == 401 || status == 403 ? tr("Trakt did not accept the Client Secret.")
                                                   : tr("Trakt did not answer."));
    }, false);
}

void Trakt::fetchUser()
{
    request("GET", QStringLiteral("/users/settings"), {}, [this](int status, const QJsonDocument &doc) {
        if (status == 200) {
            const QJsonObject u = doc.object().value(QStringLiteral("user")).toObject();
            QString name = u.value(QStringLiteral("username")).toString();
            if (name.isEmpty())
                name = u.value(QStringLiteral("name")).toString();
            m_settings->setTraktUser(name);
            emit changed();
        }
    });
}

void Trakt::disconnectAccount()
{
    if (!m_settings->traktAccessToken().isEmpty())
        request("POST", QStringLiteral("/oauth/revoke"), {{QStringLiteral("token"), m_settings->traktAccessToken()},
                                                         {QStringLiteral("client_id"), m_settings->traktClientId().trimmed()},
                                                         {QStringLiteral("client_secret"), m_settings->traktClientSecret().trimmed()}},
                {}, false);
    m_settings->setTraktAccessToken(QString());
    m_settings->setTraktRefreshToken(QString());
    m_settings->setTraktUser(QString());
    m_settings->setTraktExpires(0);
    m_playing = QJsonObject();
    setStatus(QString());
    emit changed();
}

void Trakt::refreshIfNeeded(std::function<void()> then)
{
    const double expires = m_settings->traktExpires();
    if (expires <= 0 || expires - QDateTime::currentMSecsSinceEpoch() > 24 * 3600 * 1000.0 || m_settings->traktRefreshToken().isEmpty()) {
        then();
        return;
    }
    const QJsonObject body{{QStringLiteral("refresh_token"), m_settings->traktRefreshToken()},
                           {QStringLiteral("client_id"), m_settings->traktClientId().trimmed()},
                           {QStringLiteral("client_secret"), m_settings->traktClientSecret().trimmed()},
                           {QStringLiteral("redirect_uri"), QLatin1String(kRedirect)},
                           {QStringLiteral("grant_type"), QStringLiteral("refresh_token")}};
    request("POST", QStringLiteral("/oauth/token"), body, [this, then](int status, const QJsonDocument &doc) {
        const QJsonObject o = doc.object();
        if (status == 200 && !o.value(QStringLiteral("access_token")).toString().isEmpty()) {
            m_settings->setTraktAccessToken(o.value(QStringLiteral("access_token")).toString());
            m_settings->setTraktRefreshToken(o.value(QStringLiteral("refresh_token")).toString());
            m_settings->setTraktExpires(double(o.value(QStringLiteral("created_at")).toInteger(QDateTime::currentSecsSinceEpoch())
                                               + o.value(QStringLiteral("expires_in")).toInteger(7776000)) * 1000.0);
        }
        then();
    }, false);
}

// ---- what plays, as Trakt names it ----

QJsonObject Trakt::libraryItem(const QString &url) const
{
    const QVariantMap info = m_library->info(url);
    if (info.isEmpty())
        return {};
    const bool episode = info.value(QStringLiteral("kind")).toString() == u"episode";
    const QString title = episode ? info.value(QStringLiteral("show")).toString() : info.value(QStringLiteral("title")).toString();
    const int year = info.value(QStringLiteral("year")).toInt();
    // films: 40 minutes or more (the library's own rule)
    if (!episode && info.value(QStringLiteral("duration")).toDouble() < 2400)
        return {};
    QJsonObject media{{QStringLiteral("title"), title}};
    if (year > 0)
        media.insert(QStringLiteral("year"), year);
    const QVariantMap d = m_details->of(episode ? QStringLiteral("series") : QStringLiteral("movie"), title, year);
    QJsonObject ids;
    if (!d.value(QStringLiteral("imdb")).toString().isEmpty())
        ids.insert(QStringLiteral("imdb"), d.value(QStringLiteral("imdb")).toString());
    if (d.value(QStringLiteral("tmdbId")).toInt() > 0)
        ids.insert(QStringLiteral("tmdb"), d.value(QStringLiteral("tmdbId")).toInt());
    if (!ids.isEmpty())
        media.insert(QStringLiteral("ids"), ids);
    if (!episode)
        return {{QStringLiteral("movie"), media}};
    return {{QStringLiteral("show"), media},
            {QStringLiteral("episode"), QJsonObject{{QStringLiteral("season"), info.value(QStringLiteral("season")).toInt()},
                                                   {QStringLiteral("number"), info.value(QStringLiteral("episode")).toInt()}}}};
}

QJsonObject Trakt::itemOf(const QUrl &url) const
{
    if (url.isLocalFile())
        return libraryItem(url.toString());
    // an add-on's: by its IMDb id
    const QVariantMap item = m_addons->current();
    const QString videoId = item.value(QStringLiteral("videoId")).toString();
    if (item.isEmpty() || !videoId.startsWith(QLatin1String("tt")))
        return {};
    const QString imdb = videoId.section(QLatin1Char(':'), 0, 0);
    if (item.value(QStringLiteral("type")).toString() == u"movie")
        return {{QStringLiteral("movie"), QJsonObject{{QStringLiteral("title"), item.value(QStringLiteral("name")).toString()},
                                                      {QStringLiteral("ids"), QJsonObject{{QStringLiteral("imdb"), imdb}}}}}};
    if (item.value(QStringLiteral("type")).toString() == u"series" && item.value(QStringLiteral("episode")).toInt() > 0)
        return {{QStringLiteral("show"), QJsonObject{{QStringLiteral("title"), item.value(QStringLiteral("name")).toString()},
                                                     {QStringLiteral("ids"), QJsonObject{{QStringLiteral("imdb"), imdb}}}}},
                {QStringLiteral("episode"), QJsonObject{{QStringLiteral("season"), item.value(QStringLiteral("season")).toInt()},
                                                       {QStringLiteral("number"), item.value(QStringLiteral("episode")).toInt()}}}};
    return {};
}

double Trakt::progressNow() const
{
    const double duration = m_player->duration() > 0 ? m_player->duration() : m_lastDuration;
    const double time = m_player->duration() > 0 ? m_player->time() : m_lastTime;
    return duration > 0 ? std::clamp(time / duration * 100.0, 0.0, 100.0) : 0.0;
}

void Trakt::scrobble(const QString &action)
{
    if (m_playing.isEmpty() || !connected() || !m_settings->traktScrobble() || action == m_said)
        return;
    QJsonObject body = m_playing;
    body.insert(QStringLiteral("progress"), std::round(progressNow() * 100.0) / 100.0);
    m_said = action;
    qCInfo(lcTrakt) << "scrobble" << action << body.value(QStringLiteral("progress")).toDouble();
    refreshIfNeeded([this, action, body] {
        request("POST", QStringLiteral("/scrobble/") + action, body, [](int status, const QJsonDocument &) {
            if (status != 201 && status != 200 && status != 409)
                qCWarning(lcTrakt) << "scrobble answered" << status;
        });
    });
}

// ---- watched, both ways ----

void Trakt::pushMarks(const QStringList &urls, bool watched)
{
    QJsonArray movies, shows;
    QHash<QString, QJsonObject> byShow;
    const QString now = QDateTime::currentDateTimeUtc().toString(Qt::ISODate);
    for (const QString &url : urls) {
        const QJsonObject item = libraryItem(url);
        if (item.contains(QStringLiteral("movie"))) {
            QJsonObject m = item.value(QStringLiteral("movie")).toObject();
            if (watched)
                m.insert(QStringLiteral("watched_at"), now);
            movies.append(m);
        } else if (item.contains(QStringLiteral("show"))) {
            const QJsonObject show = item.value(QStringLiteral("show")).toObject();
            const QJsonObject ep = item.value(QStringLiteral("episode")).toObject();
            const QString key = show.value(QStringLiteral("title")).toString();
            QJsonObject s = byShow.value(key, show);
            QJsonArray seasons = s.value(QStringLiteral("seasons")).toArray();
            QJsonObject episode{{QStringLiteral("number"), ep.value(QStringLiteral("number"))}};
            if (watched)
                episode.insert(QStringLiteral("watched_at"), now);
            bool placed = false;
            for (qsizetype i = 0; i < seasons.size(); ++i) {
                QJsonObject season = seasons.at(i).toObject();
                if (season.value(QStringLiteral("number")) == ep.value(QStringLiteral("season"))) {
                    QJsonArray eps = season.value(QStringLiteral("episodes")).toArray();
                    eps.append(episode);
                    season.insert(QStringLiteral("episodes"), eps);
                    seasons.replace(i, season);
                    placed = true;
                }
            }
            if (!placed)
                seasons.append(QJsonObject{{QStringLiteral("number"), ep.value(QStringLiteral("season"))},
                                           {QStringLiteral("episodes"), QJsonArray{episode}}});
            s.insert(QStringLiteral("seasons"), seasons);
            byShow.insert(key, s);
        }
    }
    for (const QJsonObject &s : std::as_const(byShow))
        shows.append(s);
    if (movies.isEmpty() && shows.isEmpty())
        return;
    const QJsonObject body{{QStringLiteral("movies"), movies}, {QStringLiteral("shows"), shows}};
    refreshIfNeeded([this, body, watched] {
        request("POST", watched ? QStringLiteral("/sync/history") : QStringLiteral("/sync/history/remove"), body,
                [](int status, const QJsonDocument &) {
            if (status != 201 && status != 200)
                qCWarning(lcTrakt) << "history answered" << status;
        });
    });
}

void Trakt::syncNow()
{
    if (!connected() || m_syncing > 0)
        return;
    m_syncing = 2;
    setStatus(QString());
    emit changed();
    auto movies = std::make_shared<QJsonArray>();
    auto shows = std::make_shared<QJsonArray>();
    auto failed = std::make_shared<bool>(false);
    const auto doneOne = [this, movies, shows, failed] {
        if (--m_syncing > 0)
            return;
        if (*failed) {
            setStatus(tr("Trakt did not answer."));
        } else {
            applyWatched(*movies, *shows);
            m_settings->setTraktSynced(double(QDateTime::currentMSecsSinceEpoch()));
        }
        emit changed();
    };
    refreshIfNeeded([this, movies, shows, failed, doneOne] {
        request("GET", QStringLiteral("/sync/watched/movies"), {}, [movies, failed, doneOne, this](int status, const QJsonDocument &doc) {
            if (status == 200)
                *movies = doc.array();
            else
                *failed = true;
            if (status == 401)
                setStatus(tr("Trakt asks to connect again."));
            doneOne();
        });
        request("GET", QStringLiteral("/sync/watched/shows"), {}, [shows, failed, doneOne](int status, const QJsonDocument &doc) {
            if (status == 200)
                *shows = doc.array();
            else
                *failed = true;
            doneOne();
        });
    });
}

void Trakt::applyWatched(const QJsonArray &movies, const QJsonArray &shows)
{
    // what Trakt knows, by id and by name
    QSet<QString> movieIds, movieNames;
    for (const QJsonValue &v : movies) {
        const QJsonObject m = v.toObject().value(QStringLiteral("movie")).toObject();
        const QJsonObject ids = m.value(QStringLiteral("ids")).toObject();
        if (!ids.value(QStringLiteral("imdb")).toString().isEmpty())
            movieIds << QStringLiteral("imdb:") + ids.value(QStringLiteral("imdb")).toString();
        if (ids.value(QStringLiteral("tmdb")).toInt() > 0)
            movieIds << QStringLiteral("tmdb:") + QString::number(ids.value(QStringLiteral("tmdb")).toInt());
        movieNames << folded(m.value(QStringLiteral("title")).toString()) + QLatin1Char('|') + QString::number(m.value(QStringLiteral("year")).toInt());
    }
    struct Show { QSet<QString> episodes; };
    QHash<QString, Show> byId, byName;
    for (const QJsonValue &v : shows) {
        const QJsonObject o = v.toObject();
        const QJsonObject s = o.value(QStringLiteral("show")).toObject();
        Show show;
        for (const QJsonValue &se : o.value(QStringLiteral("seasons")).toArray()) {
            const int season = se.toObject().value(QStringLiteral("number")).toInt();
            for (const QJsonValue &ep : se.toObject().value(QStringLiteral("episodes")).toArray())
                show.episodes << QStringLiteral("%1x%2").arg(season).arg(ep.toObject().value(QStringLiteral("number")).toInt());
        }
        const QJsonObject ids = s.value(QStringLiteral("ids")).toObject();
        if (!ids.value(QStringLiteral("imdb")).toString().isEmpty())
            byId.insert(QStringLiteral("imdb:") + ids.value(QStringLiteral("imdb")).toString(), show);
        if (ids.value(QStringLiteral("tmdb")).toInt() > 0)
            byId.insert(QStringLiteral("tmdb:") + QString::number(ids.value(QStringLiteral("tmdb")).toInt()), show);
        byName.insert(folded(s.value(QStringLiteral("title")).toString()), show);
    }

    QVariantList mark;
    for (const QVariant &v : m_library->movies()) {
        const QVariantMap m = v.toMap();
        const bool isShow = m.value(QStringLiteral("kind")).toString() == u"show";
        const QString title = m.value(QStringLiteral("title")).toString();
        const int year = m.value(QStringLiteral("year")).toInt();
        const QVariantMap d = m_details->of(isShow ? QStringLiteral("series") : QStringLiteral("movie"), title, year);
        const QString imdb = d.value(QStringLiteral("imdb")).toString();
        const int tmdb = d.value(QStringLiteral("tmdbId")).toInt();
        if (!isShow) {
            const bool seen = (!imdb.isEmpty() && movieIds.contains(QStringLiteral("imdb:") + imdb))
                              || (tmdb > 0 && movieIds.contains(QStringLiteral("tmdb:") + QString::number(tmdb)))
                              || movieNames.contains(folded(title) + QLatin1Char('|') + QString::number(year));
            const QString url = m.value(QStringLiteral("url")).toString();
            if (seen && !m_library->isWatched(url))
                mark << url;
            continue;
        }
        const Show *show = nullptr;
        if (!imdb.isEmpty() && byId.contains(QStringLiteral("imdb:") + imdb))
            show = &byId[QStringLiteral("imdb:") + imdb];
        else if (tmdb > 0 && byId.contains(QStringLiteral("tmdb:") + QString::number(tmdb)))
            show = &byId[QStringLiteral("tmdb:") + QString::number(tmdb)];
        else if (byName.contains(folded(title)))
            show = &byName[folded(title)];
        if (!show)
            continue;
        for (const QVariant &sv : m_library->show(m.value(QStringLiteral("show")).toString()).value(QStringLiteral("seasons")).toList())
            for (const QVariant &ev : sv.toMap().value(QStringLiteral("episodes")).toList()) {
                const QVariantMap e = ev.toMap();
                const QString key = QStringLiteral("%1x%2").arg(e.value(QStringLiteral("season")).toInt()).arg(e.value(QStringLiteral("episode")).toInt());
                const QString url = e.value(QStringLiteral("url")).toString();
                if (show->episodes.contains(key) && !m_library->isWatched(url))
                    mark << url;
            }
    }
    m_marked = int(mark.size());
    if (!mark.isEmpty()) {
        m_applying = true;
        m_library->setWatchedAll(mark, true);
        m_applying = false;
    }
    qCInfo(lcTrakt) << "synced:" << movies.size() << "films," << shows.size() << "shows on Trakt;" << m_marked << "marked here";
}
