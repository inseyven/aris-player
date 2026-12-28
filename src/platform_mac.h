// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - macOS: the windows and the GPU, the system's way (platform_mac.mm)
#pragma once

#include <QRectF>
#include <QString>

class QWindow;

namespace MacPlatform {
// the GPU's name ("Apple M4 Max") and whether MetalFX can upscale on it
QString gpuName();
bool metalFxSupported();
// the title bar: no title (the traffic lights over the scene), no tabs
void prepareWindow(QWindow *window);
// the main window: a taller title bar (an empty unified toolbar), its
// traffic lights centered on the app's own top row (52 pt: 26 from the top)
void setTallTitleBar(QWindow *window);
// where the traffic lights are (the three together, from the window's top
// left, logical px; empty: none shown)
QRectF trafficLights(QWindow *window);
// the window's material: the system's blur behind it (macOS 26: Liquid Glass
// for the light one), or none. style as Platform::setWindowBackdrop's
void setBackdrop(QWindow *window, bool blur, bool dark, int style);
// the window's light or dark look (its traffic lights, its menus)
void setAppearance(QWindow *window, bool dark);
// the traffic lights shown or hidden (the player's controls hidden)
void setWindowButtonsShown(QWindow *window, bool shown);
// a double click on the title bar: what System Settings says (zoom,
// minimize or nothing)
void titleBarDoubleClicked(QWindow *window);
// how much brighter than white the window's screen can show (1: SDR only)
double edrPotential(QWindow *window);
// the window's own corner radius (logical px)
double windowCornerRadius();
}
