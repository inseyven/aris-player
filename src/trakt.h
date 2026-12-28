// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - Trakt: what is watched here is told to the user's Trakt account as
// it plays (scrobbling), and what was watched elsewhere marks the library's
// films and episodes. The user's own Trakt app (its client id and secret)
// signs in with a code typed on trakt.tv; nothing of it is in the program.
#pragma once

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QTimer>
#include <QUrl>
#include <QVariantMap>

#include <functional>

class Settings;
class MpvPlayer;
class Addons;
class Library;
class Details;

class Trakt : public QObject
{
    Q_OBJECT
    // the app's id and secret are set
    Q_PROPERTY(bool configured READ configured NOTIFY changed FINAL)
    Q_PROPERTY(bool connected READ connected NOTIFY changed FINAL)
    Q_PROPERTY(QString user READ user NOTIFY changed FINAL)
    // signing in: the code to type, and where
    Q_PROPERTY(QString code READ code NOTIFY changed FINAL)
    Q_PROPERTY(QString verifyUrl READ verifyUrl NOTIFY changed FINAL)
    Q_PROPERTY(bool syncing READ syncing NOTIFY changed FINAL)
    // what came of the last thing tried ("" when it went well)
    Q_PROPERTY(QString status READ status NOTIFY changed FINAL)
    // the last sync: when (ms since the epoch), and how many it marked
    Q_PROPERTY(double synced READ synced NOTIFY changed FINAL)
    Q_PROPERTY(int marked READ marked NOTIFY changed FINAL)

public:
    Trakt(Settings *settings, MpvPlayer *player, Addons *addons, Library *library, Details *details,
          QObject *parent = nullptr);

    bool configured() const;
    bool connected() const;
    QString user() const;
    QString code() const { return m_userCode; }
    QString verifyUrl() const { return m_verifyUrl; }
    bool syncing() const { return m_syncing > 0; }
    QString status() const { return m_status; }
    double synced() const;
    int marked() const { return m_marked; }

    Q_INVOKABLE void connectAccount();
    Q_INVOKABLE void cancelConnect();
    Q_INVOKABLE void disconnectAccount();
    // what was watched on Trakt marks the library (and the other way round
    // for what was marked here by hand)
    Q_INVOKABLE void syncNow();

signals:
    void changed();

private:
    QString base() const;
    QStringList headers(bool auth) const;
    void request(const QByteArray &method, const QString &path, const QJsonObject &body,
                 std::function<void(int, const QJsonDocument &)> done, bool auth = true);
    void poll();
    void fetchUser();
    void refreshIfNeeded(std::function<void()> then);
    void setStatus(const QString &s);
    // what plays, as Trakt names it ({} when it is not a film or an episode)
    QJsonObject itemOf(const QUrl &url) const;
    QJsonObject libraryItem(const QString &url) const;
    void scrobble(const QString &action);
    double progressNow() const;
    void pushMarks(const QStringList &urls, bool watched);
    void applyWatched(const QJsonArray &movies, const QJsonArray &shows);

    Settings *m_settings;
    MpvPlayer *m_player;
    Addons *m_addons;
    Library *m_library;
    Details *m_details;

    QString m_deviceCode;
    QString m_userCode;
    QString m_verifyUrl;
    QTimer m_pollTimer;
    qint64 m_pollUntil = 0;
    QString m_status;
    int m_syncing = 0;
    int m_marked = 0;
    bool m_applying = false;   // marks coming from Trakt (not told back)
    QTimer m_syncTimer;

    // scrobbling: the item playing and what was last said about it
    QJsonObject m_playing;
    QString m_playingUrl;
    QString m_said;            // "start", "pause" or "stop"
    double m_lastTime = 0;
    double m_lastDuration = 0;
};
