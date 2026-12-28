// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A comic book archive (.cbz, a zip of pictures) read without unpacking it:
// its pictures in reading order, and one of them at a time. Stored or
// deflated entries (what comic archives use); no zip64, no encryption.
#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>
#include <QList>

namespace Cbz {

struct Entry
{
    QString name;
    quint16 method = 0;     // 0 stored, 8 deflated
    quint32 compressed = 0;
    quint32 size = 0;
    quint32 offset = 0;     // its local header
};

// the pictures of `path` (jpg, png, webp, gif, bmp), in natural order
// ("2.jpg" before "10.jpg"); empty when it is not an archive we can read
QList<Entry> pictures(const QString &path, QString *error = nullptr);
// everything in it (its folders left out), as it comes
QList<Entry> entries(const QString &path, QString *error = nullptr);
// one of them, whole (at most `limit` bytes)
QByteArray read(const QString &path, const Entry &entry, QString *error = nullptr, qint64 limit = 64 * 1024 * 1024);

// whether a file's name is a picture's
bool isPicture(const QString &name);
// "2" before "10", case ignored: how people number pages and chapters
bool naturalLess(const QString &a, const QString &b);

} // namespace Cbz
