// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "cbz.h"

#include <QCollator>
#include <QFile>
#include <QFileInfo>

#include <algorithm>
#include <zlib.h>

namespace Cbz {

namespace {

quint16 u16(const char *p) { return quint16(quint8(p[0]) | (quint8(p[1]) << 8)); }
quint32 u32(const char *p)
{
    return quint32(quint8(p[0])) | (quint32(quint8(p[1])) << 8) | (quint32(quint8(p[2])) << 16) | (quint32(quint8(p[3])) << 24);
}

} // namespace

bool isPicture(const QString &name)
{
    static const QStringList kinds{QStringLiteral("jpg"), QStringLiteral("jpeg"), QStringLiteral("png"), QStringLiteral("webp"),
                                   QStringLiteral("gif"), QStringLiteral("bmp")};
    return kinds.contains(QFileInfo(name).suffix().toLower());
}

bool naturalLess(const QString &a, const QString &b)
{
    static const QCollator collator = [] {
        QCollator c;
        c.setNumericMode(true);
        c.setCaseSensitivity(Qt::CaseInsensitive);
        return c;
    }();
    return collator.compare(a, b) < 0;
}

QList<Entry> entries(const QString &path, QString *error)
{
    QList<Entry> out;
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly)) {
        if (error)
            *error = QStringLiteral("cannot open");
        return out;
    }
    const qint64 size = f.size();
    // the end of the central directory: in the last 64 KB (and its comment)
    const qint64 tail = qMin<qint64>(size, 66000);
    f.seek(size - tail);
    const QByteArray end = f.read(tail);
    int at = -1;
    for (int i = end.size() - 22; i >= 0; --i)
        if (u32(end.constData() + i) == 0x06054b50) {
            at = i;
            break;
        }
    if (at < 0) {
        if (error)
            *error = QStringLiteral("not a zip archive");
        return out;
    }
    const quint16 count = u16(end.constData() + at + 10);
    const quint32 dirSize = u32(end.constData() + at + 12);
    const quint32 dirOffset = u32(end.constData() + at + 16);
    if (dirOffset == 0xffffffffu || qint64(dirOffset) + dirSize > size || dirSize > 64 * 1024 * 1024) {
        if (error)
            *error = QStringLiteral("archive too large or damaged");
        return out;
    }
    f.seek(dirOffset);
    const QByteArray dir = f.read(dirSize);
    int p = 0;
    for (int n = 0; n < count && p + 46 <= dir.size(); ++n) {
        const char *h = dir.constData() + p;
        if (u32(h) != 0x02014b50)
            break;
        Entry e;
        const quint16 flags = u16(h + 8);
        e.method = u16(h + 10);
        e.compressed = u32(h + 20);
        e.size = u32(h + 24);
        const quint16 nameLen = u16(h + 28), extraLen = u16(h + 30), commentLen = u16(h + 32);
        e.offset = u32(h + 42);
        if (p + 46 + nameLen > dir.size())
            break;
        const QByteArray raw = dir.mid(p + 46, nameLen);
        e.name = (flags & 0x800) ? QString::fromUtf8(raw) : QString::fromLatin1(raw);
        p += 46 + nameLen + extraLen + commentLen;
        // (folders, macOS' leftovers, encrypted or unusual entries left out)
        if (e.name.endsWith(QLatin1Char('/')) || e.name.contains(QLatin1String("__MACOSX")) || (flags & 1)
            || (e.method != 0 && e.method != 8) || QFileInfo(e.name).fileName().startsWith(QLatin1Char('.')))
            continue;
        out.append(e);
    }
    return out;
}

QList<Entry> pictures(const QString &path, QString *error)
{
    QList<Entry> out = entries(path, error);
    out.removeIf([](const Entry &e) { return !isPicture(e.name); });
    std::sort(out.begin(), out.end(), [](const Entry &a, const Entry &b) { return naturalLess(a.name, b.name); });
    return out;
}

QByteArray read(const QString &path, const Entry &e, QString *error, qint64 limit)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly) || !f.seek(e.offset)) {
        if (error)
            *error = QStringLiteral("cannot open");
        return {};
    }
    const QByteArray local = f.read(30);
    if (local.size() < 30 || u32(local.constData()) != 0x04034b50 || e.size > limit || e.compressed > limit) {
        if (error)
            *error = QStringLiteral("damaged entry");
        return {};
    }
    f.seek(qint64(e.offset) + 30 + u16(local.constData() + 26) + u16(local.constData() + 28));
    const QByteArray packed = f.read(e.compressed);
    if (e.method == 0)
        return packed;
    QByteArray out;
    out.resize(qsizetype(e.size));
    z_stream z{};
    if (inflateInit2(&z, -MAX_WBITS) != Z_OK)
        return {};
    z.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(packed.constData()));
    z.avail_in = uInt(packed.size());
    z.next_out = reinterpret_cast<Bytef *>(out.data());
    z.avail_out = uInt(out.size());
    const int r = inflate(&z, Z_FINISH);
    inflateEnd(&z);
    if (r != Z_STREAM_END) {
        if (error)
            *error = QStringLiteral("damaged entry");
        return {};
    }
    out.resize(qsizetype(z.total_out));
    return out;
}

} // namespace Cbz
