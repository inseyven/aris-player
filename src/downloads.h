// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - films and episodes downloaded to watch offline.
//
// One is downloaded from an add-on's link: the best one (as for Play: the
// first a torrent or a direct link, not a stream nor a protected one), or
// the one chosen in Sources. A direct link is fetched here (and taken up
// again where it stopped, when its server allows); a torrent by the torrent
// engine, only the file of it that is the film or the episode. Two at a time,
// the others wait their turn. While a file comes it is kept apart
// (".incomplete" in the folder); done, it is named after what it is
// ("Series/Season 1/Series S01E03 - Title.mkv") and plays from there, with no
// add-on asked, whenever the film or the episode is played.
//
// What is downloaded is kept in downloads.json (the films and episodes, the
// links, how far they came), next to the other things of ARIS.
#pragma once

#include <QElapsedTimer>
#include <QList>
#include <QObject>
#include <QTimer>
#include <QVariantMap>

#include <atomic>
#include <memory>

class Addons;
class Settings;
class TorrentEngine;

class Downloads : public QObject
{
    Q_OBJECT
    // every one, newest first: {id, item, title, kind, state ("looking",
    // "queued", "downloading", "paused", "done", "failed"), done, size,
    // progress (0..1), rate (bytes/s), peers, error, path, added, finished}
    Q_PROPERTY(QVariantList items READ items NOTIFY changed FINAL)
    Q_PROPERTY(int revision READ revision NOTIFY changed FINAL)
    // coming (looking, waiting, downloading), ready to watch offline
    Q_PROPERTY(int activeCount READ activeCount NOTIFY changed FINAL)
    Q_PROPERTY(int readyCount READ readyCount NOTIFY changed FINAL)
    // the bytes of the files done, and all coming together (bytes/s)
    Q_PROPERTY(qint64 readyBytes READ readyBytes NOTIFY changed FINAL)
    Q_PROPERTY(double rate READ rate NOTIFY changed FINAL)
    Q_PROPERTY(QString folder READ folder NOTIFY folderChanged FINAL)
    Q_PROPERTY(QString defaultFolder READ defaultFolder CONSTANT FINAL)

public:
    Downloads(Settings *settings, Addons *addons, TorrentEngine *torrents, QObject *parent = nullptr);
    ~Downloads() override;

    QVariantList items() const;
    int revision() const { return m_revision; }
    int activeCount() const;
    int readyCount() const;
    qint64 readyBytes() const;
    double rate() const;
    QString folder() const;
    QString defaultFolder() const;

    // item: as for Addons::play ({type, id, videoId, name, title, poster,
    // background, season, episode, episodeTitle, addonUrl})
    // its best link that can be downloaded
    Q_INVOKABLE void add(const QVariantMap &item);
    // this link (from Sources)
    Q_INVOKABLE void addWith(const QVariantMap &stream, const QVariantMap &item);
    // several (a season), each by its best link
    Q_INVOKABLE void addAll(const QVariantList &items);
    // a link that can be downloaded: a torrent, or a direct link to a file
    // (not a stream, not a protected one)
    Q_INVOKABLE bool canDownload(const QVariantMap &stream) const;
    // of a film or an episode (its videoId): {state, progress, done, size,
    // rate, error, path}, or {} when it is not downloaded
    Q_INVOKABLE QVariantMap stateOf(const QString &id) const;
    // how many of these (videoIds) are done, and coming
    Q_INVOKABLE QVariantMap countOf(const QStringList &ids) const;
    Q_INVOKABLE void pause(const QString &id);
    Q_INVOKABLE void resume(const QString &id);
    Q_INVOKABLE void pauseAll();
    Q_INVOKABLE void resumeAll();
    // a failed one again: from where it was, or by a new link
    Q_INVOKABLE void retry(const QString &id);
    // stopped and its file deleted
    Q_INVOKABLE void remove(const QString &id);
    Q_INVOKABLE void removeAll(const QStringList &ids);
    Q_INVOKABLE void play(const QString &id);
    Q_INVOKABLE void showFile(const QString &id);
    Q_INVOKABLE void openFolder();
    // "" or not chosen; else the new folder (what is done stays where it is)
    Q_INVOKABLE QString chooseFolder();
    Q_INVOKABLE void resetFolder();

    // its file, when it is done and there (Addons plays it)
    QString offlineFile(const QString &id) const;

signals:
    void changed();
    void folderChanged();
    // something to say (a film or an episode with no link to download)
    void notice(const QString &text);

private:
    // what a direct link's thread and this one share
    struct Job {
        std::atomic<bool> cancel{false};
        std::atomic<bool> finished{false};
        std::atomic<qint64> done{0};
        std::atomic<qint64> size{0};
    };
    struct Result {
        int status = 0;
        QString error;
        QString ext;
        bool stream = false;      // a playlist of pieces, not a file
        bool writeFailed = false;
        bool cancelled = false;
    };
    struct Entry {
        QString id;
        QVariantMap item;
        QVariantMap stream;
        QVariantList others;     // the next links to try, should this one not start
        QString state;
        qint64 done = 0;
        qint64 size = 0;
        double rate = 0;
        int peers = 0;
        QString error;
        QString path;            // the file, once done
        QString ext;             // its kind of file, once known
        qint64 added = 0;
        qint64 finished = 0;
        int looking = -1;        // the add-ons' answer awaited
        QVariantList found;      // the links they gave so far
        int attempts = 0;        // tries of a direct link that broke off
        // a direct link coming (on a thread of its own)
        std::shared_ptr<Job> job;
        std::shared_ptr<Job> lastJob;  // one stopped, until its thread lets go of the file
        qint64 sampleBytes = 0;
        QElapsedTimer sampleClock;
    };
    Entry *find(const QString &id);
    const Entry *find(const QString &id) const;
    QVariantMap mapOf(const Entry &e) const;
    void look(Entry &e);
    void found(int request, const QVariantList &list, bool done);
    void choose(const QString &id);
    void schedule();
    void start(Entry &e);
    void startDirect(Entry &e);
    void startTorrent(Entry &e);
    void stop(Entry &e);
    void directDone(const QString &id, const std::shared_ptr<Job> &job, const Result &r);
    void torrentUpdate(const QString &key, const QVariantMap &info);
    // the link did not start: the next one, or it failed
    void nextLink(Entry &e, const QString &error);
    void fail(Entry &e, const QString &error);
    void complete(Entry &e, const QString &from);
    void moveInto(const QString &id, const QString &from, const QString &to, int tries);
    QString incomplete() const;
    QString partOf(const Entry &e) const;
    QString finalPath(const Entry &e) const;
    void tick();
    void touch(bool save = true);
    void load();
    void save();

    Settings *m_settings;
    Addons *m_addons;
    TorrentEngine *m_torrents;
    QList<Entry> m_entries;      // newest first
    QTimer m_tick;               // rates, and saving now and then
    QTimer m_saveLater;
    int m_revision = 0;
};
