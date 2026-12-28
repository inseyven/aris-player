// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "notices.h"

#include "addons.h"
#include "library.h"
#include "settings.h"
#include "updater.h"

#include <QCoreApplication>
#include <QDate>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>

#include <algorithm>

namespace {

QString noticesFile()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QStringLiteral("/notices.json");
}

// a list that keeps its last `cap` entries
void remember(QStringList &list, const QString &id, int cap = 500)
{
    if (list.contains(id))
        return;
    list.append(id);
    while (list.size() > cap)
        list.removeFirst();
}

// "Copper Sky and 4 more"
QString andMore(const QString &first, int more)
{
    return more == 1 ? Notices::tr("%1 and 1 more").arg(first) : Notices::tr("%1 and %2 more").arg(first).arg(more);
}

QDate dateOf(const QString &iso)
{
    return iso.size() >= 10 ? QDate::fromString(iso.left(10), Qt::ISODate) : QDate();
}

} // namespace

Notices::Notices(Settings *settings, Library *library, Addons *addons, Updater *updater, QObject *parent)
    : QObject(parent), m_settings(settings), m_library(library), m_addons(addons), m_updater(updater)
{
    load();
    // (several changes at once: one rebuild)
    m_rebuildTimer.setSingleShot(true);
    m_rebuildTimer.setInterval(300);
    connect(&m_rebuildTimer, &QTimer::timeout, this, &Notices::rebuild);
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(1500);
    connect(&m_saveTimer, &QTimer::timeout, this, &Notices::save);
    const auto later = [this] { m_rebuildTimer.start(); };
    connect(m_addons, &Addons::seriesChanged, this, later);
    connect(m_library, &Library::changed, this, later);
    connect(m_updater, &Updater::changed, this, later);
    for (auto signal : {&Settings::notifyEpisodesChanged, &Settings::notifySoonChanged, &Settings::notifyLibraryChanged,
                        &Settings::notifyAddonsChanged, &Settings::notifyVersionsChanged})
        connect(m_settings, signal, this, later);

    // what is new in the add-ons: a little after the start, then now and then,
    // and again when they change
    connect(m_addons, &Addons::latestFinished, this, [this](int request, const QVariantList &items) {
        if (request != m_latestRequest)
            return;
        m_latestRequest = -1;
        m_latest = items;
        rebuild();
        // (kept for the next start: shown at once, until the new ones come)
        m_saveTimer.start();
    });
    m_checkTimer.setSingleShot(true);
    connect(&m_checkTimer, &QTimer::timeout, this, &Notices::checkAddons);
    m_checkTimer.start(25 * 1000);
    connect(m_addons, &Addons::changed, this, [this] {
        if (!m_checkTimer.isActive() || m_checkTimer.remainingTime() > 8000)
            m_checkTimer.start(6000);
    });
    connect(m_settings, &Settings::notifyCountsChanged, this, [this] { m_checkTimer.start(1000); });
    m_rebuildTimer.start();
}

void Notices::checkAddons()
{
    // (every few hours; asked again sooner by a change)
    m_checkTimer.start(4 * 3600 * 1000);
    bool any = false;
    for (const QVariant &c : m_addons->catalogs())
        if (c.toMap().value(QStringLiteral("browsable")).toBool()) {
            any = true;
            break;
        }
    if (!any) {
        m_latest.clear();
        rebuild();
        m_saveTimer.start();
        return;
    }
    m_latestRequest = m_addons->latest(QString(), false);
}

qint64 Notices::firstSeen(const QString &id)
{
    auto it = m_firstSeen.find(id);
    if (it == m_firstSeen.end()) {
        it = m_firstSeen.insert(id, QDateTime::currentMSecsSinceEpoch());
        m_saveTimer.start();
    }
    return it.value();
}

void Notices::rebuild()
{
    const QDate today = QDate::currentDate();
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    QVariantList out;

    // ---- the series you follow: an episode out, or one coming tomorrow ----
    QSet<QString> told; // (the same one from two add-ons: told once)
    for (const QVariant &v : m_addons->seriesUpdates()) {
        const QVariantMap s = v.toMap();
        const QString name = s.value(QStringLiteral("name")).toString();
        const QString metaId = s.value(QStringLiteral("metaId")).toString();
        // (its notes turned off, on the calendar)
        if (m_addons->isQuiet(metaId))
            continue;
        const QString group = m_addons->seriesGroup(metaId, name);
        if (told.contains(group))
            continue;
        told.insert(group);
        const QString addonUrl = s.value(QStringLiteral("addonUrl")).toString();
        const QString page = QStringLiteral("addon|series|%1|%2").arg(metaId, addonUrl);
        const QString picture = s.value(QStringLiteral("background")).toString().isEmpty()
                                    ? s.value(QStringLiteral("poster")).toString()
                                    : s.value(QStringLiteral("background")).toString();
        const QVariantMap next = s.value(QStringLiteral("next")).toMap();
        const QDate released = dateOf(next.value(QStringLiteral("released")).toString());
        if (m_settings->notifyEpisodes() && !next.isEmpty() && released.isValid() && released.daysTo(today) <= 3) {
            const int season = next.value(QStringLiteral("season")).toInt();
            const int episode = next.value(QStringLiteral("episode")).toInt();
            const QString title = next.value(QStringLiteral("title")).toString();
            const QString line = tr("S%1 · E%2").arg(season).arg(episode);
            const QString id = QStringLiteral("ep|") + next.value(QStringLiteral("videoId")).toString();
            out << QVariantMap{
                {QStringLiteral("id"), id},
                {QStringLiteral("kind"), QStringLiteral("episode")},
                {QStringLiteral("title"), name},
                {QStringLiteral("detail"), title.isEmpty() ? line : line + QStringLiteral(" · ") + title},
                {QStringLiteral("picture"), next.value(QStringLiteral("thumbnail")).toString().isEmpty()
                                                ? picture : next.value(QStringLiteral("thumbnail")).toString()},
                {QStringLiteral("today"), released == today},
                {QStringLiteral("time"), firstSeen(id)},
                {QStringLiteral("page"), page},
                {QStringLiteral("item"), QVariantMap{
                    {QStringLiteral("type"), QStringLiteral("series")}, {QStringLiteral("id"), metaId},
                    {QStringLiteral("videoId"), next.value(QStringLiteral("videoId"))}, {QStringLiteral("name"), name},
                    {QStringLiteral("title"), name + QStringLiteral(" · ") + line + (title.isEmpty() ? QString() : QStringLiteral(" · ") + title)},
                    {QStringLiteral("poster"), s.value(QStringLiteral("poster"))},
                    {QStringLiteral("background"), s.value(QStringLiteral("background"))},
                    {QStringLiteral("season"), season}, {QStringLiteral("episode"), episode},
                    {QStringLiteral("episodeTitle"), title}, {QStringLiteral("addonUrl"), addonUrl}}},
            };
        }
        const QVariantMap upcoming = s.value(QStringLiteral("upcoming")).toMap();
        const QDate comes = dateOf(upcoming.value(QStringLiteral("released")).toString());
        if (m_settings->notifySoon() && comes.isValid() && today.daysTo(comes) == 1) {
            const QString id = QStringLiteral("soon|") + upcoming.value(QStringLiteral("videoId")).toString();
            out << QVariantMap{
                {QStringLiteral("id"), id},
                {QStringLiteral("kind"), QStringLiteral("soon")},
                {QStringLiteral("title"), name},
                {QStringLiteral("detail"), tr("S%1 · E%2 comes out tomorrow").arg(upcoming.value(QStringLiteral("season")).toInt())
                                               .arg(upcoming.value(QStringLiteral("episode")).toInt())},
                {QStringLiteral("picture"), picture},
                {QStringLiteral("time"), firstSeen(id)},
                {QStringLiteral("page"), page},
            };
        }
    }

    // ---- new in your folders: one note a day ----
    if (m_settings->notifyLibrary()) {
        QMap<QDate, QVariantList> byDay;
        const qint64 since = now - 3LL * 24 * 3600 * 1000;
        for (const QVariant &v : m_library->movies()) {
            const QVariantMap m = v.toMap();
            const qint64 added = m.value(QStringLiteral("added")).toLongLong();
            if (added >= since && added <= now + 3600 * 1000)
                byDay[QDateTime::fromMSecsSinceEpoch(added).date()] << m;
        }
        for (auto it = byDay.begin(); it != byDay.end(); ++it) {
            QVariantList list = it.value();
            std::sort(list.begin(), list.end(), [](const QVariant &a, const QVariant &b) {
                return a.toMap().value(QStringLiteral("added")).toLongLong() > b.toMap().value(QStringLiteral("added")).toLongLong();
            });
            int films = 0, shows = 0;
            for (const QVariant &v : list)
                (v.toMap().value(QStringLiteral("kind")).toString() == u"show" ? shows : films)++;
            const QVariantMap first = list.first().toMap();
            const QString id = QStringLiteral("lib|") + it.key().toString(Qt::ISODate);
            QStringList parts;
            if (films > 0)
                parts << (films == 1 ? tr("1 film") : tr("%1 films").arg(films));
            if (shows > 0)
                parts << (shows == 1 ? tr("1 series") : tr("%1 series").arg(shows));
            out << QVariantMap{
                {QStringLiteral("id"), id},
                {QStringLiteral("kind"), QStringLiteral("library")},
                {QStringLiteral("title"), list.size() == 1 ? first.value(QStringLiteral("title")).toString()
                                                           : andMore(first.value(QStringLiteral("title")).toString(), int(list.size()) - 1)},
                {QStringLiteral("detail"), parts.join(QStringLiteral(" · "))},
                {QStringLiteral("url"), first.value(QStringLiteral("url"))},
                {QStringLiteral("show"), first.value(QStringLiteral("kind")).toString() == u"show"},
                {QStringLiteral("name"), first.value(QStringLiteral("title"))},
                {QStringLiteral("year"), first.value(QStringLiteral("year"))},
                {QStringLiteral("time"), std::max(firstSeen(id), first.value(QStringLiteral("added")).toLongLong())},
                {QStringLiteral("page"), QStringLiteral("movies")},
            };
        }
    }

    // ---- this week in the add-ons ----
    QVariantList week;
    QHash<QString, QVariantList> byAddon;
    // (kept from the last start: not those of an add-on taken away since)
    QSet<QString> installed;
    for (const QVariant &v : m_addons->installed())
        installed.insert(v.toMap().value(QStringLiteral("url")).toString());
    for (const QVariant &v : std::as_const(m_latest)) {
        const QVariantMap m = v.toMap();
        if (!installed.contains(m.value(QStringLiteral("addonUrl")).toString()))
            continue;
        const QDate d = dateOf(m.value(QStringLiteral("released")).toString());
        if (!d.isValid() || d > today || d.daysTo(today) > 7)
            continue;
        week << m;
        byAddon[m.value(QStringLiteral("addonUrl")).toString()] << m;
    }
    const QVariantList weekBefore = m_newThisWeek;
    const int discoverBefore = m_discoverNew;
    const QVariantMap addonBefore = m_addonNew;
    m_newThisWeek = week;
    QHash<QString, QString> addonNames;
    for (const QVariant &v : m_addons->installed()) {
        const QVariantMap a = v.toMap();
        addonNames.insert(a.value(QStringLiteral("url")).toString(), a.value(QStringLiteral("name")).toString());
    }
    const QSet<QString> discoverSeen(m_discoverSeen.cbegin(), m_discoverSeen.cend());
    m_discoverNew = 0;
    m_addonNew.clear();
    for (auto it = byAddon.cbegin(); it != byAddon.cend(); ++it) {
        int fresh = 0;
        for (const QVariant &v : it.value()) {
            const QVariantMap m = v.toMap();
            if (!discoverSeen.contains(m.value(QStringLiteral("type")).toString() + QLatin1Char('|') + m.value(QStringLiteral("id")).toString()))
                ++fresh;
        }
        m_discoverNew += fresh;
        if (fresh > 0)
            m_addonNew.insert(it.key(), fresh);
        if (!m_settings->notifyAddons() || !addonNames.contains(it.key()))
            continue;
        const QVariantList &list = it.value();
        int films = 0, series = 0;
        for (const QVariant &v : list)
            (v.toMap().value(QStringLiteral("type")).toString() == u"series" ? series : films)++;
        const int n = int(list.size());
        const QString title = series == 0 ? (n == 1 ? tr("1 new film this week") : tr("%1 new films this week").arg(n))
                              : films == 0 ? (n == 1 ? tr("1 new series this week") : tr("%1 new series this week").arg(n))
                                           : tr("%1 new films and series this week").arg(n);
        QStringList names;
        for (int i = 0; i < std::min(2, n); ++i)
            names << list.at(i).toMap().value(QStringLiteral("name")).toString();
        const QString detail = n > 2 ? andMore(names.join(QStringLiteral(", ")), n - 2) : names.join(tr(" and "));
        const QVariantMap first = list.first().toMap();
        const QString id = QStringLiteral("addon|%1|%2-%3").arg(it.key()).arg(today.year()).arg(today.weekNumber());
        out << QVariantMap{
            {QStringLiteral("id"), id},
            {QStringLiteral("kind"), QStringLiteral("addon")},
            {QStringLiteral("addon"), addonNames.value(it.key())},
            {QStringLiteral("addonUrl"), it.key()},
            {QStringLiteral("title"), title},
            {QStringLiteral("detail"), detail},
            {QStringLiteral("picture"), first.value(QStringLiteral("background")).toString().isEmpty()
                                            ? first.value(QStringLiteral("poster")) : first.value(QStringLiteral("background"))},
            {QStringLiteral("time"), firstSeen(id)},
            {QStringLiteral("page"), QStringLiteral("discover")},
        };
    }

    // ---- a new version ----
    if (m_settings->notifyVersions() && m_updater->state() == u"available" && !m_updater->latestVersion().isEmpty()) {
        const QString id = QStringLiteral("version|") + m_updater->latestVersion();
        out << QVariantMap{
            {QStringLiteral("id"), id},
            {QStringLiteral("kind"), QStringLiteral("version")},
            {QStringLiteral("title"), tr("%1 %2 is ready").arg(QCoreApplication::applicationName(), m_updater->latestVersion())},
            {QStringLiteral("detail"), tr("Nothing is installed until you say so.")},
            {QStringLiteral("time"), firstSeen(id)},
        };
    }

    // what was put away stays away; the newest first
    const QSet<QString> dismissed(m_dismissed.cbegin(), m_dismissed.cend());
    const QSet<QString> seen(m_seen.cbegin(), m_seen.cend());
    QVariantList kept;
    int unseen = 0;
    for (QVariant v : std::as_const(out)) {
        QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("id")).toString();
        if (dismissed.contains(id))
            continue;
        const bool isNew = !seen.contains(id);
        m.insert(QStringLiteral("unseen"), isNew);
        unseen += isNew ? 1 : 0;
        kept << m;
    }
    std::stable_sort(kept.begin(), kept.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("time")).toLongLong() > b.toMap().value(QStringLiteral("time")).toLongLong();
    });

    // the ones that came now: a banner (none the very first time)
    QVariantList arriving;
    for (const QVariant &v : std::as_const(kept)) {
        const QVariantMap m = v.toMap();
        const QString id = m.value(QStringLiteral("id")).toString();
        if (m_announced.contains(id))
            continue;
        remember(m_announced, id);
        m_saveTimer.start();
        if (!m_fresh && m.value(QStringLiteral("unseen")).toBool())
            arriving << m;
    }
    m_fresh = false;

    const bool same = kept == m_items && unseen == m_unseen && week == weekBefore
                      && m_discoverNew == discoverBefore && m_addonNew == addonBefore;
    m_items = kept;
    m_unseen = unseen;
    if (!same)
        emit changed();
    // (the oldest first: the newest stays on top)
    for (auto it = arriving.crbegin(); it != arriving.crend(); ++it)
        emit arrived(it->toMap());
}

void Notices::markAllSeen()
{
    for (const QVariant &v : std::as_const(m_items))
        remember(m_seen, v.toMap().value(QStringLiteral("id")).toString());
    save();
    rebuild();
}

void Notices::markSeen(const QString &id)
{
    remember(m_seen, id);
    m_saveTimer.start();
    rebuild();
}

void Notices::dismiss(const QString &id)
{
    remember(m_seen, id);
    remember(m_dismissed, id);
    save();
    rebuild();
}

void Notices::dismissAll()
{
    for (const QVariant &v : std::as_const(m_items)) {
        const QString id = v.toMap().value(QStringLiteral("id")).toString();
        remember(m_seen, id);
        remember(m_dismissed, id);
    }
    save();
    rebuild();
}

void Notices::sawDiscover(const QString &addonUrl)
{
    bool any = false;
    for (const QVariant &v : std::as_const(m_newThisWeek)) {
        const QVariantMap m = v.toMap();
        if (!addonUrl.isEmpty() && m.value(QStringLiteral("addonUrl")).toString() != addonUrl)
            continue;
        const QString key = m.value(QStringLiteral("type")).toString() + QLatin1Char('|') + m.value(QStringLiteral("id")).toString();
        if (!m_discoverSeen.contains(key)) {
            remember(m_discoverSeen, key, 2000);
            any = true;
        }
    }
    if (!any)
        return;
    m_saveTimer.start();
    rebuild();
}

void Notices::load()
{
    QFile f(noticesFile());
    if (!f.open(QIODevice::ReadOnly)) {
        m_fresh = true;
        return;
    }
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    const auto list = [&o](const char *key) {
        QStringList out;
        for (const QJsonValue &v : o.value(QLatin1String(key)).toArray())
            out << v.toString();
        return out;
    };
    m_seen = list("seen");
    m_dismissed = list("dismissed");
    m_announced = list("announced");
    m_discoverSeen = list("discoverSeen");
    // the add-ons' newest as last asked (New this week right away, until
    // they are asked again)
    m_latest = o.value(QStringLiteral("latest")).toArray().toVariantList();
    const QJsonObject first = o.value(QStringLiteral("firstSeen")).toObject();
    for (auto it = first.begin(); it != first.end(); ++it)
        m_firstSeen.insert(it.key(), qint64(it.value().toDouble()));
}

void Notices::save() const
{
    QJsonObject o;
    const auto put = [&o](const char *key, const QStringList &l) { o.insert(QLatin1String(key), QJsonArray::fromStringList(l)); };
    put("seen", m_seen);
    put("dismissed", m_dismissed);
    put("announced", m_announced);
    put("discoverSeen", m_discoverSeen);
    // (a month of first sightings is plenty)
    QJsonObject first;
    const qint64 monthAgo = QDateTime::currentMSecsSinceEpoch() - 31LL * 24 * 3600 * 1000;
    for (auto it = m_firstSeen.cbegin(); it != m_firstSeen.cend(); ++it)
        if (it.value() >= monthAgo)
            first.insert(it.key(), double(it.value()));
    o.insert(QStringLiteral("firstSeen"), first);
    o.insert(QStringLiteral("latest"), QJsonArray::fromVariantList(m_latest));
    QSaveFile f(noticesFile());
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    f.commit();
}
