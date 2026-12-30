// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — manga and comics. ARIS holds no works of its own: they come
// from the add-ons the user adds (a work is an add-on's meta of type
// "manga" or "comic", its chapters, and each chapter's pages) and from the
// user's own files (comic archives, .cbz, and folders of pictures).
//
// What is kept here: the shelf (the works being read, and the ones kept),
// where each chapter was left, how each work is read (page, two pages or a
// strip; right to left or left to right; its light), the folders read from,
// and the chapters downloaded to read offline. The pages themselves are
// pictures fetched by ARIS (never by the add-on), through an image
// provider ("image://arispage/<token>"), cached on disk for a while.
#pragma once

#include <QHash>
#include <QJsonObject>
#include <QMutex>
#include <QObject>
#include <QQuickAsyncImageProvider>
#include <QSet>
#include <QThreadPool>
#include <QTimer>
#include <QVariantMap>

class Addons;

class Reader : public QObject
{
    Q_OBJECT
    // the works on the shelf, the latest read first: [{key, type, id,
    //  addonUrl, name, poster, author, local, kept, chapterCount, readCount,
    //  newCount, last {chapterId, title, number, page, pages}, lastAt}]
    Q_PROPERTY(QVariantList shelf READ shelf NOTIFY shelfChanged FINAL)
    // what to go on reading ({} none): a shelf entry
    Q_PROPERTY(QVariantMap current READ current NOTIFY shelfChanged FINAL)
    // chapters out since they were last looked at, of the works kept:
    // [{key, name, poster, type, id, addonUrl, chapter {id, title, number,
    //  released}, at}], the newest first
    Q_PROPERTY(QVariantList updates READ updates NOTIFY updatesChanged FINAL)
    // the user's folders read from, and the works found in them and in the
    // files opened: [{key, name, path, chapters: [{id, title}], kind}]
    Q_PROPERTY(QStringList folders READ folders NOTIFY localChanged FINAL)
    Q_PROPERTY(QVariantList localWorks READ localWorks NOTIFY localChanged FINAL)
    Q_PROPERTY(bool scanning READ scanning NOTIFY localChanged FINAL)
    // the chapters downloaded or on their way: [{key, chapterId, name, title,
    //  state ("queued" | "loading" | "done" | "failed"), done, total, bytes,
    //  error}], the ones on their way first
    Q_PROPERTY(QVariantList downloads READ downloads NOTIFY downloadsChanged FINAL)
    Q_PROPERTY(double downloadedBytes READ downloadedBytes NOTIFY downloadsChanged FINAL)
    // how a work is read when it has no way of its own yet
    Q_PROPERTY(QVariantMap defaults READ defaults NOTIFY prefsChanged FINAL)
    // the works marked NSFW (their covers blurred, unless the user shows them)
    Q_PROPERTY(QStringList nsfwKeys READ nsfwKeys NOTIFY shelfChanged FINAL)
    // the works marked NSFW shown (this session only: hidden at each start)
    Q_PROPERTY(bool showNsfw READ showNsfw WRITE setShowNsfw NOTIFY showNsfwChanged FINAL)

public:
    Reader(Addons *addons, QObject *parent = nullptr);
    ~Reader() override;

    QVariantList shelf() const;
    QVariantMap current() const;
    QVariantList updates() const { return m_updates; }
    QStringList folders() const { return m_folders; }
    QVariantList localWorks() const { return m_localWorks; }
    bool scanning() const { return m_scanning; }
    QVariantList downloads() const;
    double downloadedBytes() const;
    QVariantMap defaults() const { return m_defaults; }

    // a work's key: "<type>|<id>|<add-on>" (or "local|<path>|" for a file's)
    Q_INVOKABLE static QString keyOf(const QString &type, const QString &id, const QString &addonUrl);
    Q_INVOKABLE bool isLocal(const QString &key) const { return key.startsWith(QLatin1String("local|")); }
    // what is known of a work: its shelf entry, or {}
    Q_INVOKABLE QVariantMap work(const QString &key) const;
    Q_INVOKABLE bool kept(const QString &key) const;
    // on the shelf (`meta`: the add-on's details, or a local work), or off it
    Q_INVOKABLE void keep(const QVariantMap &meta, bool on = true);
    Q_INVOKABLE void removeFromShelf(const QString &key);
    // on the shelf: kept, or begun
    Q_INVOKABLE bool onShelf(const QString &key) const;
    // marked NSFW (or not): kept with the work, on the shelf or off it
    Q_INVOKABLE void setNsfw(const QVariantMap &meta, bool on);
    QStringList nsfwKeys() const;
    bool showNsfw() const { return m_showNsfw; }
    void setShowNsfw(bool on)
    {
        if (on != m_showNsfw) {
            m_showNsfw = on;
            emit showNsfwChanged();
        }
    }
    // its details came (an add-on's): its chapters are kept, the new ones noted
    Q_INVOKABLE void noteDetails(const QVariantMap &meta);
    // a local work's details, as a meta: {name, chapters: [{id, title, number}], local: true}
    Q_INVOKABLE QVariantMap localDetails(const QString &key) const;

    // ---- reading ----
    // the reader opened on a chapter (`chapters`: the work's, in order, for
    // the next and the previous); readRequested says so to the window
    Q_INVOKABLE void read(const QVariantMap &work, const QVariantMap &chapter, const QVariantList &chapters = {});
    // a chapter's pages: opened(request, {pages: ["image://arispage/…"],
    // layout, direction, offline}, error)
    Q_INVOKABLE int open(const QVariantMap &work, const QVariantMap &chapter);
    // the pages after the one shown, fetched ahead (web pages only)
    Q_INVOKABLE void prefetch(const QStringList &sources);
    // where the reader is: the page shown (0-based) of `pages`. The last
    // page reached marks the chapter read.
    // (`pictures`: the page open and the one beside it, for the desk)
    Q_INVOKABLE void setProgress(const QVariantMap &work, const QVariantMap &chapter, int page, int pages,
                                 const QStringList &pictures = {});
    // {page, pages, read} of a chapter
    Q_INVOKABLE QVariantMap progressOf(const QString &key, const QString &chapterId) const;
    // the pages it was left open on, for the desk (pictures that last
    // beyond this session)
    Q_INVOKABLE QStringList deskPictures(const QString &key) const;
    // the chapters read of a work: {chapterId: true}
    Q_INVOKABLE QVariantMap readMap(const QString &key) const;
    Q_INVOKABLE void setRead(const QString &key, const QStringList &chapterIds, bool read);
    // a new chapter seen (its note gone)
    Q_INVOKABLE void dismissUpdate(const QString &key, const QString &chapterId);
    // the kept works asked again for new chapters (it also happens every few hours)
    Q_INVOKABLE void checkUpdates();

    // how this work is read: {mode ("page" | "spread" | "strip"), direction
    // ("rtl" | "ltr"), fit ("height" | "width"), ambience, level (0..1),
    // motion, room, stripWidth (0.4..1), autoSpeed (1..20)}
    Q_INVOKABLE QVariantMap prefs(const QString &key, const QString &suggestedLayout = QString(),
                                  const QString &suggestedDirection = QString()) const;
    Q_INVOKABLE void setPref(const QString &key, const QString &name, const QVariant &value);
    // (the strip going by itself: the screen stays on, with no hand on anything)
    Q_INVOKABLE void keepAwake(bool on);
    Q_INVOKABLE void setDefault(const QString &name, const QVariant &value);

    // ---- the user's files ----
    Q_INVOKABLE void addFolder(const QString &path);
    Q_INVOKABLE void removeFolder(const QString &path);
    // a folder chosen in a dialog, added ("" cancelled)
    Q_INVOKABLE QString chooseFolder();
    // a comic archive or a folder chosen in a dialog, opened: its work's key ("" cancelled)
    Q_INVOKABLE QString chooseFile();
    // a file or folder given (dropped, opened with ARIS): its work's key ("" not one)
    Q_INVOKABLE QString openPath(const QString &path);
    // a comic's file, opened with ARIS or dropped on it: to the reader at
    // once, where it was left (false: not one, or nothing to read in it)
    Q_INVOKABLE bool openComic(const QString &path);
    Q_INVOKABLE void rescan();
    // a file ARIS can read as a comic (.cbz, .zip of pictures)
    Q_INVOKABLE static bool isComicFile(const QString &path);

    // ---- offline ----
    Q_INVOKABLE void download(const QVariantMap &work, const QVariantList &chapters);
    Q_INVOKABLE bool downloaded(const QString &key, const QString &chapterId) const;
    // {chapterId: "queued" | "loading" | "done" | "failed"}
    Q_INVOKABLE QVariantMap downloadStates(const QString &key) const;
    Q_INVOKABLE void cancelDownload(const QString &key, const QString &chapterId);
    Q_INVOKABLE void removeDownload(const QString &key, const QString &chapterId);

    // for the image provider (any thread)
    struct Source
    {
        enum Kind { Web, File, Zip } kind = Web;
        QString url;           // Web
        QStringList headers;   // Web
        QString path;          // File, Zip
        QString entry;         // Zip: its name in the archive
        quint32 method = 0, compressed = 0, size = 0, offset = 0;
    };
    static bool source(const QString &token, Source *out);
    static QString tokenFor(const Source &s) { return token(s); }
    static QString pageCacheFile(const QString &url);
    // a page that came from the web, kept there (false: not a picture)
    static bool storePage(const QString &url, const QByteArray &body);

signals:
    void showNsfwChanged();
    void shelfChanged();
    void updatesChanged();
    void localChanged();
    void downloadsChanged();
    void prefsChanged();
    void opened(int request, const QVariantMap &pages, const QString &error);
    void readRequested(const QVariantMap &work, const QVariantMap &chapter, const QVariantList &chapters);
    // a chapter downloaded or not (`error` why)
    void downloadFinished(const QString &name, const QString &error);

private:
    static QString token(const Source &s);
    QString chapterDir(const QString &key, const QString &chapterId) const;
    void load();
    void save() const;
    void saveSoon();
    void touch(const QString &key, const QVariantMap &work);
    void scan();
    void pump();          // downloads
    void pumpPrefetch();
    void prune();         // the pages' cache
    QVariantList chaptersOf(const QString &key) const;
    QVariantMap localWork(const QString &key) const;
    QStringList localPages(const QString &chapterPath, QString *error) const;

    Addons *m_addons;
    QJsonObject m_works;      // key → record
    mutable QVariantList m_shelf; // shelf(), until something changes
    mutable bool m_shelfKept = false;
    QJsonObject m_progress;   // key → {chapterId → {page, pages, read, at}}
    QJsonObject m_prefs;      // key → {…}
    QVariantMap m_defaults;
    QVariantList m_updates;
    QStringList m_folders;
    QStringList m_files;      // opened one by one
    QVariantList m_localWorks;
    bool m_scanning = false;
    QJsonObject m_downloaded; // key → {chapterId → {title, files: [...], bytes, at}}
    struct Job
    {
        QString key, chapterId, name, title, type, id, addonUrl;
        QString state = QStringLiteral("queued");
        int done = 0, total = 0;
        qint64 bytes = 0;
        QString error;
        QVariantList pages;   // {url, headers}
        int request = 0;
    };
    QList<Job> m_jobs;
    bool m_busy = false;
    int m_next = 1;
    QHash<int, QPair<QVariantMap, QVariantMap>> m_opening; // request → (work, chapter)
    QHash<int, int> m_addonRequests;                       // Addons' request → ours
    QStringList m_prefetchQueue;
    QSet<QString> m_prefetching;
    QTimer m_saveTimer;
    QTimer m_updateTimer;
    qint64 m_checked = 0;
    int m_checking = 0;
    QHash<int, QString> m_checkRequests; // Addons' meta request → key
    bool m_showNsfw = false;
};

// "image://arispage/<token>": a page, from the web (cached on disk), an
// archive or a folder; decoded at the size asked for
class PageImageProvider : public QQuickAsyncImageProvider
{
public:
    PageImageProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_pool;
};
