// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - native window hosting the mpv video output
#pragma once

#include <QObject>
#include <QSize>
#include <QTimer>
#include <QPointer>
#include <QRect>
#include <QWindow>

class MpvPlayer;

// mpv draws into a native child window of the main window. A native window
// is required for the D3D11 HDR swap chain and the GPU video processor; the
// controls are drawn by a transparent overlay window on top of it.
class VideoSurface : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool visible READ visible WRITE setVisible NOTIFY visibleChanged FINAL)

public:
    VideoSurface(MpvPlayer *player, QObject *parent = nullptr);

    void attach(QWindow *mainWindow);

    bool visible() const { return m_visible; }
    void setVisible(bool visible);

    // geometry in main window coordinates (logical pixels)
    // `radius` rounds the corners (mini player artwork)
    Q_INVOKABLE void setRect(qreal x, qreal y, qreal width, qreal height, qreal radius = 0);

signals:
    void visibleChanged();

private:
    void sync();
    void fitVideoWindow();

    MpvPlayer *m_player;
    QPointer<QWindow> m_main;
    QPointer<QWindow> m_window; // owned by the main window
    QRect m_rect;
    qreal m_radius = 0;
    QSize m_regionSize;
    qreal m_regionRadius = 0;
    QTimer m_refit; // fits mpv's window again once resizes settle
    bool m_visible = false;
};
