// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - the media library: the user's folders scanned into music (albums,
// artists, songs, genres), movies & shows, clips and playlists
#pragma once

#include <QDateTime>
#include <QHash>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QUrl>
#include <QVariantList>
#include <QVector>

#include <atomic>

class Settings;

struct MediaItem
{
    QString path;
    qint64 size = 0;
    qint64 mtime = 0;
    char kind = 'a';            // 'a' audio, 'v' video
    QString title;
    QString artist;
    QString albumArtist;
    QString album;
    QString genre;
    int track = 0;
    int disc = 0;
    int year = 0;
    double duration = 0;
    int width = 0;
    int height = 0;
    // video, from the file name
    QString show;
    int season = 0;
    int episode = 0;
};

class Library : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool scanning READ scanning NOTIFY scanningChanged FINAL)
    Q_PROPERTY(int scanDone READ scanDone NOTIFY progressChanged FINAL)
    Q_PROPERTY(int scanTotal READ scanTotal NOTIFY progressChanged FINAL)
    // bumps when the contents change: QML re-reads the lists
    Q_PROPERTY(int revision READ revision NOTIFY changed FINAL)
    Q_PROPERTY(int songCount READ songCount NOTIFY changed FINAL)
    Q_PROPERTY(int videoCount READ videoCount NOTIFY changed FINAL)
    Q_PROPERTY(QVariantList streams READ streams NOTIFY streamsChanged FINAL)
    Q_PROPERTY(int historyRevision READ historyRevision NOTIFY historyChanged FINAL)
    // over a video: how far it goes is kept, and told to the lists once back
    Q_PROPERTY(bool held READ held WRITE setHeld NOTIFY heldChanged FINAL)
    Q_PROPERTY(int playlistRevision READ playlistRevision NOTIFY playlistsChanged FINAL)

public:
    explicit Library(Settings *settings, QObject *parent = nullptr);
    ~Library() override;

    bool scanning() const { return m_scanning; }
    int scanDone() const { return m_done; }
    int scanTotal() const { return m_total; }
    int revision() const { return m_revision; }
    int songCount() const { return m_songs.size(); }
    int videoCount() const { return m_movies.size() + m_episodes.size() + m_clips.size(); }
    int historyRevision() const { return m_historyRevision; }
    bool held() const { return m_held; }
    void setHeld(bool on);
    int playlistRevision() const { return m_playlistRevision; }

    Q_INVOKABLE void rescan();

    // music
    Q_INVOKABLE QVariantList albums() const;
    Q_INVOKABLE QVariantMap album(const QString &key) const;
    Q_INVOKABLE QVariantList artists() const;
    Q_INVOKABLE QVariantMap artist(const QString &name) const;
    Q_INVOKABLE QVariantList songs(const QString &sort = QString()) const;
    Q_INVOKABLE QVariantList genres() const;
    Q_INVOKABLE QVariantMap genre(const QString &name) const;

    // video
    Q_INVOKABLE QVariantList movies() const;          // movies + one entry per show
    Q_INVOKABLE QVariantMap show(const QString &name) const;
    Q_INVOKABLE QVariantList clips() const;

    Q_INVOKABLE QVariantMap search(const QString &query) const;
    // what the library knows about a file (title, artist…); empty if not in it
    Q_INVOKABLE QVariantMap info(const QString &url) const;
    // the show a video file is an episode of, by its name ("Show.S01E02…"); empty when it says none
    static QString showNameOf(const QString &path);

    // Get Info: details ARIS keeps for a file itself (videos, and formats it
    // cannot write into), and reading a file again after it was rewritten
    QVariantMap edits(const QString &path) const { return m_edits.value(path); }
    void setEdits(const QString &path, const QVariantMap &fields);
    void refreshFile(const QString &path);

    // recently played (with time), fed by the player
    Q_INVOKABLE QVariantList recents() const;
    Q_INVOKABLE void clearHistory();
    Q_INVOKABLE void removeFromHistory(const QString &url);
    // files of this computer to the system's recycle bin (they can be
    // restored from there); out of the library and the history.
    // {moved, failed, error}: what went, what did not and why (the first)
    Q_INVOKABLE QVariantMap moveToTrash(const QVariantList &urls);
    void notePlayed(const QUrl &url, const QString &title, double duration = 0);
    // where playback of `url` stopped (Recents shows how much was watched)
    void notePosition(const QUrl &url, double position, double duration);
    // what was watched of `url`: position, duration, and `watched` (seen to
    // the end, or marked so; a mark undoes what the position says)
    Q_INVOKABLE QVariantMap progress(const QString &url) const;
    Q_INVOKABLE bool isWatched(const QString &url) const;
    Q_INVOKABLE void setWatched(const QString &url, bool watched);
    Q_INVOKABLE void setWatchedAll(const QVariantList &urls, bool watched);

    // streams the user saved
    QVariantList streams() const { return m_streams; }
    Q_INVOKABLE void addStream(const QString &name, const QString &url);
    Q_INVOKABLE void removeStream(const QString &url);

    // playlists (m3u8 files in the app data folder)
    Q_INVOKABLE QVariantList playlists() const;
    Q_INVOKABLE QVariantMap playlist(const QString &name) const;
    Q_INVOKABLE bool savePlaylist(const QString &name, const QVariantList &urls);
    // a list from the web, kept as a playlist (`source`: where it came from):
    // what each link is (Hosts::readList's items) stays with it. The name it
    // got (another one's is not taken over)
    Q_INVOKABLE QString importPlaylist(const QString &name, const QString &source, const QVariantList &items);
    // read again from where it came: in its order, what is new there with it,
    // and nothing taken away. How many are new
    Q_INVOKABLE int refreshPlaylist(const QString &name, const QVariantList &items);
    // a link of a playlist: { title, artist, art, duration } ({} unknown)
    QVariantMap linkInfo(const QString &url) const;
    Q_INVOKABLE void appendToPlaylist(const QString &name, const QVariantList &urls);
    Q_INVOKABLE void deletePlaylist(const QString &name);

signals:
    void scanningChanged();
    void progressChanged();
    void changed();
    void streamsChanged();
    void historyChanged();
    void heldChanged();
    void playlistsChanged();
    // marked watched or not by hand (not by playing to the end)
    void watchedMarked(const QStringList &urls, bool watched);

private:
    void finishScan(QHash<QString, MediaItem> items);
    void rebuild();
    void applyEdits(MediaItem &m) const;
    void loadCache();
    void saveCache() const;
    void loadState();
    void saveState() const;
    QVariantMap songMap(int index) const;
    QVariantMap videoMap(int index) const;
    QString playlistDir() const;

    Settings *m_settings;
    QVector<MediaItem> m_items;
    QHash<QString, MediaItem> m_cache; // path -> item

    // indexes into m_items
    QVector<int> m_songs;
    QVector<int> m_movies;
    QVector<int> m_episodes;
    QVector<int> m_clips;
    QHash<QString, QVector<int>> m_albums;   // key -> tracks
    QHash<QString, QVector<int>> m_artists;  // name -> tracks
    QHash<QString, QVector<int>> m_genres;
    QHash<QString, QVector<int>> m_shows;
    QHash<QString, int> m_byPath;

    bool m_scanning = false;
    std::atomic<bool> m_cancel{false};
    int m_done = 0;
    int m_total = 0;
    int m_revision = 0;
    QVariantList recentsNow() const;
    int m_historyRevision = 0;
    bool m_held = false, m_heldNews = false;
    // (worked out once for all who ask at the same moment)
    mutable QVariantList m_recents;
    mutable bool m_recentsKnown = false;
    int m_playlistRevision = 0;
    struct Link { QString title, by, art; double duration = 0; };
    // (every playlist's, read once and kept)
    mutable QHash<QString, Link> m_links;
    mutable bool m_linksRead = false;
    void readLinks() const;
    void noteLinks(const QVariantList &items);
    bool writePlaylist(const QString &clean, const QString &source, const QVariantList &urls);
    int m_scanGeneration = 0;

    struct HistoryEntry { QString url; QString title; qint64 time; double duration = 0; double position = 0; };
    QVector<HistoryEntry> m_history;
    QSet<QString> m_watched;     // marked watched
    QSet<QString> m_unwatched;   // marked unwatched (though seen to the end)
    QVariantList m_streams;
    QHash<QString, QVariantMap> m_edits; // path -> tag -> value
};
