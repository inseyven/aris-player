// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "updater.h"
#include "settings.h"
#include "http.h"
#include "releasesig.h"
#ifdef Q_OS_MACOS
#include "codesign_mac.h"
#endif

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <functional>
#include <cstdio>
#include <thread>

namespace {

// the downloads: one folder per app (aris/, visiv/) in this repository; while
// it is private the app needs a read-only access key (Settings)
const char *kRepository = "inseyven/visiv-updates";
const char *kBranch = "main";
// the public page: its last release, for a copy with no access key
const char *kPublic = "https://github.com/inseyven/aris-player/releases/latest/download/";


} // namespace

Updater::Updater(Settings *settings, QObject *parent)
    : QObject(parent), m_settings(settings), m_cancel(std::make_shared<std::atomic<bool>>(false))
{
}

Updater::~Updater()
{
    m_cancel->store(true);
}

bool Updater::supported() const
{
#ifdef Q_OS_WIN
    return true;
#elif defined(Q_OS_LINUX)
    // the AppImage replaces itself (where it is, if that folder can be written)
    const QString image = appImagePath();
    return !image.isEmpty() && QFileInfo(QFileInfo(image).absolutePath()).isWritable();
#elif defined(Q_OS_MACOS)
    // ARIS.app replaces itself (in Applications, or wherever it was put)
    const QString bundle = macBundlePath();
    return !bundle.isEmpty() && QFileInfo(QFileInfo(bundle).absolutePath()).isWritable();
#else
    return false;
#endif
}

// Linux: the AppImage this copy runs from ("" when it runs otherwise)
QString Updater::appImagePath()
{
    const QString image = qEnvironmentVariable("APPIMAGE");
    return !image.isEmpty() && QFileInfo(image).isFile() ? image : QString();
}

// macOS: …/ARIS.app ("" when not run from an app bundle)
QString Updater::macBundlePath()
{
    QDir dir(QCoreApplication::applicationDirPath()); // ARIS.app/Contents/MacOS
    if (!dir.cdUp() || !dir.cdUp() || !dir.dirName().endsWith(QLatin1String(".app")))
        return {};
    return dir.absolutePath();
}

QString Updater::currentVersion() const
{
    return QStringLiteral(VISIV_VERSION);
}

bool Updater::newer(const QString &candidate, const QString &current)
{
    const QStringList a = candidate.split(QLatin1Char('.')), b = current.split(QLatin1Char('.'));
    for (int i = 0; i < std::max(a.size(), b.size()); ++i) {
        const int x = i < a.size() ? a.at(i).toInt() : 0, y = i < b.size() ? b.at(i).toInt() : 0;
        if (x != y)
            return x > y;
    }
    return false;
}

QString Updater::manifestUrl() const
{
    return fileUrl(QStringLiteral("latest.json"));
}

// with an access key, a private copy's own place (the contents API); without one,
// the public page
QString Updater::fileUrl(const QString &file) const
{
    // (testing the way updates install: ARIS_UPDATE_TEST=http://127.0.0.1:<port>
    // serves them from this computer. Only from here, and what it serves is
    // still checked as the real ones are: the manifest's signature, the files'
    // SHA-256, macOS: the app's signature)
    const QString test = qEnvironmentVariable("ARIS_UPDATE_TEST");
    if (test.startsWith(QLatin1String("http://127.0.0.1:")) || test.startsWith(QLatin1String("http://localhost:")))
        return test + QLatin1Char('/') + file;
    if (m_settings->updateToken().trimmed().isEmpty())
        return QLatin1String(kPublic) + file;
    return QStringLiteral("https://api.github.com/repos/%1/contents/%2/%3?ref=%4")
        .arg(QLatin1String(kRepository), QCoreApplication::applicationName().toLower(), file, QLatin1String(kBranch));
}

// the mpv runtime of this installation (its installer writes it)
QString Updater::installedRuntime() const
{
#ifdef Q_OS_WIN
    QSettings reg(QStringLiteral("HKEY_CURRENT_USER\\Software\\") + QCoreApplication::applicationName(), QSettings::NativeFormat);
    return reg.value(QStringLiteral("Runtime")).toString();
#else
    return {};
#endif
}

void Updater::setState(const QString &state, const QString &error)
{
    m_state = state;
    m_error = error;
    emit changed();
}

QString Updater::downloadDir()
{
    return QStandardPaths::writableLocation(QStandardPaths::TempLocation)
           + QLatin1Char('/') + QCoreApplication::applicationName() + QStringLiteral("-update");
}

void Updater::checkLater()
{
    if (!supported())
        return;
    // the installer of the last update, once it is done with
    QTimer::singleShot(30000, this, [] {
        if (QFileInfo::exists(downloadDir()))
            QDir(downloadDir()).removeRecursively();
    });
    if (!m_settings->autoUpdate())
        return;
    // every time the app opens (a new version is said in a note), and every
    // twelve hours while it stays open
    QTimer::singleShot(4000, this, [this] { check(false); });
    auto *again = new QTimer(this);
    again->setInterval(12 * 3600 * 1000);
    connect(again, &QTimer::timeout, this, [this] {
        if (m_settings->autoUpdate())
            check(false);
    });
    again->start();
}

void Updater::check(bool manual)
{
#if defined(Q_OS_WIN) || defined(Q_OS_LINUX) || defined(Q_OS_MACOS)
    if (m_state == QLatin1String("checking") || m_state == QLatin1String("downloading") || m_state == QLatin1String("installing"))
        return;
    // a modified copy is not updated from the official downloads (it would
    // not be itself any more, and it is not the author's to update)
    if (ReleaseSignature::instance() && ReleaseSignature::instance()->build() == QLatin1String("unofficial")) {
        setState(manual ? QStringLiteral("error") : QStringLiteral("idle"),
                 tr("This copy is not an official build, so it does not update itself. Download it again from its official page."));
        return;
    }
    setState(QStringLiteral("checking"));
    const QString url = manifestUrl();
    const QString sigUrl = fileUrl(QStringLiteral("latest.sig"));
    const QString token = m_settings->updateToken().trimmed();
    QStringList headers{QStringLiteral("Accept: application/vnd.github.raw+json"),
                        QStringLiteral("X-GitHub-Api-Version: 2022-11-28")};
    if (!token.isEmpty())
        headers << QStringLiteral("Authorization: Bearer ") + token;
    QPointer<Updater> self(this);
    auto cancel = m_cancel;
    std::thread([self, cancel, url, sigUrl, headers, manual, hasToken = !token.isEmpty()] {
        QByteArray body;
        QString error;
        const int status = Http::fetch(url, headers, [&](const char *data, qint64 n, qint64) {
            body.append(data, n);
            return !cancel->load() && body.size() < 1024 * 1024;
        }, &error);
        // its signature: what latest.json says (versions, files, their
        // SHA-256) is taken only if the author signed it
        QByteArray signature;
        bool signedOk = false;
        if (status == 200 && !cancel->load()) {
            QString sigError;
            const int sigStatus = Http::fetch(sigUrl, headers, [&](const char *data, qint64 n, qint64) {
                signature.append(data, n);
                return !cancel->load() && signature.size() < 4096;
            }, &sigError);
            signedOk = sigStatus == 200 && ReleaseSignature::verify(body, signature);
        }
        if (cancel->load())
            return;
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, status, body, error, manual, hasToken, signedOk] {
            if (!self)
                return;
            self->m_settings->setUpdateChecked(double(QDateTime::currentMSecsSinceEpoch()));
            if (status != 200) {
                QString why = status == 0 ? error
                            : (status == 401 || status == 403 || status == 404)
                              ? (hasToken ? tr("The access key does not open the downloads (%1).").arg(status)
                                          : tr("The download page has nothing here (%1). A private version needs its access key, below.").arg(status))
                              : tr("The server answered %1.").arg(status);
                // a silent check that finds nothing says nothing
                self->setState(manual ? QStringLiteral("error") : QStringLiteral("idle"), why);
                return;
            }
            if (!signedOk) {
                self->setState(manual ? QStringLiteral("error") : QStringLiteral("idle"),
                               tr("The update is not signed by its author, so it is not installed."));
                return;
            }
            const QJsonObject m = QJsonDocument::fromJson(body).object();
            const QJsonObject update = m.value(QStringLiteral("update")).toObject();
            const QJsonObject setup = m.value(QStringLiteral("setup")).toObject();
            self->m_latest = m.value(QStringLiteral("version")).toString();
            self->m_notes = m.value(QStringLiteral("notes")).toString();
            self->m_runtime = m.value(QStringLiteral("runtime")).toString();
            self->m_updateFile = update.value(QStringLiteral("file")).toString();
            self->m_updateHash = update.value(QStringLiteral("sha256")).toString();
            self->m_updateSize = qint64(update.value(QStringLiteral("size")).toDouble());
            self->m_setupFile = setup.value(QStringLiteral("file")).toString();
            self->m_setupHash = setup.value(QStringLiteral("sha256")).toString();
            self->m_setupSize = qint64(setup.value(QStringLiteral("size")).toDouble());
            self->m_full = self->m_updateFile.isEmpty() || self->installedRuntime() != self->m_runtime;
#ifdef Q_OS_LINUX
            // Linux: the whole AppImage (its entry in the same signed manifest)
            const QJsonObject image = m.value(QStringLiteral("appimage")).toObject();
            self->m_setupFile = image.value(QStringLiteral("file")).toString();
            self->m_setupHash = image.value(QStringLiteral("sha256")).toString();
            self->m_setupSize = qint64(image.value(QStringLiteral("size")).toDouble());
            // (always the whole file, but no "full installer" to tell of)
            self->m_full = false;
#endif
#ifdef Q_OS_MACOS
            // macOS: the whole ARIS.app, zipped (its entry in the same signed manifest)
            const QJsonObject app = m.value(QStringLiteral("mac")).toObject();
            self->m_setupFile = app.value(QStringLiteral("file")).toString();
            self->m_setupHash = app.value(QStringLiteral("sha256")).toString();
            self->m_setupSize = qint64(app.value(QStringLiteral("size")).toDouble());
            self->m_full = false;
#endif
            if (self->m_latest.isEmpty() || self->m_setupFile.isEmpty()) {
                self->setState(manual ? QStringLiteral("error") : QStringLiteral("idle"), tr("The update information is incomplete."));
                return;
            }
            self->setState(newer(self->m_latest, self->currentVersion()) ? QStringLiteral("available") : QStringLiteral("current"));
        }, Qt::QueuedConnection);
    }).detach();
#else
    Q_UNUSED(manual);
#endif
}

void Updater::install()
{
#ifdef Q_OS_LINUX
    installAppImage();
#endif
#ifdef Q_OS_MACOS
    installMacApp();
#endif
#ifdef Q_OS_WIN
    if (m_state != QLatin1String("available") && m_state != QLatin1String("error"))
        return;
    if (m_latest.isEmpty() || !newer(m_latest, currentVersion())) {
        check(true);
        return;
    }
    const QString file = m_full ? m_setupFile : m_updateFile;
    const QString hash = (m_full ? m_setupHash : m_updateHash).toLower();
    const qint64 expected = m_full ? m_setupSize : m_updateSize;
    const QString dir = downloadDir();
    QDir().mkpath(dir);
    const QString target = dir + QLatin1Char('/') + file;
    const QString url = fileUrl(file);
    const QString token = m_settings->updateToken().trimmed();
    QStringList headers{QStringLiteral("Accept: application/vnd.github.raw+json"),
                        QStringLiteral("X-GitHub-Api-Version: 2022-11-28")};
    if (!token.isEmpty())
        headers << QStringLiteral("Authorization: Bearer ") + token;

    m_progress = 0;
    emit progressChanged();
    setState(QStringLiteral("downloading"));
    QPointer<Updater> self(this);
    auto cancel = m_cancel;
    std::thread([self, cancel, url, headers, target, hash, expected] {
        QFile out(target + QStringLiteral(".part"));
        QString error;
        int status = 0;
        QCryptographicHash sha(QCryptographicHash::Sha256);
        qint64 received = 0;
        int lastPercent = -1;
        if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            status = Http::fetch(url, headers, [&](const char *data, qint64 n, qint64 total) {
                if (out.write(data, n) != n)
                    return false;
                sha.addData(QByteArrayView(data, n));
                received += n;
                const qint64 all = total > 0 ? total : expected;
                const int percent = all > 0 ? int(received * 100 / all) : 0;
                if (percent != lastPercent) {
                    lastPercent = percent;
                    QMetaObject::invokeMethod(QCoreApplication::instance(), [self, percent] {
                        if (self) { self->m_progress = percent / 100.0; emit self->progressChanged(); }
                    }, Qt::QueuedConnection);
                }
                return !cancel->load();
            }, &error);
            out.close();
        } else {
            error = QStringLiteral("cannot write %1").arg(out.fileName());
        }
        if (cancel->load())
            return;
        const QString got = QString::fromLatin1(sha.result().toHex());
        // nothing runs unless it is exactly the file the manifest names
        bool ok = status == 200 && !hash.isEmpty() && got == hash && (expected <= 0 || received == expected);
        if (status == 200 && !ok)
            error = QStringLiteral("the file does not match (SHA-256)");
        else if (status != 200 && status != 0)
            error = QStringLiteral("HTTP %1").arg(status);
        if (ok) {
            QFile::remove(target);
            ok = QFile::rename(target + QStringLiteral(".part"), target);
            if (!ok)
                error = QStringLiteral("cannot place %1").arg(target);
        } else {
            QFile::remove(target + QStringLiteral(".part"));
        }
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, ok, error, target] {
            if (!self)
                return;
            if (!ok) {
                self->setState(QStringLiteral("error"), tr("The download failed: %1").arg(error));
                return;
            }
            self->m_settings->sync();
            self->setState(QStringLiteral("installing"));
            // silent; it waits for this copy to leave (its process, by
            // number: one opened meanwhile is not closed), installs, and opens
            // the app again
            if (!QProcess::startDetached(target, {QStringLiteral("/S"), QStringLiteral("/RELAUNCH"),
                                                  QStringLiteral("/PID=%1").arg(QCoreApplication::applicationPid())})) {
                self->setState(QStringLiteral("error"), tr("The installer did not start."));
                return;
            }
            emit self->quitRequested();
        }, Qt::QueuedConnection);
    }).detach();
#endif
}

#ifdef Q_OS_LINUX
// Linux: the new AppImage, downloaded beside this one and checked against the
// signed manifest, takes its place (its own name when this one was named by
// version, ARIS-0.7.20-x86_64.AppImage; else the same name, which shortcuts
// keep). The running copy goes on from its mount until it closes; the new
// one opens once it has.
void Updater::installAppImage()
{
    if (m_state != QLatin1String("available") && m_state != QLatin1String("error"))
        return;
    if (m_latest.isEmpty() || !newer(m_latest, currentVersion())) {
        check(true);
        return;
    }
    const QString current = appImagePath();
    if (current.isEmpty() || m_setupFile.isEmpty()) {
        setState(QStringLiteral("error"), tr("The update information is incomplete."));
        return;
    }
    const QFileInfo info(current);
    const QString file = m_setupFile;
    const QString hash = m_setupHash.toLower();
    const qint64 expected = m_setupSize;
    const QString target = info.fileName().contains(currentVersion())
                               ? info.absolutePath() + QLatin1Char('/') + file
                               : info.absoluteFilePath();
    const QString part = info.absolutePath() + QStringLiteral("/.") + file + QStringLiteral(".part");
    const QString url = fileUrl(file);
    const QString token = m_settings->updateToken().trimmed();
    QStringList headers{QStringLiteral("Accept: application/vnd.github.raw+json"),
                        QStringLiteral("X-GitHub-Api-Version: 2022-11-28")};
    if (!token.isEmpty())
        headers << QStringLiteral("Authorization: Bearer ") + token;

    m_progress = 0;
    emit progressChanged();
    setState(QStringLiteral("downloading"));
    QPointer<Updater> self(this);
    auto cancel = m_cancel;
    std::thread([self, cancel, url, headers, part, target, current, hash, expected] {
        QFile out(part);
        QString error;
        int status = 0;
        QCryptographicHash sha(QCryptographicHash::Sha256);
        qint64 received = 0;
        int lastPercent = -1;
        if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            status = Http::fetch(url, headers, [&](const char *data, qint64 n, qint64 total) {
                if (out.write(data, n) != n)
                    return false;
                sha.addData(QByteArrayView(data, n));
                received += n;
                const qint64 all = total > 0 ? total : expected;
                const int percent = all > 0 ? int(received * 100 / all) : 0;
                if (percent != lastPercent) {
                    lastPercent = percent;
                    QMetaObject::invokeMethod(QCoreApplication::instance(), [self, percent] {
                        if (self) { self->m_progress = percent / 100.0; emit self->progressChanged(); }
                    }, Qt::QueuedConnection);
                }
                return !cancel->load();
            }, &error);
            out.close();
        } else {
            error = QStringLiteral("cannot write %1").arg(out.fileName());
        }
        if (cancel->load()) {
            QFile::remove(part);
            return;
        }
        const QString got = QString::fromLatin1(sha.result().toHex());
        // nothing takes this one's place unless it is exactly the file the
        // signed manifest names
        bool ok = status == 200 && !hash.isEmpty() && got == hash && (expected <= 0 || received == expected);
        if (status == 200 && !ok)
            error = QStringLiteral("the file does not match (SHA-256)");
        else if (status != 200 && status != 0)
            error = QStringLiteral("HTTP %1").arg(status);
        if (ok) {
            QFile f(part);
            f.setPermissions(f.permissions() | QFileDevice::ExeOwner | QFileDevice::ExeGroup | QFileDevice::ExeOther
                             | QFileDevice::ReadGroup | QFileDevice::ReadOther);
            // (rename: in one step, over the old name or beside it)
            ok = ::rename(QFile::encodeName(part).constData(), QFile::encodeName(target).constData()) == 0;
            if (!ok)
                error = QStringLiteral("cannot place %1").arg(target);
            else if (target != current)
                QFile::remove(current);
        }
        if (!ok)
            QFile::remove(part);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, ok, error, target] {
            if (!self)
                return;
            if (!ok) {
                self->setState(QStringLiteral("error"), tr("The download failed: %1").arg(error));
                return;
            }
            self->m_settings->sync();
            self->setState(QStringLiteral("installing"));
            // the new one opens once this one has gone (one copy at a time)
            const QString wait = QStringLiteral("while kill -0 %1 2>/dev/null; do sleep 0.3; done; exec \"$0\"")
                                     .arg(QCoreApplication::applicationPid());
            if (!QProcess::startDetached(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), wait, target})) {
                self->setState(QStringLiteral("error"), tr("The new version did not start. Open it again from its file."));
                return;
            }
            emit self->quitRequested();
        }, Qt::QueuedConnection);
    }).detach();
}
#endif

#ifdef Q_OS_MACOS
// macOS: the new ARIS.app, zipped, downloaded and checked against the signed
// manifest, then unpacked and checked again (signed by Seyven, every file
// intact). Once this one has closed, it takes this one's place and opens.
void Updater::installMacApp()
{
    if (m_state != QLatin1String("available") && m_state != QLatin1String("error"))
        return;
    if (m_latest.isEmpty() || !newer(m_latest, currentVersion())) {
        check(true);
        return;
    }
    const QString current = macBundlePath();
    if (current.isEmpty() || m_setupFile.isEmpty()) {
        setState(QStringLiteral("error"), tr("The update information is incomplete."));
        return;
    }
    const QString file = m_setupFile;
    const QString hash = m_setupHash.toLower();
    const qint64 expected = m_setupSize;
    const QString dir = downloadDir();
    QDir(dir).removeRecursively();
    QDir().mkpath(dir);
    const QString zip = dir + QLatin1Char('/') + file;
    const QString unpacked = dir + QStringLiteral("/new");
    const QString url = fileUrl(file);
    const QString token = m_settings->updateToken().trimmed();
    QStringList headers{QStringLiteral("Accept: application/vnd.github.raw+json"),
                        QStringLiteral("X-GitHub-Api-Version: 2022-11-28")};
    if (!token.isEmpty())
        headers << QStringLiteral("Authorization: Bearer ") + token;

    m_progress = 0;
    emit progressChanged();
    setState(QStringLiteral("downloading"));
    QPointer<Updater> self(this);
    auto cancel = m_cancel;
    std::thread([self, cancel, url, headers, zip, unpacked, hash, expected] {
        QFile out(zip);
        QString error;
        int status = 0;
        QCryptographicHash sha(QCryptographicHash::Sha256);
        qint64 received = 0;
        int lastPercent = -1;
        if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            status = Http::fetch(url, headers, [&](const char *data, qint64 n, qint64 total) {
                if (out.write(data, n) != n)
                    return false;
                sha.addData(QByteArrayView(data, n));
                received += n;
                const qint64 all = total > 0 ? total : expected;
                const int percent = all > 0 ? int(received * 100 / all) : 0;
                if (percent != lastPercent) {
                    lastPercent = percent;
                    QMetaObject::invokeMethod(QCoreApplication::instance(), [self, percent] {
                        if (self) { self->m_progress = percent / 100.0; emit self->progressChanged(); }
                    }, Qt::QueuedConnection);
                }
                return !cancel->load();
            }, &error);
            out.close();
        } else {
            error = QStringLiteral("cannot write %1").arg(out.fileName());
        }
        if (cancel->load())
            return;
        const QString got = QString::fromLatin1(sha.result().toHex());
        bool ok = status == 200 && !hash.isEmpty() && got == hash && (expected <= 0 || received == expected);
        if (status == 200 && !ok)
            error = QStringLiteral("the file does not match (SHA-256)");
        else if (status != 200 && status != 0)
            error = QStringLiteral("HTTP %1").arg(status);
        QString app;
        if (ok) {
            // (ditto: the bundle as it was zipped, its links and attributes)
            ok = QProcess::execute(QStringLiteral("/usr/bin/ditto"), {QStringLiteral("-x"), QStringLiteral("-k"), zip, unpacked}) == 0;
            app = unpacked + QStringLiteral("/ARIS.app");
            if (!ok || !QFileInfo(app).isDir()) {
                ok = false;
                error = QStringLiteral("cannot unpack it");
            } else if (!MacCodeSign::signedBySeyven(app)) {
                ok = false;
                error = QStringLiteral("it is not signed by its author");
            }
        }
        QFile::remove(zip);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, ok, error, app] {
            if (!self)
                return;
            if (!ok) {
                self->setState(QStringLiteral("error"), tr("The download failed: %1").arg(error));
                return;
            }
            self->m_settings->sync();
            self->setState(QStringLiteral("installing"));
            // once this one has gone: the new one in its place (the old one
            // back if that fails), then opened
            const QString script = QStringLiteral(
                "while kill -0 %1 2>/dev/null; do sleep 0.3; done; "
                "old=\"$0\"; new=\"$1\"; bak=\"$old.previous\"; rm -rf \"$bak\"; "
                "if mv \"$old\" \"$bak\"; then if mv \"$new\" \"$old\"; then rm -rf \"$bak\"; else mv \"$bak\" \"$old\"; fi; fi; "
                "open \"$old\"").arg(QCoreApplication::applicationPid());
            if (!QProcess::startDetached(QStringLiteral("/bin/sh"), {QStringLiteral("-c"), script, macBundlePath(), app})) {
                self->setState(QStringLiteral("error"), tr("The new version did not start. Open it again from its file."));
                return;
            }
            emit self->quitRequested();
        }, Qt::QueuedConnection);
    }).detach();
}
#endif
