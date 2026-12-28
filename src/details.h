// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - details for the library's own films, series and albums from the
// web: a poster, a backdrop, a synopsis, the cast and the episodes' names for
// a video (TMDB with the user's key, or the add-ons' catalogs without one),
// and a cover for an album without one (MusicBrainz and the Cover Art
// Archive). Kept in details.json, asked for once.
#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include "http.h"

class Settings;
class Library;
class Addons;
class TagEditor;

class Details : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int revision READ revision NOTIFY changed FINAL)
    // a TMDB key is set (without one, the add-ons answer)
    Q_PROPERTY(bool tmdb READ tmdb NOTIFY changed FINAL)
    // the key, asked of TMDB: "" (not asked), "checking", "ok", "bad" (it does
    // not take it), "offline" (no answer)
    Q_PROPERTY(QString tmdbState READ tmdbState NOTIFY tmdbStateChanged FINAL)
    Q_PROPERTY(int pending READ pending NOTIFY changed FINAL)
    // album covers looked up: how many came
    Q_PROPERTY(int coversFound READ coversFound NOTIFY changed FINAL)

public:
    Details(Settings *settings, Library *library, Addons *addons, TagEditor *tags, QObject *parent = nullptr);

    int revision() const { return m_revision; }
    bool tmdb() const;
    QString tmdbState() const { return m_tmdbState; }
    Q_INVOKABLE void checkTmdb();
    int pending() const { return m_pending; }
    int coversFound() const { return m_coversFound; }

    // what is known of a film ("movie") or series ("series") of that title
    // (and year, 0 unknown): the same shape as an add-on's details (name,
    // poster, background, description, year, genres, rating, runtime, cast,
    // director, videos). Empty while nothing is known yet: it is looked up,
    // and `revision` changes when it comes. `seasons`: the seasons on disk
    // (a series' episodes are named for them).
    Q_INVOKABLE QVariantMap of(const QString &kind, const QString &title, int year, const QVariantList &seasons = QVariantList());
    // looked up again (another match, a key set since)
    Q_INVOKABLE void refresh(const QString &kind, const QString &title, int year, const QVariantList &seasons = QVariantList());
    Q_INVOKABLE void forget(const QString &kind, const QString &title, int year);
    // one of the episodes known for a series, by number ({} when none)
    Q_INVOKABLE QVariantMap episode(const QString &title, int year, int season, int episode);

    // albums without a cover of their own: look them up (the covers go
    // beside the songs' tags, as a chosen cover does)
    Q_INVOKABLE void fetchCovers();

    // an album of the library: {released, year, type, label, genres,
    // description, descriptionUrl} from MusicBrainz and Wikipedia ({} while
    // it is looked up, or when nothing is known)
    Q_INVOKABLE QVariantMap album(const QString &artist, const QString &title);
    // an artist: {type, area, begin, end, genres, description, descriptionUrl, image}
    Q_INVOKABLE QVariantMap artist(const QString &name);
    // the library's films and shows with every word of `query` in their name
    // or, from the web, their original name, cast, director or genres:
    // [{item (as Library.movies() has it), poster, why ("" for the name, or
    //  "Ana Ruiz" — whom or what it was found by)}]
    Q_INVOKABLE QVariantList findInLibrary(const QString &query) const;

    // ---- people: films by their actors ----
    // the people of the casts known (the library's, and what the add-ons'
    // details told) whose name has every word of `query` at a word's start:
    // [{name, picture, job ("cast" | "director"), count}], the best first
    Q_INVOKABLE QVariantList peopleMatching(const QString &query) const;
    // one person's: {name, picture, job, local: [{title, year, kind, poster,
    // role, page}], online: [the same, and addon], web: [filmography from
    // TMDB, not among the others: the same, page a search], partners:
    // [{name, count}]} ({} for nobody)
    Q_INVOKABLE QVariantMap person(const QString &name) const;
    // how many of theirs: {local, online}
    Q_INVOKABLE QVariantMap personCount(const QString &name) const;
    // their filmography, from TMDB (with a key): `revision` changes when it comes
    Q_INVOKABLE void lookUpPerson(const QString &name);

signals:
    void changed();
    void tmdbStateChanged();

private:
    struct Lookup { QString key; QString kind; QString title; int year = 0; QList<int> seasons; };
    QString keyOf(const QString &kind, const QString &title, int year) const;
    void start(const Lookup &l);
    void finish(const QString &key, const QVariantMap &entry);
    void load();
    void save();
    // TMDB
    QString m_tmdbState;
    int m_tmdbAsked = 0;
    void tmdbSearch(const Lookup &l);
    void tmdbDetails(const Lookup &l, const QString &id);
    QString tmdbUrl(const QString &path, const QStringList &query) const;
    QStringList tmdbHeaders() const;
    // the add-ons
    void addonSearch(const Lookup &l);
    void onSearchReady(int request, const QVariantList &groups, bool done);
    void onMetaReady(int request, const QVariantMap &meta, const QString &error);
    // covers
    void nextCover();
    void coverSearch(const QString &artist, const QString &album, const QStringList &paths);
    void coverFetch(const QString &key, const QString &url, const QStringList &paths, int step);
    // music
    QVariantMap music(const QString &key, const std::function<void()> &lookup);
    void albumLookup(const QString &key, const QString &artist, const QString &title);
    void artistLookup(const QString &key, const QString &name);
    // the Wikipedia article a Wikidata item has (in the details' language,
    // else English): its summary into `entry`, then `done`
    void wikipedia(const QString &wikidataUrl, QVariantMap entry, const QString &key, bool wantImage);
    // MusicBrainz asks for one request a second: they wait their turn
    void mbGet(const QString &url, Http::Done done);
    void nextMb();
    struct MbRequest { QString url; Http::Done done; };
    QList<MbRequest> m_mbQueue;
    QTimer m_mbTimer;
    qint64 m_mbLast = 0;

    Settings *m_settings;
    Library *m_library;
    Addons *m_addons;
    TagEditor *m_tags;
    QHash<QString, QVariantMap> m_entries;   // key → what is known ({"missing": true} when nothing)
    QHash<QString, QVariantMap> m_people;    // normalized name → {picture, job, credits} from TMDB
    QSet<QString> m_peopleAsked;
    QHash<int, QPair<QString, QString>> m_personPosters; // add-on meta request → (normalized name, IMDb id)
    void wikidataPerson(const QString &name);
    // every work known with its people: {title, year, kind, poster, page, addon, cast: [{name, role}], director: [..]}
    QList<QVariantMap> works(bool local) const;
    QSet<QString> m_inFlight;
    QHash<int, Lookup> m_searches;           // add-on search request → lookup
    QHash<int, Lookup> m_metas;              // add-on meta request → lookup
    QList<QVariantMap> m_coverQueue;         // albums to look up (artist, album, paths)
    QSet<QString> m_coversSeen;
    QTimer m_coverTimer;                      // (MusicBrainz: one request a second)
    bool m_coverBusy = false;
    QTimer m_saveTimer;
    int m_revision = 0;
    int m_pending = 0;
    int m_coversFound = 0;
};
