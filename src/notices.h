// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// VISIV - what there is to see: a new episode of a series you follow (or one
// coming tomorrow), films and episodes new in your folders, what is new this
// week in your add-ons, a new version. Shown under the bell (VISIV) or as
// notes (ARIS); a banner says the ones that come while the app is open.
#pragma once

#include <QHash>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class Settings;
class Library;
class Addons;
class Updater;

class Notices : public QObject
{
    Q_OBJECT
    // newest first: {id, kind (episode, soon, library, addon, version),
    // title, detail, time (ms), unseen, and what opens it: item (an
    // episode to play), page, addonUrl, url, year}
    Q_PROPERTY(QVariantList items READ items NOTIFY changed FINAL)
    Q_PROPERTY(int unseen READ unseen NOTIFY changed FINAL)
    // what came out this week in the add-ons' catalogs (newest first), and
    // how many of those Discover has not shown yet (in all, by add-on url)
    Q_PROPERTY(QVariantList newThisWeek READ newThisWeek NOTIFY changed FINAL)
    Q_PROPERTY(int discoverNew READ discoverNew NOTIFY changed FINAL)
    Q_PROPERTY(QVariantMap addonNew READ addonNew NOTIFY changed FINAL)

public:
    Notices(Settings *settings, Library *library, Addons *addons, Updater *updater, QObject *parent = nullptr);

    QVariantList items() const { return m_items; }
    int unseen() const { return m_unseen; }
    QVariantList newThisWeek() const { return m_newThisWeek; }
    int discoverNew() const { return m_discoverNew; }
    QVariantMap addonNew() const { return m_addonNew; }

    Q_INVOKABLE void markAllSeen();
    Q_INVOKABLE void markSeen(const QString &id);
    // put away: off the list
    Q_INVOKABLE void dismiss(const QString &id);
    Q_INVOKABLE void dismissAll();
    // Discover was looked at (of one add-on, or all): what is new there is seen
    Q_INVOKABLE void sawDiscover(const QString &addonUrl = QString());
    // the catalogs asked again
    Q_INVOKABLE void checkAddons();

signals:
    void changed();
    // one came while the app is open (the banner)
    void arrived(const QVariantMap &notice);

private:
    void rebuild();
    void load();
    void save() const;
    qint64 firstSeen(const QString &id);

    Settings *m_settings;
    Library *m_library;
    Addons *m_addons;
    Updater *m_updater;

    QVariantList m_items;
    int m_unseen = 0;
    QVariantList m_latest;       // the add-ons' newest, as last asked
    QVariantList m_newThisWeek;
    int m_discoverNew = 0;
    QVariantMap m_addonNew;

    QStringList m_seen;          // ids looked at
    QStringList m_dismissed;     // ids put away
    QStringList m_announced;     // ids a banner said (or that were there before)
    QStringList m_discoverSeen;  // "type|id" of what Discover showed as new
    QHash<QString, qint64> m_firstSeen;
    bool m_fresh = false;        // no notes kept yet: nothing is announced at first

    int m_latestRequest = -1;
    QTimer m_rebuildTimer;
    QTimer m_checkTimer;
    QTimer m_saveTimer;
};
