// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The words of the song playing, from what the user already has: an .lrc (or
// .txt) file beside it, or the ones kept inside it. Nothing is asked of anyone.
#pragma once

#include <QObject>
#include <QVariantList>

class MpvPlayer;

class Lyrics : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList lines READ lines NOTIFY changed FINAL)   // [{ t: seconds (-1: not timed), text }]
    Q_PROPERTY(bool timed READ timed NOTIFY changed FINAL)
    Q_PROPERTY(bool found READ found NOTIFY changed FINAL)

public:
    explicit Lyrics(MpvPlayer *player, QObject *parent = nullptr);
    QVariantList lines() const { return m_lines; }
    bool timed() const { return m_timed; }
    bool found() const { return !m_lines.isEmpty(); }
    // the line sung at `seconds` (-1: none yet, or not timed)
    Q_INVOKABLE int lineAt(double seconds) const;

signals:
    void changed();

private:
    void read();
    void set(const QString &text);

    MpvPlayer *m_player;
    QString m_from; // what the ones here were read from
    QVariantList m_lines;
    QList<double> m_times;
    bool m_timed = false;
};
