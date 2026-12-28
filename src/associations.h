// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - open videos, music and playlists with ARIS (file associations)
#pragma once

#include <QObject>
#include <QStringList>
#include <QVariantMap>

class Associations : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool registered READ registered NOTIFY changed FINAL)
    // ARIS opens videos and music (checked on the common types)
    Q_PROPERTY(bool isDefault READ isDefault NOTIFY changed FINAL)

public:
    explicit Associations(QObject *parent = nullptr);

    bool registered() const;
    bool isDefault() const;

    // registers ARIS for every media type it plays and makes it the default
    // player in one go. Where Windows does not let apps do that (Windows 11
    // with the newer protection), it opens ARIS's page in Settings instead.
    // Returns a short message for the interface.
    Q_INVOKABLE QString makeDefault();
    // the installer: refresh the registration (new paths), keep the user's
    // choices; types that opened with VLQD (the old name) open with ARIS
    void refreshRegistration();
    // aris:// links (a box office's checkout coming back, Studio's device
    // links) open ARIS: registered for this user at every start (Windows;
    // macOS declares it in its Info.plist, Linux in its .desktop file)
    static void registerLinks();
    Q_INVOKABLE void unregister();
    Q_INVOKABLE void refresh() { emit changed(); }
    // how many of the types ARIS plays open with it: {total, done, missing: [".ext"]}
    Q_INVOKABLE QVariantMap coverage() const;
    // the system's page for ARIS's defaults (Windows: "Set default" takes them all)
    Q_INVOKABLE void openSystemSettings() const;
    // Windows 11 with the newer protection: only Windows writes the choices
    Q_INVOKABLE bool windowsKeepsChoices() const;
    // there, Windows' own list of default apps: every type ARIS plays, applied
    // by Windows once, the next time one signs in (one can change them
    // afterwards). It asks for an administrator's permission. Returns a short
    // message for the interface.
    Q_INVOKABLE QString applyAtSignIn();

signals:
    void changed();

private:
    bool registerTypes();
    QString applyPolicy(bool *applied);
};
