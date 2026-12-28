// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Studio, the creator's side of ARIS Estrenos: their add-on's figures and
// controls, asked from the add-on itself with this device's key (made on the
// add-on's admin page, kept in the system's credential store). Nothing of
// it goes through ARIS; uninstalling ARIS loses nothing but this device's
// link, made again from the admin page.
#pragma once

#include <QJsonObject>
#include <QObject>
#include <QUrl>
#include <QVariantMap>

class Addons;

class Studio : public QObject
{
    Q_OBJECT
    // this device is linked to a studio's add-on (Studio shows in the rail)
    Q_PROPERTY(bool linked READ linked NOTIFY linkedChanged FINAL)
    // the linked studios: [{addonId, addonUrl, name, device}] and the one shown
    Q_PROPERTY(QVariantList studios READ studios NOTIFY linkedChanged FINAL)
    Q_PROPERTY(QVariantMap current READ current NOTIFY linkedChanged FINAL)
    // a link to confirm: {studio, host, device}, {} none; or why it failed
    Q_PROPERTY(QVariantMap pendingLink READ pendingLink NOTIFY pendingLinkChanged FINAL)
    // Studio in the rail before any link (Settings › Studio): how to set up
    // an add-on, and its link pasted in
    Q_PROPERTY(bool shown READ shown WRITE setShown NOTIFY shownChanged FINAL)
    // looking around with example figures (nothing asked of any add-on)
    Q_PROPERTY(bool demo READ demo NOTIFY linkedChanged FINAL)
    // Studio has a place in the rail
    Q_PROPERTY(bool visible READ visible NOTIFY shownChanged FINAL)

public:
    explicit Studio(Addons *addons, QObject *parent = nullptr);

    bool linked() const { return !m_studios.isEmpty(); }
    bool shown() const { return m_shown; }
    void setShown(bool on);
    bool demo() const { return m_demo; }
    bool visible() const { return m_shown || m_demo || linked(); }
    QVariantList studios() const;
    QVariantMap current() const;
    QVariantMap pendingLink() const { return m_pendingLink; }

    // asks the current studio's add-on (GET, or PUT/POST/DELETE with a body):
    // the answer comes in `answered` with the number this returns
    Q_INVOKABLE int get(const QString &path);
    Q_INVOKABLE int send(const QString &method, const QString &path, const QVariantMap &body = QVariantMap());
    Q_INVOKABLE void select(const QString &addonId);
    // the add-on's admin page in the browser (its films, devices, data)
    Q_INVOKABLE void openAdmin();
    // this device's link taken away (from the add-on too, when it answers)
    Q_INVOKABLE void unlink();
    Q_INVOKABLE void acceptLink();
    Q_INVOKABLE void declineLink();
    // a screener's link, to send it on
    Q_INVOKABLE void copy(const QString &text);
    // a Studio link pasted in (aris://studio/link?…)
    Q_INVOKABLE void linkFrom(const QString &text);
    // the example studio, in and out
    Q_INVOKABLE void startDemo();
    Q_INVOKABLE void stopDemo();

    // aris://studio/link?addon=<manifest>&key=<key>
    bool handleLink(const QUrl &url);

signals:
    void linkedChanged();
    void shownChanged();
    void pendingLinkChanged();
    void answered(int request, const QVariant &data, const QString &error);
    void raise();
    // linked just now: Studio opens
    void opened();

private:
    struct Linked { QString addonId, addonUrl, name, device; };
    QString keyName(const QString &addonId) const { return QStringLiteral("ARIS/studio/") + addonId; }
    void load();
    void save() const;
    int request(const Linked &s, const QByteArray &method, const QString &path, const QByteArray &body);
    // the example studio's answers (studiodemo.cpp); its films' sales as changed
    QVariant demoAnswer(const QByteArray &method, const QString &path, const QVariantMap &body, QString *error);
    QVariantMap m_demoSales;
    bool m_shown = false;
    bool m_demo = false;

    Addons *m_addons;
    QList<Linked> m_studios;
    QString m_current;
    QVariantMap m_pendingLink;
    QString m_pendingKey;
    int m_next = 1;
};
