// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "streamcheck.h"

#include "http.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QHash>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QThreadPool>
#include <QTimer>

#include <algorithm>
#include <memory>

namespace StreamCheck {

bool ofOneRequest(const QString &header)
{
    static const QStringList those{QStringLiteral("range"), QStringLiteral("if-range"), QStringLiteral("host"), QStringLiteral("connection"),
                                   QStringLiteral("content-length"), QStringLiteral("transfer-encoding"), QStringLiteral("accept-encoding"),
                                   QStringLiteral("te"), QStringLiteral("if-none-match"), QStringLiteral("if-modified-since")};
    return those.contains(header.trimmed().toLower());
}

void pieces(const QString &url, const QStringList &headers, QObject *context, const std::function<void(bool, qint64)> &done)
{
    // (two bytes well past its beginning: "bytes=0-" is what some answer whole)
    QPointer<QObject> guard(context);
    QThreadPool::globalInstance()->start([url, asked = headers + QStringList{QStringLiteral("Range: bytes=65536-65537")}, guard, done] {
        qint64 got = 0, size = -1;
        QString error;
        // (the whole, when it comes instead, is not waited for)
        const int status = Http::fetch(url, asked, [&](const char *, qint64 n, qint64 total) {
            got += n;
            size = total;
            return got <= 2;
        }, &error, 12000);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [guard, done, gives = status == 206 && got == 2, size] {
            if (guard)
                done(gives, gives ? -1 : size);
        }, Qt::QueuedConnection);
    });
}

Playlist read(const QByteArray &text, const QUrl &base)
{
    Playlist p;
    static const QRegularExpression uri(QStringLiteral("URI=\"([^\"]+)\""));
    bool variant = false;
    for (QByteArray raw : text.split('\n')) {
        const QString line = QString::fromUtf8(raw).trimmed();
        if (line.startsWith(QLatin1String("#EXTM3U")))
            p.hls = true;
        else if (line.startsWith(QLatin1String("#EXT-X-STREAM-INF")))
            p.master = variant = true;
        else if (line.startsWith(QLatin1String("#EXT-X-MEDIA:"))) {
            const auto m = uri.match(line);
            if (m.hasMatch())
                p.lists << base.resolved(QUrl(m.captured(1))).toString();
        } else if (line.startsWith(QLatin1String("#EXT-X-ENDLIST")))
            p.ended = true;
        else if (line.startsWith(QLatin1String("#EXT-X-PLAYLIST-TYPE:")))
            p.vod = line.mid(21).trimmed() == u"VOD";
        else if (line.startsWith(QLatin1String("#EXT-X-PROGRAM-DATE-TIME")))
            p.dated = true;
        else if (line.startsWith(QLatin1String("#EXT-X-MEDIA-SEQUENCE:")))
            p.sequence = line.mid(22).trimmed().toLongLong();
        else if (line.startsWith(QLatin1String("#EXT-X-TARGETDURATION:")))
            p.target = line.mid(22).trimmed().toDouble();
        else if (line.startsWith(QLatin1String("#EXTINF:")))
            p.seconds += line.mid(8).section(QLatin1Char(','), 0, 0).toDouble();
        else if (!line.isEmpty() && !line.startsWith(QLatin1Char('#'))) {
            const QString whole = base.resolved(QUrl(line)).toString();
            if (variant) {
                p.lists << whole;
                variant = false;
            } else {
                ++p.segments;
                p.last = whole;
            }
        }
    }
    p.lists.removeDuplicates();
    return p;
}

QByteArray closed(const QByteArray &text, const QUrl &base, const QHash<QString, QString> &local, bool end)
{
    static const QRegularExpression uri(QStringLiteral("URI=\"([^\"]+)\""));
    const auto whole = [&](const QString &s) {
        const QString u = base.resolved(QUrl(s)).toString(QUrl::FullyEncoded);
        return local.value(base.resolved(QUrl(s)).toString(), u);
    };
    QByteArray out;
    for (const QByteArray &raw : text.split('\n')) {
        QString line = QString::fromUtf8(raw).trimmed();
        if (line.isEmpty())
            continue;
        if (!line.startsWith(QLatin1Char('#'))) {
            line = whole(line);
        } else {
            const auto m = uri.match(line);
            if (m.hasMatch() && !m.captured(1).startsWith(QLatin1String("data:")))
                line.replace(m.capturedStart(1), m.capturedLength(1), whole(m.captured(1)));
        }
        out += line.toUtf8() + '\n';
    }
    if (end && !out.contains("#EXT-X-ENDLIST"))
        out += "#EXT-X-ENDLIST\n";
    return out;
}

namespace {
using Got = std::function<void(const QByteArray &text, const QUrl &at)>;
// a playlist, and the address it ended at (its own addresses are said from there)
void fetch(const QString &url, const QStringList &headers, QObject *context, const Got &got, int hops = 5)
{
    QPointer<QObject> guard(context);
    Http::get(url, headers + QStringList{Http::ManualRedirects}, context, [=](int status, const QByteArray &body, const QString &error) {
        if (status >= 300 && status < 400 && hops > 0 && error.startsWith(QLatin1String("location:"))) {
            if (guard)
                fetch(error.mid(9), headers, guard, got, hops - 1);
            return;
        }
        got(status == 200 || status == 206 ? body : QByteArray(), QUrl(url));
    }, 8 * 1024 * 1024, 12000);
}

QString write(const QString &folder, const QString &name, const QByteArray &text)
{
    QDir().mkpath(folder);
    const QString path = folder + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(name.toUtf8(), QCryptographicHash::Sha1).toHex().left(16)) + QStringLiteral(".m3u8");
    QSaveFile f(path);
    return f.open(QIODevice::WriteOnly) && f.write(text) == text.size() && f.commit() ? path : QString();
}
} // namespace

void film(const QString &url, const QStringList &headers, const QString &folder, QObject *context, const std::function<void(const QString &)> &done,
          const std::function<void()> &grew)
{
    QPointer<QObject> guard(context);
    fetch(url, headers, context, [=](const QByteArray &text, const QUrl &at) {
        const Playlist top = read(text, at);
        if (!guard || !top.hls || (top.master && (top.lists.isEmpty() || top.lists.size() > 40))) {
            done({});
            return;
        }
        // every one of them closed, and what leads to them
        const auto make = [=] {
            if (!top.master) {
                done(write(folder, url, closed(text, at, {}, true)));
                return;
            }
            auto local = std::make_shared<QHash<QString, QString>>();
            auto left = std::make_shared<int>(int(top.lists.size()));
            for (const QString &one : top.lists)
                fetch(one, headers, guard, [=](const QByteArray &body, const QUrl &where) {
                    if (read(body, where).segments > 0) {
                        const QString file = write(folder, one, closed(body, where, {}, true));
                        if (!file.isEmpty())
                            local->insert(one, QUrl::fromLocalFile(file).toString(QUrl::FullyEncoded));
                    }
                    if (--*left == 0)
                        done(local->isEmpty() ? QString() : write(folder, url, closed(text, at, *local, false)));
                });
        };
        const auto judge = [=](const Playlist &p, const QString &where) {
            if (p.ended || p.segments == 0) {
                done({});
                return;
            }
            if (p.vod) {
                make();
                return;
            }
            // (a broadcast's list moves along: it begins later each time, and is a few
            // minutes long. One that is at its beginning and is long is taken for a film at
            // once — a broadcast's way would show the end of it — and looked at again
            // when a broadcast would have grown)
            if (p.sequence > 1 || p.seconds < 180) {
                done({});
                return;
            }
            make();
            const int wait = int(std::clamp(p.target, 3.0, 10.0) * 1000) + 700;
            QTimer::singleShot(wait, guard, [=] {
                fetch(where, headers, guard, [=](const QByteArray &again, const QUrl &now) {
                    const Playlist q = read(again, now);
                    // (by how many: its addresses can change with each asking)
                    if (q.segments > p.segments || q.sequence > p.sequence)
                        grew();
                });
            });
        };
        if (!top.master) {
            judge(top, url);
            return;
        }
        const QString first = top.lists.last();
        fetch(first, headers, guard, [=](const QByteArray &body, const QUrl &where) { judge(read(body, where), first); });
    });
}

} // namespace StreamCheck
