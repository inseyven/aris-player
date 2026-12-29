// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Aris: the VPN this computer is connected to (any: the user's own, turned on
// in its own app), found among the network connections, so that the torrents
// go only through it (TorrentEngine).
//
// Aris does not connect it, nor change anything of it or of the computer's
// network. No address is ever written to the log.
#pragma once

#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantList>

class Settings;

class Vpn : public QObject
{
    Q_OBJECT
    // the ones connected: [{name, routed (the internet goes through it), mesh
    // (between one's own computers: not taken by itself)}]
    Q_PROPERTY(QVariantList connections READ connections NOTIFY changed FINAL)
    // the one the torrents go through ("": none now)
    Q_PROPERTY(QString current READ current NOTIFY changed FINAL)
    // the torrents may only go through it, and it is not there
    Q_PROPERTY(bool missing READ missing NOTIFY changed FINAL)

public:
    explicit Vpn(Settings *settings, QObject *parent = nullptr);

    QVariantList connections() const;
    QString current() const { return m_current; }
    bool missing() const;
    // its address, for the torrents' sockets ("": none now)
    QString address() const { return m_address; }
    // looked for now (and on, every moment, while it is needed or `shown`)
    Q_INVOKABLE void look();
    Q_INVOKABLE void setShown(bool shown);

    struct Connection
    {
        QString name;
        QString address;
        bool routed = false;
        bool mesh = false;
        bool operator==(const Connection &o) const
        { return name == o.name && address == o.address && routed == o.routed && mesh == o.mesh; }
    };
    // what a connection is, by its kind and its names (its adapter's too)
    enum Kind { NotVpn, IsVpn, IsMesh };
    static Kind kindOf(const QString &name, const QString &description, bool tunnel);
    // the one to use: the one chosen by name, or, on its own, the one the
    // internet goes through, or else the first that is not a mesh
    static const Connection *choose(const QList<Connection> &all, const QString &wanted);

signals:
    void changed();

private:
    static QList<Connection> find();
    void rearm();

    Settings *m_settings;
    QList<Connection> m_all;
    QString m_current;
    QString m_address;
    bool m_shown = false;
    QTimer m_timer;
};
