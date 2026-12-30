// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a video on the web that opened as if it could not be moved through —
// its length grows as it loads, only what has loaded can be reached. Often it
// is only that its server does not say so: this asks it, with the same headers.
//   A file: whether it gives a piece from the middle when asked for one, although
//   it answered the first request whole (then it can be read from anywhere).
//   An HLS playlist: whether it is a film whose list lacks its last line
//   (#EXT-X-ENDLIST), and not a broadcast: then, copies of it with that line.
#pragma once

#include <QString>
#include <QStringList>
#include <QUrl>

#include <functional>

class QObject;

namespace StreamCheck {

// headers an add-on may have copied from a browser's request, that belong to that
// one request alone (its Range: every seek would start from there): left out
bool ofOneRequest(const QString &header);

// does it answer a piece out of the middle with that piece? And, when it answers with
// the whole, how long that is (-1: it does not say)
void pieces(const QString &url, const QStringList &headers, QObject *context, const std::function<void(bool gives, qint64 size)> &done);

// a playlist's text, read: exposed for the tests
struct Playlist
{
    bool hls = false, master = false, ended = false, vod = false, dated = false;
    qint64 sequence = 0;
    int segments = 0;
    double seconds = 0, target = 0;
    QString last;            // its last segment
    QStringList lists;       // a master's: its playlists, whole addresses
};
Playlist read(const QByteArray &text, const QUrl &base);
// the same playlist with whole addresses (`local`: other ones for some), and closed
QByteArray closed(const QByteArray &text, const QUrl &base, const QHash<QString, QString> &local, bool end);

// `done(file)`: a copy of the playlist to open in its place, in `folder`; "" when it
// is a broadcast, or fine as it is. `grew`: after all it was a broadcast that keeps
// all of itself from its beginning (its list has grown since)
void film(const QString &url, const QStringList &headers, const QString &folder, QObject *context,
          const std::function<void(const QString &file)> &done, const std::function<void()> &grew);

} // namespace StreamCheck
