// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "lyrics.h"
#include "mpvplayer.h"

#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QStringDecoder>
#include <QDateTime>
#include <QUrl>
#include <cmath>
#include <algorithm>

Lyrics::Lyrics(MpvPlayer *player, QObject *parent)
    : QObject(parent), m_player(player)
{
    connect(player, &MpvPlayer::metadataChanged, this, &Lyrics::read);
}

void Lyrics::read()
{
    const QUrl url = m_player->url();
    QString text, from;
    if (url.isLocalFile()) {
        // a file of its own, named as the song
        const QFileInfo song(url.toLocalFile());
        const QString base = song.path() + u'/' + song.completeBaseName();
        for (const char *end : {".lrc", ".LRC", ".txt"}) {
            const QFileInfo f(base + QLatin1String(end));
            if (!f.isFile() || f.size() > 512 * 1024)
                continue;
            from = f.filePath() + u'|' + QString::number(f.lastModified().toMSecsSinceEpoch());
            if (from == m_from)
                return;
            QFile file(f.filePath());
            if (!file.open(QIODevice::ReadOnly))
                continue;
            const QByteArray raw = file.readAll();
            // (UTF-8, or the old Western one)
            QStringDecoder utf8(QStringDecoder::Utf8);
            text = utf8(raw);
            if (utf8.hasError())
                text = QString::fromLatin1(raw);
            break;
        }
    }
    if (text.isEmpty() && !url.isEmpty()) {
        // inside the song ("lyrics", "lyrics-eng", "unsyncedlyrics"…)
        const QVariantMap tags = m_player->getProperty("metadata").toMap();
        for (auto it = tags.cbegin(); it != tags.cend(); ++it) {
            const QString key = it.key().toLower();
            if (key.startsWith(u"lyrics") || key.startsWith(u"unsyncedlyrics") || key.startsWith(u"syncedlyrics")) {
                const QString words = it.value().toString();
                if (words.size() > text.size())
                    text = words;
            }
        }
        from = url.toString() + u'|' + QString::number(qHash(text));
    }
    if (from == m_from)
        return;
    m_from = from;
    set(text);
}

void Lyrics::set(const QString &text)
{
    static const QRegularExpression stamp(QStringLiteral("\\[(\\d{1,3}):(\\d{1,2})(?:[.:](\\d{1,3}))?\\]"));
    static const QRegularExpression about(QStringLiteral("^\\s*\\[[a-zA-Z#]+:.*\\]\\s*$"));
    static const QRegularExpression word(QStringLiteral("<\\d{1,3}:\\d{1,2}(?:[.:]\\d{1,3})?>"));
    static const QRegularExpression shift(QStringLiteral("\\[offset:\\s*([+-]?\\d+)\\s*\\]"), QRegularExpression::CaseInsensitiveOption);
    const double later = shift.match(text).captured(1).toDouble() / 1000.0;
    struct Line { double t; QString text; };
    QList<Line> timed, plain;
    for (const QString &raw : text.split(QRegularExpression(QStringLiteral("\\r\\n|\\r|\\n")))) {
        if (about.match(raw).hasMatch())
            continue;
        QString words = raw;
        words.remove(stamp).remove(word);
        words = words.trimmed();
        bool any = false;
        for (auto it = stamp.globalMatch(raw); it.hasNext();) {
            const auto m = it.next();
            const QString part = m.captured(3);
            const double t = m.captured(1).toInt() * 60 + m.captured(2).toInt() + (part.isEmpty() ? 0 : part.toInt() / std::pow(10.0, part.size()));
            timed.append({std::max(0.0, t - later), words});
            any = true;
        }
        if (!any)
            plain.append({-1, words});
    }
    m_timed = timed.size() > 1;
    QList<Line> &use = m_timed ? timed : plain;
    if (m_timed)
        std::stable_sort(use.begin(), use.end(), [](const Line &a, const Line &b) { return a.t < b.t; });
    // (no empty lines at its ends)
    while (!use.isEmpty() && use.last().text.isEmpty())
        use.removeLast();
    while (!m_timed && !use.isEmpty() && use.first().text.isEmpty())
        use.removeFirst();
    m_lines.clear();
    m_times.clear();
    for (const Line &l : use.mid(0, 2000)) {
        m_lines << QVariantMap{{QStringLiteral("t"), l.t}, {QStringLiteral("text"), l.text}};
        m_times << l.t;
    }
    if (!m_timed)
        m_times.clear();
    emit changed();
}

int Lyrics::lineAt(double seconds) const
{
    return int(std::upper_bound(m_times.cbegin(), m_times.cend(), seconds + 0.15) - m_times.cbegin()) - 1;
}
