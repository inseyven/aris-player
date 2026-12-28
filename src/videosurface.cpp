// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "videosurface.h"
#include "mpvplayer.h"

#include <QTimer>

#include <cmath>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

VideoSurface::VideoSurface(MpvPlayer *player, QObject *parent)
    : QObject(parent)
    , m_player(player)
{
    m_refit.setSingleShot(true);
    m_refit.setInterval(150);
    connect(&m_refit, &QTimer::timeout, this, &VideoSurface::fitVideoWindow);
}

void VideoSurface::attach(QWindow *mainWindow)
{
    if (m_window)
        return;
    m_main = mainWindow;
    m_window = new QWindow(mainWindow);
    m_window->setFlag(Qt::WindowTransparentForInput, false);
    // mpv sizes its own window from the host at creation
    m_rect = QRect(QPoint(0, 0), mainWindow->size());
    m_window->setGeometry(m_rect);
    m_window->create();
    m_player->attachWindow(quintptr(m_window->winId()));
    // mpv creates its own child window once the video output starts
    connect(m_player, &MpvPlayer::tracksChanged, this, [this] { QTimer::singleShot(400, this, &VideoSurface::sync); });
    sync();
}

void VideoSurface::setVisible(bool visible)
{
    if (m_visible == visible)
        return;
    m_visible = visible;
    sync();
    emit visibleChanged();
}

void VideoSurface::setRect(qreal x, qreal y, qreal width, qreal height, qreal radius)
{
    const QRect rect(int(std::floor(x)), int(std::floor(y)), int(std::ceil(width)), int(std::ceil(height)));
    if (rect == m_rect && radius == m_radius)
        return;
    m_rect = rect;
    m_radius = radius;
    sync();
}

void VideoSurface::sync()
{
    if (!m_window)
        return;
    if (m_rect.isValid())
        m_window->setGeometry(m_rect);
    m_window->setVisible(m_visible && m_rect.isValid());
#ifdef Q_OS_WIN
    {
        HWND hwnd = reinterpret_cast<HWND>(m_window->winId());
        // disabled windows pass clicks to their parent: the scene below handles them
        // (mpv creates its own child window when the video output starts)
        EnableWindow(hwnd, FALSE);
        EnumChildWindows(hwnd, [](HWND child, LPARAM) -> BOOL { EnableWindow(child, FALSE); return TRUE; }, 0);
        const qreal dpr = m_main ? m_main->devicePixelRatio() : 1.0;
        // (a region only when it changes: setting one repaints the video)
        const QSize regionFor = m_radius > 0 && m_rect.isValid() ? m_rect.size() : QSize();
        if (regionFor != m_regionSize || m_radius != m_regionRadius) {
            m_regionSize = regionFor;
            m_regionRadius = m_radius;
            if (regionFor.isValid()) {
                const int w = int(std::ceil(m_rect.width() * dpr)), h = int(std::ceil(m_rect.height() * dpr));
                const int d = int(std::round(2 * m_radius * dpr));
                SetWindowRgn(hwnd, CreateRoundRectRgn(0, 0, w + 1, h + 1, d, d), TRUE); // the window owns the region
            } else {
                SetWindowRgn(hwnd, nullptr, TRUE);
            }
        }
        fitVideoWindow();
        // mpv resizes its window asynchronously from a hook; when several
        // resizes come quickly (library <-> player) the last one can be lost
        m_refit.start();
    }
#endif

    const qreal dpr = m_main ? m_main->devicePixelRatio() : 1.0;
    m_player->setDisplaySize(int(m_rect.width() * dpr), int(m_rect.height() * dpr));
}

// mpv's own window (a child of ours) always fills ours exactly
void VideoSurface::fitVideoWindow()
{
#ifdef Q_OS_WIN
    if (!m_window)
        return;
    HWND hwnd = reinterpret_cast<HWND>(m_window->winId());
    RECT client;
    if (!GetClientRect(hwnd, &client))
        return;
    for (HWND child = GetWindow(hwnd, GW_CHILD); child; child = GetWindow(child, GW_HWNDNEXT)) {
        RECT r;
        if (GetWindowRect(child, &r)) {
            MapWindowPoints(HWND_DESKTOP, hwnd, reinterpret_cast<POINT *>(&r), 2);
            if (r.left == 0 && r.top == 0 && r.right == client.right && r.bottom == client.bottom)
                continue;
        }
        SetWindowPos(child, nullptr, 0, 0, client.right, client.bottom,
                     SWP_ASYNCWINDOWPOS | SWP_NOACTIVATE | SWP_NOZORDER | SWP_NOOWNERZORDER);
    }
#endif
}
