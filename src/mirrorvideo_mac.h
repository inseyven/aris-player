// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: VS mode's picture on macOS: a second mpv drawn into a layer of its
// own on the other monitor, made for that monitor (its EDR, its size), and
// what macOS knows of each monitor.
#pragma once

#include <QVariantMap>

class QScreen;
class QWindow;
struct mpv_handle;

class MirrorVideo
{
public:
    // (before the first file: mpv waits for it to draw)
    static MirrorVideo *create(QWindow *surface, mpv_handle *mpv);
    ~MirrorVideo();

    // HDR or not, and how bright that monitor goes right now: told to `mpv`
    void look(bool hdr);

    // over the whole monitor (above its menu bar and Dock), or a window on it
    static void place(QWindow *surface, QScreen *screen, bool full);
    // {hdr, bits, peak, black, white, boost}: peak and black as the monitor
    // declares them (0: not known); boost: how many times white it can show
    static void addLight(QVariantMap *info, QScreen *screen);

private:
    MirrorVideo() = default;
    struct Impl;
    Impl *d = nullptr;
};
