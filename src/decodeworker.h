// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Decoding away from the app: the frames of thumbnails, seek previews and the
// crop's samples, and what a file says of itself (tags, length, size), are
// read by FFmpeg in a helper process (this same program, run with
// --decode-worker), one per thread that asks. A file that breaks the decoder
// (a heap overrun in it ends a program at once, with nothing caught) ends the
// helper only: the file gets nothing, is not tried again this session, and
// the next request starts a new helper.
#pragma once

#include <QImage>
#include <QString>
#include <QVariantMap>

#include <atomic>

namespace DecodeWorker {
// in main(), first thing: run as the helper when asked to (returns true and
// sets `exitCode` then)
bool runIfAsked(int argc, char **argv, int *exitCode);
// a frame (see Thumbnailer::frameAt), decoded by a helper
QImage frameAt(const QString &path, double seconds, double fraction, int maxWidth,
               const std::atomic<bool> *cancel = nullptr);
// a file's tags and properties (see probeHere), read by a helper
QVariantMap probe(const QString &path);
}

// what the helper runs (library.cpp): title, artist, albumArtist, album,
// genre, track, disc, year, duration, width, height
QVariantMap probeHere(const QString &path);
