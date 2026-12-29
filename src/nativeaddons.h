// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS's own add-ons ("native"): a package — manifest.json, a script, its
// pictures — that runs inside ARIS. Each runs in a JavaScript engine of its
// own, on a thread of its own, with nothing of the computer in reach: no
// files, no programs, no other add-on, nothing of ARIS but what it is given
// — the web at the addresses its manifest names (said before it is added),
// a little storage and its settings of its own, and the answers it gives.
// A script that hangs is stopped; its links play only from the web (or a
// torrent's hash). They answer as the add-ons on the web do, at an address
// that never leaves the app (https://<id>.addon.aris.invalid/manifest.json),
// so everything that shows an add-on shows these.
#pragma once

#include <QHash>
#include <QSet>
#include <QJSValue>
#include <QJsonObject>
#include <QObject>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

#include <atomic>
#include <functional>

class InterfaceLanguage;
class QJSEngine;
class QThread;
class NativeApi;

// one add-on's script, on its own thread
class NativeHost : public QObject
{
    Q_OBJECT
public:
    struct Setup
    {
        QString id;
        QString script;
        QString scriptName;
        QString dataDir;
        QString language;
        QString version;    // its own (its manifest's)
        QString appVersion; // ARIS's
        QVariantMap settings;
        QStringList hosts;        // "example.com", "*.example.com"
        QStringList settingHosts; // settings whose address it may reach
        QStringList fileKeys;     // settings that are a file the user gives it
        bool anyHost = false;
        bool localNetwork = false;
        bool browser = false;     // aris.browser.render()
        QString name;             // its name, as the user sees it
    };
    explicit NativeHost(const Setup &setup);
    ~NativeHost() override;

    // (from the GUI thread: the watchdog's)
    qint64 busySince() const { return m_busySince.load(); }
    void interrupt();

public slots:
    void start();
    // `resource`: manifest, catalog, meta, stream, subtitles; `args` as JSON
    void call(int serial, const QString &resource, const QString &args);
    void setSettings(const QVariantMap &settings);

signals:
    void answered(int serial, int status, const QByteArray &body);
    void logged(const QString &line, bool error);

private:
    friend class NativeApi;
    bool allowed(const QUrl &url, QString *why, bool *byUser = nullptr) const { return allowedBy(m, url, why, byUser); }
    static bool allowedBy(const Setup &m, const QUrl &url, QString *why, bool *byUser = nullptr);
    // (a page waiting for the person: what it was asked waits too)
    void holdDeadlines(bool hold);
    int m_holds = 0;
    // into its script and back (the watchdog times what is in between)
    void enter();
    // false: it was stopped (what it owed, answered with that)
    bool leave();
    // a callback of its script, called (its error, logged)
    void callBack(const QJSValue &function, const QJSValueList &args);
    void finish(int serial, int status, const QByteArray &body);

    Setup m;
    QJSEngine *m_engine = nullptr;
    NativeApi *m_api = nullptr;
    QJSValue m_call;
    QString m_broken; // why its script does not run
    int m_depth = 0;
    std::atomic<qint64> m_busySince{0};
    QHash<int, QTimer *> m_deadlines;
};

class NativeAddons : public QObject
{
    Q_OBJECT
    // the packages there are: [{id, name, description, version, url, icon,
    //  permissions (what it may reach, in words), settings (their fields,
    //  with what is filled in), builtIn, folder (read from there: developer
    //  mode), error}]
    Q_PROPERTY(QVariantList packages READ packages NOTIFY changed FINAL)
    // what their scripts wrote lately: [{id, line, error, time}]
    Q_PROPERTY(QVariantList logLines READ logLines NOTIFY logged FINAL)
    // an add-on's file opened from outside, waiting for the add-ons' page
    Q_PROPERTY(QString pendingPackage READ pendingPackage NOTIFY packageOpened FINAL)
    // paused (safe mode): their scripts do not run, ARIS shows nothing of
    // them, until the person turns them back on
    Q_PROPERTY(QStringList paused READ paused NOTIFY changed FINAL)

public:
    NativeAddons(InterfaceLanguage *language, QObject *parent = nullptr);
    ~NativeAddons() override;

    static QString urlOf(const QString &id);
    static bool isNative(const QString &url);
    Q_INVOKABLE QString idOf(const QString &url) const;

    QVariantList packages() const;
    QVariantList logLines() const { return m_log; }

    // a folder with an add-on in it: {id, name, version, url, permissions}, or {error}
    Q_INVOKABLE QVariantMap inspectFolder(const QString &path) const;
    // read from that folder from now on (developer mode); "" or why not
    Q_INVOKABLE QString addFolder(const QString &path);
    // a folder's, no longer read
    Q_INVOKABLE void forgetFolder(const QString &id);
    // an add-on's file (.arise, or a .zip of its folder): unpacked into
    // ARIS's own folder, in place of the same add-on's older files:
    // {id, name, version, url, isNew, previous, older}, or {error}
    Q_INVOKABLE QVariantMap installPackage(const QString &path);
    // one installed so: its files gone (its settings stay)
    Q_INVOKABLE void removePackage(const QString &id);
    // one opened from outside (a double click on it): kept for the add-ons'
    // page, which takes it
    Q_INVOKABLE void openPackage(const QString &path);
    Q_INVOKABLE QString takePendingPackage();
    QString pendingPackage() const { return m_pendingPackage; }
    static QString installedDir();
    // its files read again and its script started anew
    Q_INVOKABLE void reload(const QString &id);

    // ---- safe mode ----
    QStringList paused() const;
    // every one paused (a start in safe mode)
    void pauseAll();
    // one paused by hand
    Q_INVOKABLE void pause(const QString &id);
    // one turned back on ("": all)
    Q_INVOKABLE void resume(const QString &id);
    // the add-ons running their script at this moment (their ids), from any
    // thread (the hang watch's: it waits a little, and gives up)
    static QByteArrayList busyNow();
    // the user's TMDB key (Settings › Details): given only to Aris's own
    // add-ons, in a setting of type "tmdb"; never kept in their files
    void setTmdbKey(const QString &key);
    Q_INVOKABLE void setSetting(const QString &id, const QString &key, const QVariant &value);
    // a file for one of its settings, chosen by the user and copied into its
    // own folder: "" (or not chosen), or why not
    Q_INVOKABLE QString chooseFile(const QString &id, const QString &key);
    Q_INVOKABLE void removeFile(const QString &id, const QString &key);

    // ---- its own tab ----
    // a page of it (`path`: "" its first; `args` what a button gave):
    // pageReady(request, page, error) answers. The page: {title, subtitle,
    // sections: [{type: hero | row | grid | chips | guide | text, …}]}, each
    // item {id, type, title, subtitle, image, badge, progress, start, end,
    // action}, an action {kind: open | play | page | link | call | settings, …}
    Q_INVOKABLE int page(const QString &url, const QString &path, const QVariantMap &args = {});
    // a button of it that asks its script (`name`, `args`): actionDone(request,
    // {action, message, refresh}, error)
    Q_INVOKABLE int action(const QString &url, const QString &name, const QVariantMap &args = {});
    // taken out of the add-ons (`url`): its script stopped, its settings and
    // what it stored deleted
    void forget(const QString &url);

signals:
    void changed();
    void logged();
    // what it answers may be different now (its settings, its script): the
    // add-on at `url` asked again
    void refreshed(const QString &url);
    void packageOpened();
    void pageReady(int request, const QVariantMap &page, const QString &error);
    void actionDone(int request, const QVariantMap &result, const QString &error);

private:
    struct Package
    {
        QString id;
        QString root;
        QString script;
        QString scriptName;
        QJsonObject manifest;
        bool builtIn = false;
        bool folder = false;
        bool installed = false; // (from its file, unpacked into installedDir)
        QString error;
    };
    bool answer(const QString &url, const std::function<void(int, const QByteArray &)> &reply);
    void dispatch(const QString &id, const QUrl &url, const std::function<void(int, const QByteArray &)> &reply);
    static Package read(const QString &root, QString *error);
    static QString validate(const QJsonObject &manifest);
    QString text(const QJsonValue &v) const; // in the interface's language
    QJsonObject manifestFor(const Package &p) const;
    QStringList permissionsOf(const Package &p) const;
    QVariantMap settingsOf(const QString &id) const;
    QJsonObject fileSetting(const QString &id, const QString &key) const;
    void saveSettings(const QString &id, const QVariantMap &values) const;
    QString dataDir(const QString &id) const;
    NativeHost *hostFor(const QString &id);
    void stopHost(const QString &id);
    void answered(int serial, int status, const QByteArray &body);
    static QByteArray safe(const QString &resource, const QByteArray &body, const std::function<bool(const QString &)> &homeOk);
    bool mayReachHome(const QString &id, const QString &host) const;
    QVariant tabOf(const Package &p) const;
    static QString asset(const QString &id, const QString &file);
    // a request of its tab's (a page, an action), answered by a signal
    int ask(const QString &url, const QString &resource, const QJsonObject &args);
    void saveFolders() const;
    void watch();

    InterfaceLanguage *m_language;
    QHash<QString, Package> m_packages;
    mutable QVariantList m_list; // packages(), until something changes
    mutable QString m_listedIn;
    QString m_tmdbKey;
    mutable bool m_listed = false;
    QSet<QString> m_paused;
    struct Running
    {
        QThread *thread = nullptr;
        NativeHost *host = nullptr;
    };
    QHash<QString, Running> m_hosts;
    QHash<int, std::function<void(int, const QByteArray &)>> m_replies;
    QHash<int, QString> m_resources;
    QHash<int, QJsonObject> m_manifests;
    int m_serial = 0;
    QTimer m_watchdog;
    QString m_pendingPackage;
    QVariantList m_log;
};
