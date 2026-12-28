// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - file system browsing for the Folders section, exposed as `Folders`
#pragma once

#include <QObject>
#include <QUrl>
#include <QVariantList>

class Folders : public QObject
{
    Q_OBJECT

public:
    explicit Folders(QObject *parent = nullptr);

    // starting points: user folders and drives / mounted volumes
    // [{ name, path, glyph-kind: "home"|"music"|"video"|"download"|"desktop"|"picture"|"drive" }]
    Q_INVOKABLE QVariantList places() const;
    // sub folders and playable files of `path`, folders first, natural order
    // [{ name, path, url, dir, kind: "folder"|"video"|"audio"|"playlist", ext, size, modified }]
    Q_INVOKABLE QVariantList entries(const QString &path) const;
    // breadcrumb of `path`: [{ name, path }] from the root
    Q_INVOKABLE QVariantList crumbs(const QString &path) const;
    // every playable file in `path` (not recursive), natural order
    Q_INVOKABLE QList<QUrl> mediaIn(const QString &path) const;
    Q_INVOKABLE QString parentOf(const QString &path) const;
    Q_INVOKABLE bool exists(const QString &path) const;
    Q_INVOKABLE void reveal(const QString &path) const; // show in the system file manager
    Q_INVOKABLE QString localPath(const QUrl &url) const; // "" for streams

    static QString kindOf(const QString &suffix);
    static QStringList videoExtensions();
    static QStringList audioExtensions();
    static QStringList playlistExtensions();
};
