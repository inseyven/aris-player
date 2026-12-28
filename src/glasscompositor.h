// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - the window's glass drawn by Windows 11's compositor: the desktop
// blurred behind the window (its host backdrop) on a window of our own,
// cut to the scene's round corners by an anti-aliased clip. The blur of the
// accent policy ignores a window's region there, so it showed as a square
// under corners rounder than the system's.
#pragma once

#include <QtGlobal>

#ifdef Q_OS_WIN
#include <windows.h>

#include <QString>

namespace GlassCompositor {

struct Glass;

// Windows 11, and it did not fail the last time it was tried
bool available();
// the backdrop on `hwnd` (a window without a redirection bitmap); nullptr
// when it cannot be had (`error` says why)
Glass *attach(HWND hwnd, QString *error);
// its size (physical pixels), the corners' radius and how much of it shows
void update(Glass *glass, int width, int height, float radius, float opacity);
void release(Glass *glass);

} // namespace GlassCompositor
#endif
