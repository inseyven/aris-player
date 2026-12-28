// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - video thumbnails (FFmpeg), with HDR to SDR tone mapping
#pragma once

#include <QImage>
#include <QQuickAsyncImageProvider>
#include <QString>
#include <QThreadPool>

#include <atomic>

namespace Thumbnailer {
// decodes the key frame at or before `seconds` (or `fraction` of the duration
// when seconds < 0) and scales it to fit `maxWidth`. `cancel` is polled.
QImage frameAt(const QString &path, double seconds, double fraction, int maxWidth,
               const std::atomic<bool> *cancel = nullptr);
// the same, in this process (what the decoding helper runs: see decodeworker.h)
QImage frameAtHere(const QString &path, double seconds, double fraction, int maxWidth,
                   const std::atomic<bool> *cancel = nullptr);
// the cover the user chose for a file ARIS could not write it into
QString coverOverridePath(const QString &path);
QImage coverOverride(const QString &path, int maxWidth = 0);
}

// image://visivthumb/<kind>/<seconds>/<url-encoded path>
//   kind "tile": cached on disk, `seconds` < 0 picks a frame at 15% of the duration
//   kind "seek": seek bar preview, memory only
class ThumbnailProvider : public QQuickAsyncImageProvider
{
public:
    ThumbnailProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

private:
    QThreadPool m_tiles; // library tiles: a few in parallel
    QThreadPool m_seek;  // seek previews: one at a time, stale ones are cancelled
};
