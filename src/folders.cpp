// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "folders.h"

#include <QCollator>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFileInfo>
#include <QProcess>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>

#include <algorithm>

static const QSet<QString> &videoExts()
{
    static const QSet<QString> s{
        "mkv", "mp4", "m4v", "mov", "avi", "webm", "ts", "m2ts", "mts", "wmv", "flv", "mpg", "mpeg",
        "3gp", "ogv", "vob", "divx", "rmvb", "asf", "f4v", "hevc", "y4m",
        "mk3d", "3g2", "m2t", "m2v", "mpe", "mpv", "mxf", "ogm", "qt", "rm", "tp", "trp", "wtv", "dvr-ms",
        "h264", "264", "h265", "265", "av1", "ivf", "amv", "evo", "nsv", "xvid"};
    return s;
}

static const QSet<QString> &audioExts()
{
    static const QSet<QString> s{
        "mp3", "flac", "m4a", "aac", "ogg", "oga", "opus", "wav", "alac", "ape", "wv", "wma", "mka",
        "dsf", "dff", "aiff", "aif", "mpc", "tta", "ac3", "dts", "eac3", "mid", "midi",
        "aifc", "amr", "au", "caf", "m4b", "m4r", "mp2", "mpa", "mp1", "ra", "spx", "tak", "thd",
        "truehd", "w64", "weba", "mlp", "snd", "dtshd"};
    return s;
}

QStringList Folders::videoExtensions() { QStringList l(videoExts().begin(), videoExts().end()); l.sort(); return l; }
QStringList Folders::audioExtensions() { QStringList l(audioExts().begin(), audioExts().end()); l.sort(); return l; }
QStringList Folders::playlistExtensions()
{
    return {QStringLiteral("m3u"), QStringLiteral("m3u8"), QStringLiteral("pls"), QStringLiteral("cue"), QStringLiteral("xspf")};
}

QString Folders::kindOf(const QString &suffix)
{
    const QString ext = suffix.toLower();
    if (videoExts().contains(ext))
        return QStringLiteral("video");
    if (audioExts().contains(ext))
        return QStringLiteral("audio");
    if (ext == u"m3u" || ext == u"m3u8" || ext == u"pls" || ext == u"cue" || ext == u"xspf")
        return QStringLiteral("playlist");
    return {};
}

Folders::Folders(QObject *parent)
    : QObject(parent)
{
}

static QVariantMap place(const QString &name, const QString &path, const QString &kind)
{
    return {{QStringLiteral("name"), name}, {QStringLiteral("path"), path}, {QStringLiteral("kind"), kind}};
}

QVariantList Folders::places() const
{
    QVariantList out;
    const struct { QStandardPaths::StandardLocation loc; const char *name; const char *kind; } user[] = {
        {QStandardPaths::HomeLocation, QT_TR_NOOP("Home"), "home"},
        {QStandardPaths::DesktopLocation, QT_TR_NOOP("Desktop"), "desktop"},
        {QStandardPaths::DownloadLocation, QT_TR_NOOP("Downloads"), "download"},
        {QStandardPaths::MoviesLocation, QT_TR_NOOP("Videos"), "video"},
        {QStandardPaths::MusicLocation, QT_TR_NOOP("Music"), "music"},
    };
    const QString home = QDir::homePath();
    for (const auto &u : user) {
        const QString path = QStandardPaths::writableLocation(u.loc);
        if (path.isEmpty() || !QFileInfo(path).isDir() || (u.loc != QStandardPaths::HomeLocation && path == home))
            continue;
        out.append(place(tr(u.name), QDir::cleanPath(path), QString::fromLatin1(u.kind)));
    }

#ifdef Q_OS_WIN
    for (const QFileInfo &drive : QDir::drives()) {
        const QString root = drive.absoluteFilePath();
        QStorageInfo info(root);
        QString label = info.isValid() ? info.displayName() : QString();
        const QString letter = root.left(2);
        label = (label.isEmpty() || label == root) ? letter : QStringLiteral("%1 (%2)").arg(label, letter);
        out.append(place(label, root, QStringLiteral("drive")));
    }
#else
    out.append(place(tr("Computer"), QStringLiteral("/"), QStringLiteral("drive")));
    for (const QStorageInfo &vol : QStorageInfo::mountedVolumes()) {
        const QString root = vol.rootPath();
        if (!vol.isValid() || !vol.isReady() || root == u"/")
            continue;
        // removable and user mounts: /run/media/<user>/<name>, /media/<user>/<name>, /mnt/<name>
        const qsizetype depth = root.count(QLatin1Char('/'));
        const bool userMount = (root.startsWith(u"/run/media/") && depth == 4)
                               || (root.startsWith(u"/media/") && depth <= 3)
                               || (root.startsWith(u"/mnt/") && depth == 2);
        if (!userMount)
            continue;
        QString name = vol.name();
        if (name.isEmpty())
            name = QFileInfo(root).fileName();
        out.append(place(name, root, QStringLiteral("drive")));
    }
#endif
    return out;
}

QVariantList Folders::entries(const QString &path) const
{
    QDir dir(path);
    if (!dir.exists())
        return {};

    QFileInfoList list = dir.entryInfoList(QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot | QDir::Readable);
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(list.begin(), list.end(), [&](const QFileInfo &a, const QFileInfo &b) {
        if (a.isDir() != b.isDir())
            return a.isDir();
        return collator.compare(a.fileName(), b.fileName()) < 0;
    });

    QVariantList out;
    for (const QFileInfo &fi : list) {
        if (fi.isHidden() || fi.fileName().startsWith(QLatin1Char('.')) || fi.fileName().startsWith(QLatin1Char('$')))
            continue;
        QString kind;
        if (fi.isDir()) {
            kind = QStringLiteral("folder");
        } else {
            kind = kindOf(fi.suffix());
            if (kind.isEmpty())
                continue;
        }
        out.append(QVariantMap{
            {QStringLiteral("name"), fi.isDir() ? fi.fileName() : fi.completeBaseName()},
            {QStringLiteral("path"), QDir::cleanPath(fi.absoluteFilePath())},
            {QStringLiteral("url"), QUrl::fromLocalFile(fi.absoluteFilePath())},
            {QStringLiteral("dir"), fi.isDir()},
            {QStringLiteral("kind"), kind},
            {QStringLiteral("ext"), fi.suffix().toUpper()},
            {QStringLiteral("size"), fi.isDir() ? -1.0 : double(fi.size())},
            {QStringLiteral("modified"), fi.lastModified()},
        });
    }
    return out;
}

QVariantList Folders::crumbs(const QString &path) const
{
    QVariantList out;
    QString p = QDir::cleanPath(path);
    while (!p.isEmpty()) {
        QFileInfo fi(p);
        QString name = fi.fileName();
        if (name.isEmpty()) // a root: "/" or "C:/"
            name = p.endsWith(QLatin1Char('/')) && p.size() > 1 ? p.chopped(1) : p;
        out.prepend(QVariantMap{{QStringLiteral("name"), name}, {QStringLiteral("path"), p}});
        const QString parent = parentOf(p);
        if (parent == p || parent.isEmpty())
            break;
        p = parent;
    }
    return out;
}

QList<QUrl> Folders::mediaIn(const QString &path) const
{
    QList<QUrl> out;
    for (const QVariant &v : entries(path)) {
        const QVariantMap m = v.toMap();
        const QString kind = m.value(QStringLiteral("kind")).toString();
        if (kind == u"video" || kind == u"audio")
            out.append(m.value(QStringLiteral("url")).toUrl());
    }
    return out;
}

QString Folders::parentOf(const QString &path) const
{
    QDir dir(path);
    if (dir.isRoot())
        return path;
    dir.cdUp();
    return QDir::cleanPath(dir.absolutePath());
}

bool Folders::exists(const QString &path) const
{
    return !path.isEmpty() && QFileInfo(path).isDir();
}

void Folders::reveal(const QString &path) const
{
#ifdef Q_OS_WIN
    // select the file in Explorer
    if (QFileInfo(path).isFile()) {
        QProcess explorer;
        explorer.setProgram(QStringLiteral("explorer.exe"));
        explorer.setNativeArguments(QStringLiteral("/select,\"%1\"").arg(QDir::toNativeSeparators(path)));
        explorer.startDetached();
        return;
    }
#endif
    const QFileInfo fi(path);
    QDesktopServices::openUrl(QUrl::fromLocalFile(fi.isFile() ? fi.absolutePath() : path));
}

QString Folders::localPath(const QUrl &url) const
{
    return url.isLocalFile() ? QDir::cleanPath(url.toLocalFile()) : QString();
}
