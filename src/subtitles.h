// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - subtitles found on the web for what plays: from the add-ons that
// offer them (by IMDb id and the file's hash) and from OpenSubtitles.com
// (with the user's own API key). The one chosen is saved beside the video
// (or in the app's folder for a stream) and added to it.
#pragma once

#include <QObject>
#include <QVariantList>
#include <QVariantMap>

class Settings;
class MpvPlayer;
class Addons;
class Library;
class Details;

class Subtitles : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool searching READ searching NOTIFY changed FINAL)
    // [{language, lang, name, provider, downloads, hashMatch, hearingImpaired}],
    // the preferred languages first, then what matches the file
    Q_PROPERTY(QVariantList results READ results NOTIFY changed FINAL)
    // why there is nothing (empty while there is, or while it looks)
    Q_PROPERTY(QString status READ status NOTIFY changed FINAL)
    // a result is on its way (its index; -1 none)
    Q_PROPERTY(int downloading READ downloading NOTIFY changed FINAL)
    // what it was looked for as ("Film (2012)", "Show · S1 · E2")
    Q_PROPERTY(QString lookedFor READ lookedFor NOTIFY changed FINAL)
    // OpenSubtitles: a key is set / the account signed in
    Q_PROPERTY(bool openSubtitles READ openSubtitles NOTIFY accountChanged FINAL)
    Q_PROPERTY(QString account READ account NOTIFY accountChanged FINAL)
    Q_PROPERTY(bool signingIn READ signingIn NOTIFY accountChanged FINAL)

public:
    Subtitles(Settings *settings, MpvPlayer *player, Addons *addons, Library *library, Details *details,
              QObject *parent = nullptr);

    bool searching() const { return m_pending > 0; }
    QVariantList results() const;
    QString status() const { return m_status; }
    int downloading() const { return m_downloading; }
    QString lookedFor() const { return m_lookedFor; }
    bool openSubtitles() const;
    QString account() const;
    bool signingIn() const { return m_signingIn; }

    // for what plays; `query`: a title typed instead (OpenSubtitles only)
    Q_INVOKABLE void search(const QString &query = QString());
    // downloads it, saves it and turns it on
    Q_INVOKABLE void choose(int index);
    Q_INVOKABLE void signIn(const QString &user, const QString &password);
    Q_INVOKABLE void signOut();

    // the OpenSubtitles hash of a file (its size and its first and last 64 KB)
    static QString fileHash(const QString &path, qint64 *size = nullptr);

signals:
    void changed();
    void accountChanged();
    void added(const QString &language);
    void failed(const QString &why);
    void signInFailed(const QString &why);

private:
    struct Context
    {
        QString type;      // "movie", "series" or "" (unknown)
        QString imdb;      // tt…
        int tmdbId = 0;
        QString title;
        int year = 0;
        int season = 0;
        int episode = 0;
        QString hash;
        qint64 size = 0;
        QString filename;
        QString localPath; // a file of this computer
        QString query;     // typed
    };
    Context context(const QString &query) const;
    void searchOpenSubtitles(const Context &c, int serial);
    void addResults(const QVariantList &list, int serial);
    void finishSource(int serial);
    void save(const QVariantMap &result, const QByteArray &data);
    QStringList apiHeaders(bool json) const;
    QString apiBase() const;
    // the languages asked for, as QLocale languages (the user's, else the system's and English)
    QList<int> wantedLanguages() const;
    int languageRank(int language) const;

    Settings *m_settings;
    MpvPlayer *m_player;
    Addons *m_addons;
    Library *m_library;
    Details *m_details;
    QVariantList m_results;  // with what it takes to download each
    QString m_status;
    QString m_lookedFor;
    Context m_context;
    int m_pending = 0;
    int m_serial = 0;
    int m_addonRequest = -1;
    int m_downloading = -1;
    bool m_signingIn = false;
};
