// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Add-ons: web services that answer, in JSON, with catalogs of films and
// series, their details and episodes, and links to play them. The app asks
// them and draws everything itself; nothing of theirs runs here.
//
//   <base>/manifest.json                      what it offers
//   <base>/catalog/<type>/<id>[/<extra>].json  { metas: [...] }   extra: search=…&genre=…&skip=…
//   <base>/meta/<type>/<id>.json               { meta: {..., videos: [...]} }
//   <base>/stream/<type>/<video id>.json       { streams: [...] }
#pragma once

#include <QHash>
#include <QSet>
#include <QJsonObject>
#include <QObject>
#include <QRegularExpression>

#include <functional>
#include <QQuickAsyncImageProvider>
#include <QThreadPool>
#include <QTimer>
#include <QVariantMap>

#include "http.h"

class MpvPlayer;
class Hosts;
class Settings;
class TorrentEngine;

class Addons : public QObject
{
    Q_OBJECT
    // [{url, id, name, description, logo, version, types, enabled, configurable}]
    Q_PROPERTY(QVariantList installed READ installed NOTIFY changed FINAL)
    // NSFW add-ons (their manifest says adult, or the user marked them):
    // out of Discover, Home and search unless shown (this session only)
    Q_PROPERTY(bool showNsfw READ showNsfw WRITE setShowNsfw NOTIFY nsfwChanged FINAL)
    Q_PROPERTY(bool hasNsfw READ hasNsfw NOTIFY nsfwChanged FINAL)
    Q_PROPERTY(QStringList nsfwHidden READ nsfwHidden NOTIFY nsfwChanged FINAL)
    // the catalogs of the enabled add-ons: [{key, addon, addonUrl, type, id, name, genres,
    //  requiredGenre, browsable, searchable, pageable (more pages with "skip"),
    //  genreCustom (one can write one), sorts [{value, title}], sortDefault,
    //  filters [{name, title, options [{value, title}], custom, limit}], years (asked for them: "2026", "2010-2019", "-1949")}]
    Q_PROPERTY(QVariantList catalogs READ catalogs NOTIFY changed FINAL)
    Q_PROPERTY(bool canSearch READ canSearch NOTIFY changed FINAL)
    // the add-ons that give pages to read (manga, comics): [{url, name, logo, description}]
    Q_PROPERTY(QVariantList readingSources READ readingSources NOTIFY changed FINAL)
    // the add-ons kept as tabs of Video (in their order): installed() entries
    Q_PROPERTY(QVariantList tabs READ tabs NOTIFY changed FINAL)
    Q_PROPERTY(bool installing READ installing NOTIFY installingChanged FINAL)
    // the sample add-on inside the app (Free Classics: public-domain films and
    // Blender's open movies), and whether it is added
    Q_PROPERTY(QString sampleUrl READ sampleUrl CONSTANT FINAL)
    Q_PROPERTY(bool sampleInstalled READ sampleInstalled NOTIFY changed FINAL)
    // started and not finished, latest first: [{videoId, metaId, type, name, poster, background,
    //  season, episode, episodeTitle, position, duration, progress}]
    // over a video: how far it goes is kept, and told to the lists once back
    Q_PROPERTY(bool held READ held WRITE setHeld NOTIFY heldChanged FINAL)
    Q_PROPERTY(QVariantList continueWatching READ continueWatching NOTIFY progressChanged FINAL)
    // the series being watched that have something new or coming: [{metaId,
    //  type, addonUrl, name, poster, background, toWatch (episodes out after
    //  the furthest one seen), next {videoId, season, episode, title,
    //  released, thumbnail, fresh (out in the last two weeks)}, upcoming
    //  {season, episode, title, released}}], what is new first
    Q_PROPERTY(QVariantList seriesUpdates READ seriesUpdates NOTIFY seriesChanged FINAL)
    // the calendar: the followed series' episodes out lately or coming (about
    //  three months either way), by day: [{metaId, addonUrl, name, poster,
    //  background, videoId, season, episode, title, released ("yyyy-MM-dd"),
    //  thumbnail, watched, progress, quiet (no notes for its series)}]
    Q_PROPERTY(QVariantList calendar READ calendar NOTIFY calendarChanged FINAL)
    // the series followed: [{metaId, addonUrl, name, poster, background,
    //  quiet, next ("yyyy-MM-dd" of its next episode; "" none announced)}],
    //  the soonest first
    Q_PROPERTY(int groups READ groupsRevision NOTIFY groupsChanged FINAL) // counts up as the same series under two names are told
    Q_PROPERTY(QVariantList following READ following NOTIFY calendarChanged FINAL)
    // the picture of what opens or plays from an add-on (its background, or
    //  its poster; "" for anything else)
    Q_PROPERTY(QString playingArt READ playingArt NOTIFY currentChanged FINAL)
    // the episode after the one playing (an add-on's series): {videoId, season,
    //  episode, title, thumbnail, name} or {} (none, or not out yet)
    Q_PROPERTY(QVariantMap nextEpisode READ nextEpisode NOTIFY currentChanged FINAL)
    // the item playing (or about to), and whether it is still what plays
    Q_PROPERTY(QVariantMap current READ current NOTIFY currentChanged FINAL)
    Q_PROPERTY(QVariantMap currentStream READ currentStream NOTIFY currentChanged FINAL)
    Q_PROPERTY(bool itemPlaying READ itemPlaying NOTIFY currentChanged FINAL)
    // the next episode is on its way: the player stays while it opens
    Q_PROPERTY(bool continuing READ continuing NOTIFY continuingChanged FINAL)

public:
    // the films' and series' details fetched this session (their cast among them)
    QList<QVariantMap> knownDetails() const { return m_metaCache.values(); }
    Addons(Settings *settings, MpvPlayer *player, TorrentEngine *torrents, QObject *parent = nullptr);
    ~Addons() override;

    QVariantList installed() const;
    QVariantList catalogs() const;
    bool canSearch() const;
    bool showNsfw() const { return m_showNsfw; }
    void setShowNsfw(bool on);
    bool hasNsfw() const;
    QStringList nsfwHidden() const;
    bool isNsfw(const QString &url) const;
    // marked NSFW by the user (or not)
    Q_INVOKABLE void setNsfw(const QString &url, bool on);
    // an add-on that is on gives the page of such an id
    bool knowsMeta(const QString &type, const QString &id) const;
    QVariantList tabs() const;
    bool installing() const { return m_installing > 0; }
    QVariantList continueWatching() const;
    bool held() const { return m_held; }
    void setHeld(bool on);
    QVariantList seriesUpdates() const { return m_series; }
    QVariantList calendar() const;
    QVariantList oneOfEach(const QVariantList &days) const;
    QVariantList following() const;
    // a series' new episodes without notes (or with them again)
    Q_INVOKABLE void setQuiet(const QString &metaId, bool quiet);
    bool isQuiet(const QString &metaId) const { return m_quiet.contains(metaId); }
    QString playingArt() const;
    // the picture of what an add-on played at `url` (its backdrop, or poster)
    Q_INVOKABLE QString artFor(const QString &url) const;
    QVariantMap nextEpisode() const;
    bool continuing() const { return m_continuing; }

    // the manifest's address (or the add-on's page, or its app link)
    Q_INVOKABLE void install(const QString &address);
    QString sampleUrl() const;
    bool sampleInstalled() const;
    Q_INVOKABLE void remove(const QString &url);
    Q_INVOKABLE void setEnabled(const QString &url, bool enabled);
    Q_INVOKABLE void move(int from, int to);
    // the whole market at once: [{url, stall}] in their order (Discover's, and
    // the one they are asked in). `stall`: "" by what it gives
    Q_INVOKABLE void arrange(const QVariantList &places);
    // the order of one's catalogs in Discover (their keys); a new one goes last
    Q_INVOKABLE void setShelfOrder(const QString &url, const QStringList &keys);
    // a set of add-ons in a file, to take elsewhere (another computer, ARIS
    // ↔ VISIV): every one with its address (keys and all), name, on or off,
    // order, tab, and its manifest (it comes back at once, even offline).
    // Each asks where (a file dialog) and answers in words ("" when cancelled).
    // (onlyEnabled: the ones turned on, not the ones turned off)
    Q_INVOKABLE QString exportSet(bool onlyEnabled = false);
    // what is not here yet is added, in the file's order; what is here stays.
    // Also a list of addresses, one a line, or Stremio's add-on collection.
    Q_INVOKABLE QString importSet();
    // its catalogs as a tab of Video (it keeps a color of its own)
    Q_INVOKABLE void setTab(const QString &url, bool on);
    // the add-on's own settings page (configurable ones)
    Q_INVOKABLE QString configureUrl(const QString &url) const;

    // answers come with the request number these return
    Q_INVOKABLE int catalog(const QString &key, const QVariantMap &extra = QVariantMap());
    // the same as it was the last time, from this computer: shown at once,
    // until catalog() answers (nothing, the first time)
    Q_INVOKABLE QVariantList kept(const QString &key, const QVariantMap &extra = QVariantMap()) const;
    // (which: "" every catalog that searches, "reading" only manga and
    // comics', "watching" all but theirs)
    Q_INVOKABLE int search(const QString &query, const QString &which = QString());
    // "Newest": the first page of every catalog one can browse (of one add-on,
    // or of all), together, newest first (catalogReady, again as each answers)
    // (progress false: only latestFinished, at the end; the look for what is
    // new asks so, and Discover's rows don't hear its answers)
    Q_INVOKABLE int latest(const QString &addonUrl = QString(), bool progress = true);
    Q_INVOKABLE int meta(const QString &type, const QString &id, const QString &addonUrl = QString());
    // the pages of a chapter of a work to read: pagesReady(request, {pages:
    // [{url, headers}], layout ("paged" | "strip" | ""), direction ("rtl" |
    // "ltr" | ""), addonUrl}, error)
    Q_INVOKABLE int pages(const QString &type, const QString &chapterId, const QString &addonUrl = QString());
    // the address of a work, a chapter, a film… on a website, pasted: the add-ons
    // that say they open such ones ([{name, url}]: their manifest's `links`, no
    // one asked), and opening it with the first that knows it (`addonUrl`: that
    // one). linkReady(request, {type, id, chapter, page, addonUrl}, error)
    Q_INVOKABLE QVariantList linkAddons(const QString &link) const;
    Q_INVOKABLE int openLink(const QString &link, const QString &addonUrl = QString());
    // "https://*.example.org/title/*" (not valid: not one of these)
    static QRegularExpression linkPattern(const QString &pattern);
    QVariantList readingSources() const;
    // manga and comics: read, not played (Leer, not Video)
    static bool isReadingType(const QString &type);
    Q_INVOKABLE bool reading(const QString &type) const { return isReadingType(type); }
    Q_INVOKABLE int streams(const QString &type, const QString &videoId);
    // subtitles for a film or an episode (an IMDb id, "tt…:season:episode"
    // for an episode); extra: videoHash, videoSize, filename. Answers in
    // subtitlesReady: [{url, lang, addon, id}]
    int subtitles(const QString &type, const QString &videoId, const QVariantMap &extra);
    bool canFindSubtitles(const QString &type, const QString &videoId) const;
    // the item playing (or about to): {type, id, videoId, name, season, episode…}, and its link
    QVariantMap current() const { return m_current; }
    QVariantMap currentStream() const { return m_playing; }
    // what plays is the current item (not something else since)
    bool itemPlaying() const { return m_active; }
    void setHosts(Hosts *hosts) { m_hosts = hosts; }

    // item: {type, id (the film or series), videoId (the film, or the episode),
    //        name, title (shown while playing), poster, background, season,
    //        episode, episodeTitle, start (seconds)}
    Q_INVOKABLE void play(const QVariantMap &stream, const QVariantMap &item);
    // looks for links and plays the best one (Settings: what "best" means)
    Q_INVOKABLE void playBest(const QVariantMap &item);
    Q_INVOKABLE void forget(const QString &videoId);
    // what played from `url`, out of the record (taken out of Recents): its
    // progress gone, so it leaves Continue Watching; a series whose latest
    // episode it was stops being followed (it comes back when one plays again)
    Q_INVOKABLE void forgetPlayed(const QString &url);
    // seen, or not (by hand): seen, as if played to the end; not, back to its start
    // (the series stays among yours)
    Q_INVOKABLE void setWatched(const QVariantMap &item, bool watched);
    // several at once (a season): items as for setWatched
    Q_INVOKABLE void setWatchedAll(const QVariantList &items, bool watched);
    // {position, duration, progress, watched} of a film or an episode
    Q_INVOKABLE QVariantMap progressOf(const QString &videoId) const;
    // what played from `url` last ({type, metaId, addonUrl, …}), or empty
    Q_INVOKABLE QVariantMap playedFrom(const QString &url) const;
    // a series no longer followed (until one of its episodes plays again)
    Q_INVOKABLE void unfollow(const QString &metaId);
    // the same series followed from several add-ons: what tells them (equal
    // for the same one), and saying so (or not) by hand
    Q_INVOKABLE QString seriesGroup(const QString &metaId, const QString &name) const;
    Q_INVOKABLE void sameSeries(const QString &one, const QString &other);
    Q_INVOKABLE void splitSeries(const QString &metaId);
    QVariantList followedNames() const;             // [{metaId, name, year}]
    void setWebIds(const QVariantMap &ids);         // metaId → what the web says it is (Details)
    void groupSeries();
    int groupsRevision() const { return m_groupsRevision; }
    // still followed (not stopped from Home: an episode of it left halfway is
    // not brought back either)
    Q_INVOKABLE bool isFollowed(const QString &metaId) const { return !m_unfollowed.contains(metaId); }
    // the followed series asked again now (it also happens every few hours)
    Q_INVOKABLE void checkSeries();
    // one add-on asked again what it offers (ARIS's own: its settings or its
    // script changed), what it answered kept so far forgotten
    void refresh(const QString &url);
    // the next episode's links, looked for ahead (near the end of this one)
    Q_INVOKABLE void prepareNextEpisode();
    // it plays now: a link like this one's (same "binge group", or the same
    // add-on and picture), or the best
    Q_INVOKABLE void playNextEpisode();
    // not on its own at the end of this one (the countdown was dismissed)
    Q_INVOKABLE void holdNextEpisode();
    // a film or an episode into the queue, by its best link that plays
    // directly (a torrent opens when it is played, not from the queue)
    Q_INVOKABLE void queueBest(const QVariantMap &item, bool next);

    // "image://addonimg/<encoded url>": their posters, fetched and kept here
    // (asked from the pages too: Studio's posters)
    Q_INVOKABLE static QString imageUrl(const QString &url);

    // a film or an episode downloaded to watch offline (Downloads): its file
    // plays instead of a link, with no add-on asked
    void setOffline(std::function<QString(const QString &)> lookup) { m_offline = std::move(lookup); }

    // for the box office and Studio (ARIS Estrenos): an add-on's address
    // without /manifest.json, its manifest, the add-on with this id ("" none)
    QString baseOf(const QString &url) const;
    QJsonObject manifestOf(const QString &url) const;
    QString urlOfId(const QString &id) const;
    // the address an add-on would have (a link's, a typed one's)
    static QString manifestAddress(const QString &address) { return normalize(address); }

signals:
    void groupsChanged();
    void changed();
    void nsfwChanged();
    void installingChanged();
    void progressChanged();
    void heldChanged();
    void seriesChanged();
    void calendarChanged();
    void currentChanged();
    void continuingChanged();
    // queueBest: it waits in the queue now
    void queued(const QString &title, bool next);
    void installed(const QString &name);
    // taken out of the list (what it kept of its own goes with it)
    void removed(const QString &url);
    // it lives at a new address now (its manifest said so, with the same id)
    void moved(const QString &from, const QString &to);
    // `configureUrl`: it must be set up on its page first
    void installFailed(const QString &error, const QString &configureUrl);
    void catalogReady(int request, const QVariantList &items, const QString &error);
    // Newest (latest()) has every answer: all of it, once
    void latestFinished(int request, const QVariantList &items);
    void searchReady(int request, const QVariantList &groups, bool done);
    void metaReady(int request, const QVariantMap &meta, const QString &error);
    void pagesReady(int request, const QVariantMap &pages, const QString &error);
    void linkReady(int request, const QVariantMap &item, const QString &error);
    void streamsReady(int request, const QVariantList &streams, bool done);
    void subtitlesReady(int request, const QVariantList &subtitles, bool done);
    // the add-ons that did not answer, and why ("Name: why")
    void streamsFailed(int request, const QStringList &errors);
    // playBest: looking, and what came of it
    void looking(const QString &title);
    void playFailed(const QString &error);
    // the link chosen did not open; the next best one is on its way
    void retrying();
    // a video on a website (YouTube, another), and yt-dlp not here: offered
    // (the link, and what it was for, to play once it is)
    void helperWanted(const QVariantMap &stream, const QVariantMap &item);

private:
    bool m_held = false, m_heldNews = false;
    // the lists, worked out once for all who ask at the same moment (Home
    // reads each a dozen times over as it is told of a change)
    QVariantList continueWatchingNow() const;
    QVariantList calendarNow() const;
    QVariantList followingNow() const;
    mutable QHash<int, QVariantList> m_lists;
    QVariantList once(int which, QVariantList (Addons::*work)() const) const;
    // one item's mark, unsaved: whether anything changed
    bool markWatched(const QVariantMap &item, bool watched);
    // a catalog page, from the cache while it is fresh
    void catalogGet(const QString &url, const Http::Done &done);
    struct CachedPage { qint64 at = 0; QByteArray body; };
    QHash<QString, CachedPage> m_catalogCache;
    static QString keptFile(const QString &addonUrl, const QString &url);
    QVariantList catalogItems(const QByteArray &body, const QString &addonUrl, QString *why) const;
    struct Addon
    {
        QString url;  // …/manifest.json
        QString base; // the url without /manifest.json
        QJsonObject manifest;
        bool enabled = true;
        bool tab = false;   // a tab of Video
        int tabColor = -1;  // its color (Theme.tabPalette)
        QString stall;      // where it is in Add-ons ("" by what it gives)
        QStringList shelves; // its catalogs' order ("type|id"), by hand
    };
    struct StreamQuery
    {
        int pending = 0;
        QVariantList streams;
        QStringList errors;
    };
    struct SearchQuery
    {
        int pending = 0;
        QVariantList groups;
    };
    struct LatestQuery
    {
        struct Entry { QVariantMap item; qint64 when; int rank; int shelf; };
        int pending = 0;
        int pages = 3;
        bool progress = true;
        qint64 lastEmit = 0;
        QList<Entry> entries;
        QHash<QString, int> seen; // type|id: its entry
        QStringList errors;
    };
    struct Best
    {
        QVariantMap item;
        bool done = false;
    };

    void load();
    // catalog pages asked a few at a time (an add-on with a hundred catalogs
    // asked all at once stalled everything)
    struct CatalogAsk { QString url; Http::Done done; };
    QList<CatalogAsk> m_catalogQueue;
    int m_catalogInFlight = 0;
    void pumpCatalogs();
    mutable QVariantList m_catalogsCache;
    mutable bool m_catalogsValid = false;
    // the list changed: the catalogs made again, then said
    void changedNow();
    void save() const;
    void refreshManifests();
    static QString normalize(const QString &address);
    static QString validate(const QJsonObject &manifest);
    static bool supports(const QJsonObject &manifest, const QString &resource, const QString &type, const QString &id);
    QString resourceUrl(const Addon &addon, const QString &resource, const QString &type, const QString &id,
                        const QVariantMap &extra = QVariantMap()) const;
    const Addon *addonByUrl(const QString &url) const;
    static QVariantMap preview(const QJsonObject &meta, const QString &addonUrl);
    static QVariantMap detail(const QJsonObject &meta, const QString &addonUrl);
    QVariantMap stream(const QJsonObject &s, const Addon &addon, int order) const;
    double score(const QVariantMap &stream) const;
    // what may play without asking (not the browser's; a website's only with yt-dlp)
    bool autoPlayable(const QVariantMap &stream) const;
    // a MEGA link that did not open: the next one, or why
    void megaFailed(const QString &error);
    void streamsForBest(int request, const QVariantList &list, bool done);
    void latestPage(int request, const QVariantMap &catalog, int order, int skip, int page);
    void finishBest(int request);
    void start(const QVariantMap &stream, const QVariantMap &item);
    void linkFailed(const QString &path, const QString &error);
    // the player's queue: an episode of the torrent playing (its name, its still)
    QVariantMap queueInfo(const QString &filename) const;
    // the add-on's episode a file of the torrent playing is ({} not known)
    QVariantMap episodeFor(const QString &filename) const;

    // what plays, for "continue watching"
    void loadProgress();
    void saveProgress() const;
    // the series followed: the latest progress of each, latest first
    QList<QVariantMap> followedSeries() const;
    void computeSeries();
    void loadSeries();
    void saveSeries() const;
    void checkCurrent();
    void noteTime();

    Settings *m_settings;
    bool m_showNsfw = false;
    Hosts *m_hosts = nullptr;
    MpvPlayer *m_player;
    TorrentEngine *m_torrents;
    std::function<QString(const QString &)> m_offline;
    // its downloaded file, as a link (none: empty)
    QVariantMap offlineStream(const QString &videoId) const;
    QList<Addon> m_addons;
    int m_installing = 0;
    int m_next = 1;
    QHash<int, StreamQuery> m_streamQueries;
    QHash<int, SearchQuery> m_searches;
    QHash<int, LatestQuery> m_latest;
    QHash<int, Best> m_best;

    QVariantMap m_current;      // the item playing (or about to)
    QVariantMap m_playing;      // its link
    QVariantList m_fallbacks;   // playBest: the next best links, if it does not open
    int m_serial = 0;           // which start a late answer belongs to
    QString m_expectUrl;        // its link, or
    QString m_expectHash;       // its torrent and
    int m_expectFile = -1;      // file
    bool m_active = false;
    double m_pendingStart = 0;  // a torrent: where to go once it plays
    QHash<QString, QVariantMap> m_progress;
    QHash<QString, QVariantMap> m_metaCache; // details by id, as last fetched
    QVariantList m_series;      // seriesUpdates
    QSet<QString> m_unfollowed;
    QStringList groupMembers(const QString &metaId) const;
    QJsonObject sameJson() const;
    QHash<QString, QString> m_groups;   // metaId → its group
    QHash<QString, QString> m_webIds;
    int m_groupsRevision = 0;
    QHash<QString, QString> m_same;     // said to be the same (by hand)
    QSet<QString> m_apart;              // said not to be
    QVariantList m_calendar;    // calendar, without what was seen
    QSet<QString> m_quiet;      // series without notes
    QTimer m_calendarLater;     // something seen: the calendar shortly
    qint64 m_seriesChecked = 0; // when the series were last asked again
    bool m_checkingSeries = false;
    QTimer m_seriesTimer;       // every few hours
    QTimer m_seriesLater;       // progress changed: computed again shortly
    QVariantMap m_torrentItem;  // the item whose torrent plays (its other
    QString m_torrentHash;      // files are its other episodes)
    QTimer m_saveTimer;
    // the next episode: its links looked for ahead
    QString m_nextFor;          // its video id
    QVariantList m_nextStreams;
    bool m_nextDone = false;
    bool m_nextWanted = false;  // asked to play while its links still come
    QString m_heldFor;          // not played on its own after this video id
    bool m_continuing = false;
    // what waits in the player's queue: its link → {item, stream}
    QHash<QString, QVariantMap> m_queued;
    void setContinuing(bool on);
    void startNext(const QVariantMap &item, const QVariantList &streams);
};

// the add-ons' pictures (posters, backgrounds, logos): through the app's own
// web access (the Qt on Windows has none for images), kept on disk
class AddonImageProvider : public QQuickAsyncImageProvider
{
public:
    AddonImageProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};

// a picture from the web (JPEG, PNG, WebP…), at most `requested` wide
QImage decodeAddonImage(const QByteArray &data, const QSize &requested);
