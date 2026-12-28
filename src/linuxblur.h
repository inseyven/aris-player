// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Linux: the desktop blurred behind a window, where the compositor offers it
// (KDE's KWin: org_kde_kwin_blur on Wayland, _KDE_NET_WM_BLUR_BEHIND_REGION
// on X11). Cut to the window's round corners, kept in step as it resizes.
#pragma once

#include <QObject>
#include <QPointer>
#include <QWindow>

class LinuxBlur : public QObject
{
public:
    // the compositor blurs behind windows (asked once)
    static bool available();
    // blur behind `window` (or not), cut to corners of `radius` logical px
    static void apply(QWindow *window, bool blur, qreal radius);

private:
    explicit LinuxBlur(QWindow *window);
    bool eventFilter(QObject *watched, QEvent *event) override;
    void update();
    void clear();

    QPointer<QWindow> m_window;
    bool m_blur = false;
    qreal m_radius = 0;
    void *m_wlBlur = nullptr;    // org_kde_kwin_blur
    void *m_wlSurface = nullptr; // the wl_surface it is for
};
