// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - "Get Info": the details of a song or video (title, artist, album,
// show, season…) and its cover, read and written into the file itself.
//
// Writing rewrites the file with FFmpeg without re-encoding anything (every
// stream, chapter and attachment is copied as is), checks the new copy, and
// only then replaces the original, which goes to the Recycle Bin. Formats
// that cannot hold a detail or a cover keep it in ARIS's library instead.
#pragma once

#include <QObject>
#include <QThreadPool>
#include <QUrl>
#include <QVariantMap>

#include <atomic>
#include <memory>

class Library;
class MpvPlayer;

class TagEditor : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged FINAL)
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged FINAL)
    // url -> number, bumped when its cover changes (part of the image urls)
    Q_PROPERTY(QVariantMap revisions READ revisions NOTIFY revisionsChanged FINAL)

public:
    TagEditor(Library *library, MpvPlayer *player, QObject *parent = nullptr);
    ~TagEditor() override;

    bool busy() const { return m_busy; }
    double progress() const { return m_progress; }
    QVariantMap revisions() const { return m_revisions; }

    // {path, url, kind ("audio"/"video"), format, writable, coverInFile,
    //  hasCover, fields: {title, artist, …}, others: [{key, value}]}
    Q_INVOKABLE QVariantMap read(const QString &url) const;
    // saves into every file of `urls`, one after the other:
    // `fields`: the details to set (an empty value removes one; the ones not
    //           given stay as they are, so several files keep their titles);
    // `cover`: "" keep, "remove", or the url of an image;
    // `clearOthers`: also remove every other tag (comments, encoder…);
    // `removeKeys`: other tags to remove
    Q_INVOKABLE void save(const QVariantList &urls, const QVariantMap &fields, const QString &cover,
                          bool clearOthers, const QStringList &removeKeys = {});
    Q_INVOKABLE void cancel() { m_cancel = true; }
    Q_INVOKABLE QUrl pickImage() const;
    // asks the main window to open Get Info for `urls`
    Q_INVOKABLE void openEditor(const QVariantList &urls) { emit editorRequested(urls); }

    // the fields the editor shows for "audio" and "video"
    static QStringList fieldsFor(const QString &kind);

signals:
    void busyChanged();
    void progressChanged();
    void revisionsChanged();
    // each file saved: ok, and a short message for the interface
    void saved(const QString &url, bool ok, const QString &message);
    // all of them
    void allSaved(int ok, int failed, const QString &message);
    void editorRequested(const QVariantList &urls);

private:
    struct Pending { QString url; QVariantMap fields; QString coverMode; bool clearOthers; QStringList removeKeys; };
    void startNext();
    void itemDone(const QString &url, bool ok, const QString &message);
    void setItemProgress(double p);
    void finish(const QString &url, const QString &path, const QString &temp, bool ok, const QString &error,
                bool coverChanged);
public:
    // a file's picture is another: what shows it loads it again
    void bumpRevision(const QString &url);
private:
    void setBusy(bool busy);

    QList<Pending> m_queue;
    // the cover for every file of the queue (prepared once)
    QByteArray m_coverData;
    bool m_coverPng = false;
    int m_coverWidth = 0;
    int m_coverHeight = 0;
    int m_queueTotal = 0;
    int m_queueOk = 0;
    int m_queueFailed = 0;
    QString m_lastMessage;

    Library *m_library;
    MpvPlayer *m_player;
    QThreadPool m_pool;
    bool m_busy = false;
    double m_progress = 0;
    std::atomic<bool> m_cancel{false};
    QVariantMap m_revisions;
};
