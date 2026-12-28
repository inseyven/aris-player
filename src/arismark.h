// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS's logo, the A with a rabbit's ears and play in it, drawn from the
// SVGs kept in the resources: image://arismark/logo[-<ears>] in its own
// colors, image://arismark/mono-<ink> in one ink (hex colors without '#').
// And the mark of the files (the installer's, the update's), a printed note
// with its round window: image://arismark/<paper>-<print>-<tape>-<sky>-
// <halo>-<sun>-<ground>[-s], "-s" the bolder drawing for small sizes.
#pragma once

#include <QQuickImageProvider>

class ArisMarkProvider : public QQuickImageProvider
{
public:
    ArisMarkProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};

// A few glyphs the icon font has none of, stroked from their SVG paths on a
// 24 × 24 grid: image://glyph/<name>-<hex color>[-<stroke ×10>] (the
// add-ons' piece, the rail's two sides).
class GlyphProvider : public QQuickImageProvider
{
public:
    GlyphProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};

// The paper of what plays (PlayerTicket.qml), printed: its notched outline
// and its stub, and engraved on them (music) waves, a frame and rays or (a
// video) waves and stars. image://ticket/<music|video>-<stub's hex>-<how
// much print, ×100>; 0: plain.
class TicketProvider : public QQuickImageProvider
{
public:
    TicketProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
