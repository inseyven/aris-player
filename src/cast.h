// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Play on a TV: what plays is sent to a device on the local network — a TV
// or receiver that speaks DLNA (UPnP AV), or a Chromecast / Google TV. The
// device fetches the video itself: a link from the web as it is, a file or
// a torrent through a small server of the app's own.
#pragma once

#include <QSet>
#include <QStringList>

#include <QObject>
#include <QTimer>
#include <QUrl>
#include <QVariant>

#include <atomic>
#include <memory>

class MpvPlayer;
class TorrentEngine;
class CastServer;
class CastLink;
class SsdpListener;
class QSettings;

class Cast : public QObject
{
    Q_OBJECT
    // the devices found: [{id, name, kind ("dlna", "chromecast"), model}]
    Q_PROPERTY(QVariantList devices READ devices NOTIFY devicesChanged FINAL)
    Q_PROPERTY(bool searching READ searching NOTIFY searchingChanged FINAL)
    // the device it plays on (empty: none), and its name
    Q_PROPERTY(QString device READ device NOTIFY stateChanged FINAL)
    Q_PROPERTY(QString deviceName READ deviceName NOTIFY stateChanged FINAL)
    Q_PROPERTY(QString deviceKind READ deviceKind NOTIFY stateChanged FINAL)
    // "connecting", "loading", "playing", "paused", "buffering", "ended", "error" (or "" when not casting)
    Q_PROPERTY(QString state READ state NOTIFY stateChanged FINAL)
    Q_PROPERTY(QString title READ title NOTIFY stateChanged FINAL)
    Q_PROPERTY(QString error READ error NOTIFY stateChanged FINAL)
    Q_PROPERTY(double time READ time NOTIFY timeChanged FINAL)
    Q_PROPERTY(double duration READ duration NOTIFY timeChanged FINAL)
    // what plays can be sent (a file, a link, a torrent: not a disc or a capture)
    Q_PROPERTY(bool canCast READ canCast NOTIFY canCastChanged FINAL)
    // TVs given by their address (for one that does not answer a search)
    Q_PROPERTY(QStringList hosts READ hosts NOTIFY hostsChanged FINAL)

public:
    Cast(MpvPlayer *player, TorrentEngine *torrents, QObject *parent = nullptr);
    ~Cast() override;

    QVariantList devices() const { return m_devices; }
    bool searching() const { return m_searching > 0; }
    QString device() const { return m_device.value(QStringLiteral("id")).toString(); }
    QString deviceName() const { return m_device.value(QStringLiteral("name")).toString(); }
    QString deviceKind() const { return m_device.value(QStringLiteral("kind")).toString(); }
    QString state() const { return m_state; }
    QString title() const { return m_title; }
    QString error() const { return m_error; }
    double time() const { return m_time; }
    double duration() const { return m_duration; }
    bool canCast() const;
    QStringList hosts() const { return m_hosts; }

    // a link on this computer for `source` (a file, a torrent), for the device
    QString serve(const QString &source, const QString &host);
    // (from the device's link)
    void setState(const QString &state, const QString &error = QString());
    void setTime(double time, double duration);

public slots:
    // looks for devices for a few seconds (the list grows as they answer)
    void discover();
    // what plays, on that device, from where it is (the player here pauses)
    void castTo(const QString &id);
    void togglePause();
    void seek(double seconds);
    void seekRelative(double seconds);
    // back here: the player continues where the device was
    void stop();
    // a TV by its address: asked directly now, and in every search after
    void addHost(const QString &address);
    void removeHost(const QString &host);

signals:
    void devicesChanged();
    void searchingChanged();
    void stateChanged();
    void timeChanged();
    void canCastChanged();
    void hostsChanged();
    // what asking `host` found (`text`: a sentence for the sheet)
    void hostChecked(const QString &host, bool answered, const QString &text);
    // a word for the player's OSD
    void message(const QString &text);

private:
    void addDevice(const QVariantMap &device);
    void searchDlna();
    void searchChromecast();
    void describeDlna(const QString &location);
    // SSDP's port, listened to once a search is made
    void listenForTvs();
    // a device's description address, heard or answered: described once
    void seen(const QString &location);
    static QSettings store();

    MpvPlayer *m_player;
    TorrentEngine *m_torrents;
    std::unique_ptr<CastServer> m_server;
    std::unique_ptr<CastLink> m_link;
    QVariantList m_devices;
    QVariantMap m_device;
    int m_searching = 0;
    QString m_state;
    QString m_title;
    QString m_error;
    double m_time = 0;
    double m_duration = 0;
    double m_startAt = 0;
    std::shared_ptr<std::atomic<bool>> m_alive = std::make_shared<std::atomic<bool>>(true);
    // a remux on its way to a DLNA TV: its address (without ?t=), where it
    // started, and its type
    bool m_remuxing = false;
    double m_offset = 0;
    QString m_remuxBase;
    QString m_castMime;
    QString m_subtitlesBase;
    std::shared_ptr<SsdpListener> m_ssdp;
    QSet<QString> m_described;
    QStringList m_hosts;
};
