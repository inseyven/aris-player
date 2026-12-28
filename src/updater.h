// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Updates (Windows; Linux: the AppImage, see installAppImage): the app reads `<app>/latest.json` in the downloads
// repository, and when there is a newer version it fetches its installer
// (the small update when this installation has the same mpv runtime, the
// full one otherwise), checks it against the manifest's SHA-256, runs it
// silently and leaves; the installer opens the app again.
#pragma once

#include <QObject>
#include <QPointer>
#include <atomic>
#include <memory>

class Settings;

class Updater : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool supported READ supported CONSTANT FINAL)
    // idle, checking, current, available, downloading, installing, error
    Q_PROPERTY(QString state READ state NOTIFY changed FINAL)
    Q_PROPERTY(QString currentVersion READ currentVersion CONSTANT FINAL)
    Q_PROPERTY(QString latestVersion READ latestVersion NOTIFY changed FINAL)
    Q_PROPERTY(QString notes READ notes NOTIFY changed FINAL)
    Q_PROPERTY(QString error READ error NOTIFY changed FINAL)
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged FINAL)
    // the download is the full installer (a new mpv runtime)
    Q_PROPERTY(bool full READ full NOTIFY changed FINAL)

public:
    explicit Updater(Settings *settings, QObject *parent = nullptr);
    ~Updater() override;

    bool supported() const;
    QString state() const { return m_state; }
    QString currentVersion() const;
    QString latestVersion() const { return m_latest; }
    QString notes() const { return m_notes; }
    QString error() const { return m_error; }
    double progress() const { return m_progress; }
    bool full() const { return m_full; }

    // looks for a newer version (`manual`: asked for, so "up to date" shows)
    Q_INVOKABLE void check(bool manual = true);
    // downloads, verifies and runs the installer, then asks the app to leave
    Q_INVOKABLE void install();
    // a while after the start, at most once a day, when allowed in Settings
    void checkLater();

    // newer than the running version ("0.10.2" > "0.9.9")
    static bool newer(const QString &candidate, const QString &current);

signals:
    void changed();
    void progressChanged();
    // the installer is running: the app should close
    void quitRequested();

private:
    void setState(const QString &state, const QString &error = QString());
    QString manifestUrl() const;
    QString fileUrl(const QString &file) const;
    QString installedRuntime() const;
    static QString downloadDir();
    // Linux: the AppImage this copy runs from, and its replacement by the new one
    static QString appImagePath();
#ifdef Q_OS_LINUX
    void installAppImage();
#endif
    // macOS: the ARIS.app this copy runs from, and its replacement
    static QString macBundlePath();
#ifdef Q_OS_MACOS
    void installMacApp();
#endif

    Settings *m_settings;
    QString m_state = QStringLiteral("idle");
    QString m_latest;
    QString m_notes;
    QString m_error;
    double m_progress = 0;
    bool m_full = false;
    // the manifest's entries for the update and the setup
    QString m_runtime;
    QString m_updateFile, m_updateHash, m_setupFile, m_setupHash;
    qint64 m_updateSize = 0, m_setupSize = 0;
    std::shared_ptr<std::atomic<bool>> m_cancel;
};
