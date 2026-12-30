// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "platform.h"
#ifdef Q_OS_MACOS
#include "platform_mac.h"
#endif
#ifdef Q_OS_LINUX
#include "linuxblur.h"
#endif
#include "glasscompositor.h"

#include <QMouseEvent>
#include <QQuickItem>
#include <QQuickWindow>

#include <QHash>
#include <QList>

#include <QAbstractNativeEventFilter>
#include <QFileDialog>
#include <QSet>
#include <QGuiApplication>
#include <QClipboard>
#include <QStandardPaths>
#include <QStyleHints>
#include <QCursor>
#include <QDesktopServices>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QScreen>
#include <QSettings>
#include <QQuickWindow>
#include <QTimer>

#ifdef Q_OS_WIN
#include <windows.h>
#include <dwmapi.h>
#include <algorithm>
#include <cmath>
#include <dxgi1_6.h>
#include <wrl/client.h>
using Microsoft::WRL::ComPtr;

#ifndef DWMWA_USE_IMMERSIVE_DARK_MODE
#define DWMWA_USE_IMMERSIVE_DARK_MODE 20
#endif
#ifndef DWMWA_WINDOW_CORNER_PREFERENCE
#define DWMWA_WINDOW_CORNER_PREFERENCE 33
#endif
#ifndef DWMWA_SYSTEMBACKDROP_TYPE
#define DWMWA_SYSTEMBACKDROP_TYPE 38
#endif

// the desktop blurred behind the window, through the (undocumented) accent
// policy: works on Windows 10 and 11 and, unlike the Windows 11 system
// backdrop, keeps blurring while the window is inactive. The scene draws the
// tint. A light blur (the old glass), or acrylic: a much stronger blur.
enum AccentState { ACCENT_DISABLED = 0, ACCENT_ENABLE_BLURBEHIND = 3, ACCENT_ENABLE_ACRYLICBLURBEHIND = 4 };
struct AccentPolicy { int state; int flags; DWORD gradientColor; int animationId; };
struct WindowCompositionAttribData { int attribute; void *data; SIZE_T size; };
enum AccentBlur { NoBlur = 0, LightBlur = 1, FrostedBlur = 2 };

static bool setAccentBlur(HWND hwnd, AccentBlur blur, bool dark)
{
    using SetWca = BOOL (WINAPI *)(HWND, WindowCompositionAttribData *);
    static const auto setWca = reinterpret_cast<SetWca>(
        GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetWindowCompositionAttribute"));
    if (!setWca)
        return false;
    // (acrylic needs a tint with some alpha, or it draws nothing on some
    // builds: the faintest one, the scene paints the real tint)
    const DWORD tint = dark ? 0x10342026 : 0x10DAE6F7;   // ABGR
    AccentPolicy policy{blur == FrostedBlur ? ACCENT_ENABLE_ACRYLICBLURBEHIND
                        : blur == LightBlur ? ACCENT_ENABLE_BLURBEHIND : ACCENT_DISABLED,
                        blur == FrostedBlur ? 2 : 0, blur == FrostedBlur ? tint : 0, 0};
    WindowCompositionAttribData data{19 /* WCA_ACCENT_POLICY */, &policy, sizeof(policy)};
    return setWca(hwnd, &data);
}

// keeps prepared windows non-layered and removes the native frame of main windows
class WindowFrameFilter : public QAbstractNativeEventFilter
{
public:
    QSet<HWND> plain;   // never WS_EX_LAYERED
    QSet<HWND> framed;  // native frame, client area covers the whole window
    // windows that keep their place over another one as it moves and resizes:
    // all of it, or a part (`rect`, physical pixels of its client area)
    struct Follower { HWND hwnd; QRect rect; };
    QHash<HWND, QList<Follower>> followers;
    QSet<HWND> clickThrough; // the pointer goes to what is below
    // windows with the acrylic accent (value: dark). While one is moved or
    // resized it takes the light blur: with acrylic the system lags behind
    // the pointer
    QHash<HWND, bool> frosted;
    // windows whose glass is a window of its own just below them, cut to
    // rounder corners than the system's (theirs are drawn by the scene and
    // transparent outside): the desktop blurred, the jagged edge of its
    // region a little inside the scene's smooth one
    // (Windows 11: the glass drawn by the compositor, cut by an anti-aliased
    // clip, `glass`; elsewhere the accent's blur, cut by the window's region)
    struct Backdrop { HWND hwnd = nullptr; qreal radius = 0; bool frosted = false; bool dark = false;
                      QSize size; int regionRadius = -1; int accent = -1; bool accentDark = false;
                      GlassCompositor::Glass *glass = nullptr; float opacity = 1; };
    static void destroyGlass(const Backdrop &b)
    {
        GlassCompositor::release(b.glass);
        DestroyWindow(b.hwnd);
    }
    QHash<HWND, Backdrop> backdrops;
    DWORD regionError = 0;   // (for the diagnostics)

    // windows with their own corners have their own shadow too: the system's
    // follows the window's rectangle (its corners would stand out, shadowed
    // around and clear inside), so it is off and a layered window just below
    // draws one around the round corners, cut out where the window lies
    struct Shadow { HWND hwnd = nullptr; qreal radius = 0; QSize size; UINT dpi = 0; bool active = true; };
    QHash<HWND, Shadow> shadows;

    static int shadowMargin(qreal scale) { return int(std::ceil((3.0 * 12.0 + 6.0 + 2.0) * scale)); }

    static void paintShadow(const Shadow &sh, const RECT &r, qreal scale)
    {
        const int w = r.right - r.left, h = r.bottom - r.top;
        const int m = shadowMargin(scale);
        const int W = w + 2 * m, H = h + 2 * m;
        if (w <= 0 || h <= 0)
            return;
        const float sigma = float(12.0 * scale), offsetY = float(6.0 * scale), strength = 0.4f;
        const float radius = float(std::min<qreal>(sh.radius * scale, std::min(w, h) / 2.0));
        const float cx = m + w / 2.0f, cy = m + h / 2.0f, hx = w / 2.0f, hy = h / 2.0f;
        const auto box = [&](float x, float y) {
            const float qx = std::fabs(x) - (hx - radius), qy = std::fabs(y) - (hy - radius);
            return std::hypot(std::max(qx, 0.0f), std::max(qy, 0.0f)) + std::min(std::max(qx, qy), 0.0f) - radius;
        };
        // a blurred copy of the window's shape a little lower, cut out where
        // the window itself lies (its glass is not to be darkened)
        const auto alphaAt = [&](int x, int y) -> quint32 {
            const float px = x + 0.5f - cx, py = y + 0.5f - cy;
            const float inside = box(px, py);
            if (inside < -0.5f)
                return 0;
            const float d = box(px, py - offsetY);
            float a = strength * 0.5f * std::erfc(d / (sigma * 1.41421356f));
            a *= std::clamp(inside + 0.5f, 0.0f, 1.0f);
            return quint32(std::clamp(a, 0.0f, 1.0f) * 255.0f + 0.5f) << 24; // premultiplied black
        };

        BITMAPINFO bi{};
        bi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
        bi.bmiHeader.biWidth = W;
        bi.bmiHeader.biHeight = -H; // top-down
        bi.bmiHeader.biPlanes = 1;
        bi.bmiHeader.biBitCount = 32;
        bi.bmiHeader.biCompression = BI_RGB;
        HDC screen = GetDC(nullptr);
        HDC dc = CreateCompatibleDC(screen);
        void *bits = nullptr;
        HBITMAP bitmap = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
        if (!bitmap || !bits) {
            DeleteDC(dc);
            ReleaseDC(nullptr, screen);
            return;
        }
        HGDIOBJ old = SelectObject(dc, bitmap);
        auto *px = static_cast<quint32 *>(bits);   // (a new section is all zeros)
        // where the corners' curves matter; elsewhere a row or a column repeats
        const int c = std::min({int(std::ceil(m + radius + offsetY + 2)), W / 2, H / 2});
        QVector<quint32> column(W), row(H);
        for (int x = 0; x < W; ++x)
            column[x] = alphaAt(x, H / 2);
        for (int y = 0; y < H; ++y)
            row[y] = alphaAt(W / 2, y);
        for (int y = 0; y < H; ++y) {
            quint32 *line = px + size_t(y) * W;
            const bool band = y < c || y >= H - c;
            if (band) {
                for (int x = 0; x < c; ++x)
                    line[x] = alphaAt(x, y);
                for (int x = W - c; x < W; ++x)
                    line[x] = alphaAt(x, y);
                const quint32 v = row[y];
                if (v)
                    std::fill(line + c, line + W - c, v);
            } else {
                std::copy(column.cbegin(), column.cbegin() + c, line);
                std::copy(column.cbegin() + (W - c), column.cend(), line + (W - c));
            }
        }
        POINT position{r.left - m, r.top - m};
        SIZE size{W, H};
        POINT origin{0, 0};
        BLENDFUNCTION blend{AC_SRC_OVER, 0, BYTE(sh.active ? 255 : 140), AC_SRC_ALPHA};
        UpdateLayeredWindow(sh.hwnd, screen, &position, &size, dc, &origin, 0, &blend, ULW_ALPHA);
        SelectObject(dc, old);
        DeleteObject(bitmap);
        DeleteDC(dc);
        ReleaseDC(nullptr, screen);
    }

    void syncShadow(HWND owner, bool repaint = false)
    {
        const auto it = shadows.find(owner);
        if (it == shadows.end() || !it->hwnd)
            return;
        Shadow &sh = *it;
        if (!IsWindowVisible(owner) || IsIconic(owner) || IsZoomed(owner)) {
            ShowWindow(sh.hwnd, SW_HIDE);
            return;
        }
        RECT r;
        if (!GetWindowRect(owner, &r))
            return;
        using GetDpiForWindowPtr = UINT (WINAPI *)(HWND);
        static const auto getDpi = reinterpret_cast<GetDpiForWindowPtr>(
            GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow"));
        const UINT dpi = getDpi ? getDpi(owner) : 96;
        const QSize size(r.right - r.left, r.bottom - r.top);
        const int m = shadowMargin(dpi / 96.0);
        if (repaint || size != sh.size || dpi != sh.dpi) {
            paintShadow(sh, r, dpi / 96.0);
            sh.size = size;
            sh.dpi = dpi;
        }
        // just below the window's glass (or the window)
        const auto glass = backdrops.constFind(owner);
        const HWND above = glass != backdrops.constEnd() && glass->hwnd && IsWindowVisible(glass->hwnd) ? glass->hwnd : owner;
        const bool topmost = GetWindowLongPtrW(owner, GWL_EXSTYLE) & WS_EX_TOPMOST;
        if (topmost != bool(GetWindowLongPtrW(sh.hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST))
            SetWindowPos(sh.hwnd, topmost ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        SetWindowPos(sh.hwnd, above, r.left - m, r.top - m, 0, 0,
                     SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
    }
    void setShadowActive(HWND owner, bool active)
    {
        const auto it = shadows.find(owner);
        if (it == shadows.end() || !it->hwnd || it->active == active)
            return;
        it->active = active;
        // (only how much of it shows changes)
        BLENDFUNCTION blend{AC_SRC_OVER, 0, BYTE(active ? 255 : 140), AC_SRC_ALPHA};
        UpdateLayeredWindow(it->hwnd, nullptr, nullptr, nullptr, nullptr, nullptr, 0, &blend, ULW_ALPHA);
    }

    // the glass's blur. A new accent can leave the window's region behind
    // (the glass then shows as a square under the round corners), so the
    // region is cut again after it
    void setGlassAccent(HWND owner, AccentBlur blur)
    {
        const auto it = backdrops.find(owner);
        if (it == backdrops.end() || !it->hwnd)
            return;
        if (it->accent == int(blur) && it->accentDark == it->dark)
            return;
        if (it->glass) {
            // (the compositor's blur is the frosted one; lighter, the desktop
            // shows through it a little)
            it->opacity = blur == FrostedBlur ? 1.0f : blur == LightBlur ? 0.6f : 0.0f;
            it->accent = int(blur);
            it->accentDark = it->dark;
            syncBackdrop(owner);
            return;
        }
        setAccentBlur(it->hwnd, blur, it->dark);
        it->accent = int(blur);
        it->accentDark = it->dark;
        it->regionRadius = -1;
        syncBackdrop(owner);
    }

    void syncBackdrop(HWND owner)
    {
        const auto it = backdrops.find(owner);
        if (it == backdrops.end() || !it->hwnd)
            return;
        Backdrop &b = *it;
        if (!IsWindowVisible(owner) || IsIconic(owner) || IsZoomed(owner)) {
            ShowWindow(b.hwnd, SW_HIDE);
            // (shown again: its region cut again)
            b.regionRadius = -1;
            return;
        }
        RECT r;
        if (!GetWindowRect(owner, &r))
            return;
        const int w = r.right - r.left, h = r.bottom - r.top;
        using GetDpiForWindowPtr = UINT (WINAPI *)(HWND);
        static const auto getDpi = reinterpret_cast<GetDpiForWindowPtr>(
            GetProcAddress(GetModuleHandleW(L"user32.dll"), "GetDpiForWindow"));
        const UINT dpi = getDpi ? getDpi(owner) : 96;
        if (b.glass) {
            // (its corners a hair inside the scene's own anti-aliased ones)
            GlassCompositor::update(b.glass, w, h, float(b.radius * dpi / 96.0 + 1.0), b.opacity);
        } else if (const int radius = qRound(b.radius * dpi / 96.0) + 2;
                   QSize(w, h) != b.size || radius != b.regionRadius) {
            HRGN region = CreateRoundRectRgn(0, 0, w + 1, h + 1, 2 * radius, 2 * radius);
            if (region && SetWindowRgn(b.hwnd, region, TRUE)) {
                b.size = QSize(w, h);
                b.regionRadius = radius;
            } else {
                regionError = GetLastError();
                if (region)
                    DeleteObject(region);
            }
        }
        // (an always-on-top window: its glass too, or it could not be just below it)
        const bool topmost = GetWindowLongPtrW(owner, GWL_EXSTYLE) & WS_EX_TOPMOST;
        if (topmost != bool(GetWindowLongPtrW(b.hwnd, GWL_EXSTYLE) & WS_EX_TOPMOST))
            SetWindowPos(b.hwnd, topmost ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
        SetWindowPos(b.hwnd, owner, r.left, r.top, w, h, SWP_NOACTIVATE | SWP_SHOWWINDOW | SWP_NOOWNERZORDER);
    }

    void placeFollower(HWND leader, const Follower &f, bool hiddenToo = false)
    {
        if ((!hiddenToo && !IsWindowVisible(f.hwnd)) || IsIconic(leader))
            return;
        RECT r;
        if (!GetWindowRect(leader, &r))
            return;
        if (!f.rect.isNull()) {
            POINT origin{0, 0};
            ClientToScreen(leader, &origin);
            r.left = origin.x + f.rect.x();
            r.top = origin.y + f.rect.y();
            r.right = r.left + f.rect.width();
            r.bottom = r.top + f.rect.height();
        }
        RECT current;
        GetWindowRect(f.hwnd, &current);
        if (EqualRect(&r, &current))
            return;
        SetWindowPos(f.hwnd, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top,
                     SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
    }
    void moveFollower(HWND leader)
    {
        const auto it = followers.constFind(leader);
        if (it == followers.constEnd())
            return;
        for (const Follower &f : *it)
            placeFollower(leader, f);
    }

    bool nativeEventFilter(const QByteArray &, void *message, qintptr *result) override
    {
        MSG *msg = static_cast<MSG *>(message);
        if (!plain.contains(msg->hwnd))
            return false;

        switch (msg->message) {
        case WM_STYLECHANGING:
            if (msg->wParam == WPARAM(GWL_EXSTYLE)) {
                auto *ss = reinterpret_cast<STYLESTRUCT *>(msg->lParam);
                ss->styleNew &= ~DWORD(WS_EX_LAYERED);
            }
            return false;
        case WM_ENTERSIZEMOVE:
            if (frosted.contains(msg->hwnd))
                setAccentBlur(msg->hwnd, LightBlur, frosted.value(msg->hwnd));
            if (backdrops.contains(msg->hwnd) && backdrops.value(msg->hwnd).frosted)
                setGlassAccent(msg->hwnd, LightBlur);
            return false;
        case WM_EXITSIZEMOVE:
            if (frosted.contains(msg->hwnd))
                setAccentBlur(msg->hwnd, FrostedBlur, frosted.value(msg->hwnd));
            if (backdrops.contains(msg->hwnd) && backdrops.value(msg->hwnd).frosted)
                setGlassAccent(msg->hwnd, FrostedBlur);
            return false;
        case WM_WINDOWPOSCHANGED:
            // its glass keeps its place just below it (moved, resized,
            // brought forward, shown or hidden)
            if (backdrops.contains(msg->hwnd))
                syncBackdrop(msg->hwnd);
            if (shadows.contains(msg->hwnd))
                syncShadow(msg->hwnd);
            return false;
        case WM_SIZE:
            // the windows over this one keep their place in the same step
            moveFollower(msg->hwnd);
            return false;
        case WM_MOVE:
            moveFollower(msg->hwnd);
            return false;
        case WM_NCCALCSIZE:
            if (!framed.contains(msg->hwnd))
                return false;
            // the client area is the whole window: no caption, no borders
            *result = 0;
            return true;
        case WM_GETMINMAXINFO:
            if (framed.contains(msg->hwnd)) {
                // maximize to the work area exactly (a framed window would
                // otherwise overhang the screen by its resize borders)
                HMONITOR monitor = MonitorFromWindow(msg->hwnd, MONITOR_DEFAULTTONEAREST);
                MONITORINFO mi{};
                mi.cbSize = sizeof(mi);
                if (GetMonitorInfoW(monitor, &mi)) {
                    auto *mmi = reinterpret_cast<MINMAXINFO *>(msg->lParam);
                    mmi->ptMaxPosition.x = mi.rcWork.left - mi.rcMonitor.left;
                    mmi->ptMaxPosition.y = mi.rcWork.top - mi.rcMonitor.top;
                    mmi->ptMaxSize.x = mi.rcWork.right - mi.rcWork.left;
                    mmi->ptMaxSize.y = mi.rcWork.bottom - mi.rcWork.top;
                }
            }
            return false; // Qt adds the minimum/maximum track sizes
        case WM_NCHITTEST:
            if (clickThrough.contains(msg->hwnd)) {
                *result = HTTRANSPARENT;
                return true;
            }
            if (framed.contains(msg->hwnd)) {
                // everything is client area; resizing is done by the scene
                *result = HTCLIENT;
                return true;
            }
            return false;
        case WM_NCACTIVATE:
            // (an inactive window's shadow is lighter, as the system's)
            if (shadows.contains(msg->hwnd))
                setShadowActive(msg->hwnd, msg->wParam != FALSE);
            if (framed.contains(msg->hwnd)) {
                // don't let DefWindowProc paint a frame; keep the activation change
                *result = DefWindowProcW(msg->hwnd, msg->message, msg->wParam, -1);
                return true;
            }
            return false;
        case WM_DESTROY:
            plain.remove(msg->hwnd);
            framed.remove(msg->hwnd);
            followers.remove(msg->hwnd);
            clickThrough.remove(msg->hwnd);
            frosted.remove(msg->hwnd);
            if (backdrops.contains(msg->hwnd)) {
                destroyGlass(backdrops.value(msg->hwnd));
                backdrops.remove(msg->hwnd);
            }
            if (shadows.contains(msg->hwnd)) {
                DestroyWindow(shadows.value(msg->hwnd).hwnd);
                shadows.remove(msg->hwnd);
            }
            for (QList<Follower> &list : followers)
                list.removeIf([hwnd = msg->hwnd](const Follower &f) { return f.hwnd == hwnd; });
            return false;
        default:
            return false;
        }
    }
};

static WindowFrameFilter *frameFilter()
{
    static WindowFrameFilter *filter = [] {
        auto *f = new WindowFrameFilter;
        QCoreApplication::instance()->installNativeEventFilter(f);
        return f;
    }();
    return filter;
}

// a window's glass, as a window of its own (see WindowFrameFilter::Backdrop):
// transparent (black in the extended frame), never active, the pointer passes
static LRESULT CALLBACK glassProc(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam)
{
    switch (message) {
    case WM_NCHITTEST:
        return HTTRANSPARENT;
    case WM_MOUSEACTIVATE:
        return MA_NOACTIVATE;
    case WM_NCACTIVATE:
        // always drawn as an active window's: the compositor shows a window's
        // host backdrop only while that window looks active, and this one is
        // never activated (it was blurred only while the pointer was pressed
        // on the window above)
        return DefWindowProcW(hwnd, WM_NCACTIVATE, TRUE, lParam);
    case WM_ERASEBKGND: {
        RECT r;
        GetClientRect(hwnd, &r);
        FillRect(reinterpret_cast<HDC>(wParam), &r, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
        return 1;
    }
    default:
        return DefWindowProcW(hwnd, message, wParam, lParam);
    }
}

// a window's shadow (see WindowFrameFilter::Shadow): layered, never active,
// the pointer passes
static HWND createShadowWindow()
{
    static ATOM cls = 0;
    const HINSTANCE instance = GetModuleHandleW(nullptr);
    if (!cls) {
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = glassProc;
        wc.hInstance = instance;
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        wc.lpszClassName = L"ARISWindowShadow";
        cls = RegisterClassExW(&wc);
        if (!cls)
            return nullptr;
    }
    HWND hwnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
                                L"ARISWindowShadow", L"", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, instance, nullptr);
    if (!hwnd)
        return nullptr;
    const int noFrame = DWMNCRP_DISABLED;
    DwmSetWindowAttribute(hwnd, DWMWA_NCRENDERING_POLICY, &noFrame, sizeof(noFrame));
    const BOOL yes = TRUE;
    DwmSetWindowAttribute(hwnd, DWMWA_TRANSITIONS_FORCEDISABLED, &yes, sizeof(yes));
    DwmSetWindowAttribute(hwnd, DWMWA_EXCLUDED_FROM_PEEK, &yes, sizeof(yes));
    return hwnd;
}

static HWND createGlassWindow(bool composition)
{
    static ATOM cls = 0;
    const HINSTANCE instance = GetModuleHandleW(nullptr);
    if (!cls) {
        WNDCLASSEXW wc{};
        wc.cbSize = sizeof(wc);
        wc.lpfnWndProc = glassProc;
        wc.hInstance = instance;
        wc.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
        wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
        wc.lpszClassName = L"ARISWindowGlass";
        cls = RegisterClassExW(&wc);
        if (!cls)
            return nullptr;
    }
    // (drawn by the compositor: no surface of its own under it)
    const DWORD ex = WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | (composition ? 0x00200000L /* WS_EX_NOREDIRECTIONBITMAP */ : 0);
    HWND hwnd = CreateWindowExW(ex, L"ARISWindowGlass", L"", WS_POPUP,
                                0, 0, 1, 1, nullptr, nullptr, instance, nullptr);
    if (!hwnd)
        return nullptr;
    if (!composition) {
        const MARGINS margins{-1, -1, -1, -1};
        DwmExtendFrameIntoClientArea(hwnd, &margins);
    }
    const int corner = 1; // DWMWCP_DONOTROUND: its region rounds it
    DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));
    const COLORREF noBorder = 0xFFFFFFFE;
    DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &noBorder, sizeof(noBorder));
    const int noFrame = DWMNCRP_DISABLED; // no shadow of its own (the window above has one)
    DwmSetWindowAttribute(hwnd, DWMWA_NCRENDERING_POLICY, &noFrame, sizeof(noFrame));
    const BOOL yes = TRUE;
    DwmSetWindowAttribute(hwnd, DWMWA_TRANSITIONS_FORCEDISABLED, &yes, sizeof(yes));
    DwmSetWindowAttribute(hwnd, DWMWA_EXCLUDED_FROM_PEEK, &yes, sizeof(yes));
    return hwnd;
}

static DWORD windowsBuild()
{
    using RtlGetVersionPtr = LONG (WINAPI *)(PRTL_OSVERSIONINFOW);
    HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
    if (!ntdll)
        return 0;
    auto rtlGetVersion = reinterpret_cast<RtlGetVersionPtr>(GetProcAddress(ntdll, "RtlGetVersion"));
    RTL_OSVERSIONINFOW info{};
    info.dwOSVersionInfoSize = sizeof(info);
    if (!rtlGetVersion || rtlGetVersion(&info) != 0)
        return 0;
    return info.dwBuildNumber;
}
#endif

Platform::Platform(QObject *parent)
    : QObject(parent)
{
    if (QClipboard *clipboard = QGuiApplication::clipboard())
        connect(clipboard, &QClipboard::dataChanged, this, &Platform::clipboardChanged);
#ifdef Q_OS_WIN
    const DWORD build = windowsBuild();
    m_systemBackdrop = build >= 22621;       // Windows 11 22H2: DWMWA_SYSTEMBACKDROP_TYPE
    m_backdropAvailable = build >= 17134;    // Windows 10 1803: blur accent policy
    // the system draws no blur with Settings › Personalization › Colors ›
    // Transparency effects off (the glass is then drawn solid), nor under Wine
    const QSettings personalize(QStringLiteral("HKEY_CURRENT_USER\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize"),
                                QSettings::NativeFormat);
    if (personalize.value(QStringLiteral("EnableTransparency"), 1).toInt() == 0)
        m_backdropAvailable = false;
    if (GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "wine_get_version"))
        m_backdropAvailable = false;
    // (pictures of the app made under Wine, for its page: see `showcase`)
    if (!showcase().isEmpty())
        m_backdropAvailable = true;

    ComPtr<IDXGIFactory1> factory;
    if (SUCCEEDED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) {
        ComPtr<IDXGIAdapter1> adapter;
        for (UINT i = 0; factory->EnumAdapters1(i, &adapter) != DXGI_ERROR_NOT_FOUND; ++i) {
            DXGI_ADAPTER_DESC1 desc;
            if (FAILED(adapter->GetDesc1(&desc)) || (desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE))
                continue;
            ComPtr<IDXGIOutput> output;
            const bool hasOutput = SUCCEEDED(adapter->EnumOutputs(0, &output));
            // the adapter driving the displays, or the first hardware adapter
            if (m_gpuVendor == 0 || hasOutput) {
                m_gpuVendor = desc.VendorId;
                m_gpuName = QString::fromWCharArray(desc.Description);
                if (hasOutput)
                    break;
            }
        }
    }
#endif
#ifdef Q_OS_LINUX
    // KWin blurs behind windows that ask (elsewhere the glass is drawn solid)
    m_backdropAvailable = LinuxBlur::available();
#endif
#ifdef Q_OS_MACOS
    // the system's blur and Liquid Glass behind the windows; MetalFX upscaling
    m_backdropAvailable = true;
    m_gpuName = MacPlatform::gpuName();
    m_metalFx = MacPlatform::metalFxSupported();
#endif
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    connect(QGuiApplication::styleHints(), &QStyleHints::colorSchemeChanged, this, &Platform::darkSystemThemeChanged);
#endif
}

bool Platform::darkSystemTheme() const
{
#if QT_VERSION >= QT_VERSION_CHECK(6, 5, 0)
    const auto scheme = QGuiApplication::styleHints()->colorScheme();
    if (scheme != Qt::ColorScheme::Unknown)
        return scheme == Qt::ColorScheme::Dark;
#endif
    return true;
}

void Platform::updateDisplay(QWindow *window)
{
    bool hdr = false;
#ifdef Q_OS_WIN
    if (window) {
        HMONITOR monitor = MonitorFromWindow(reinterpret_cast<HWND>(window->winId()), MONITOR_DEFAULTTONEAREST);
        ComPtr<IDXGIFactory1> factory;
        if (SUCCEEDED(CreateDXGIFactory1(IID_PPV_ARGS(&factory)))) {
            ComPtr<IDXGIAdapter1> adapter;
            for (UINT a = 0; !hdr && factory->EnumAdapters1(a, &adapter) != DXGI_ERROR_NOT_FOUND; ++a) {
                ComPtr<IDXGIOutput> output;
                for (UINT o = 0; adapter->EnumOutputs(o, &output) != DXGI_ERROR_NOT_FOUND; ++o) {
                    ComPtr<IDXGIOutput6> output6;
                    DXGI_OUTPUT_DESC1 desc;
                    if (SUCCEEDED(output.As(&output6)) && SUCCEEDED(output6->GetDesc1(&desc))
                        && desc.Monitor == monitor) {
                        hdr = desc.ColorSpace == DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020;
                        break;
                    }
                }
            }
        }
    }
#elif defined(Q_OS_MACOS)
    hdr = window && MacPlatform::edrPotential(window) > 1.05;
#else
    Q_UNUSED(window);
#endif
    if (hdr != m_hdrDisplay) {
        m_hdrDisplay = hdr;
        emit hdrDisplayChanged();
    }
}

void Platform::prepareWindow(QWindow *window, bool mainFrame)
{
#ifdef Q_OS_WIN
    if (!window)
        return;
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    WindowFrameFilter *filter = frameFilter();
    filter->plain.insert(hwnd);
    if (mainFrame)
        filter->framed.insert(hwnd);

    LONG_PTR exStyle = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    SetWindowLongPtrW(hwnd, GWL_EXSTYLE, exStyle & ~LONG_PTR(WS_EX_LAYERED));
    if (mainFrame) {
        // a real frame (hidden by WM_NCCALCSIZE): the system backdrop is only
        // drawn for framed windows. No WS_SYSMENU, so DWM draws no caption buttons.
        LONG_PTR style = GetWindowLongPtrW(hwnd, GWL_STYLE);
        style &= ~LONG_PTR(WS_POPUP | WS_SYSMENU);
        style |= WS_CAPTION | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX;
        SetWindowLongPtrW(hwnd, GWL_STYLE, style);
    }
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
#elif defined(Q_OS_MACOS)
    Q_UNUSED(mainFrame);
    if (window)
        MacPlatform::prepareWindow(window);
#else
    Q_UNUSED(window);
    Q_UNUSED(mainFrame);
#endif
}

void Platform::followWindow(QWindow *follower, QWindow *leader, const QRectF &rect)
{
#ifdef Q_OS_WIN
    if (!follower || !leader)
        return;
    const HWND l = reinterpret_cast<HWND>(leader->winId());
    const HWND f = reinterpret_cast<HWND>(follower->winId());
    const qreal dpr = leader->devicePixelRatio();
    const QRect physical = rect.isEmpty() ? QRect()
                                          : QRect(qRound(rect.x() * dpr), qRound(rect.y() * dpr),
                                                  qRound(rect.width() * dpr), qRound(rect.height() * dpr));
    WindowFrameFilter *filter = frameFilter();
    QList<WindowFrameFilter::Follower> &list = filter->followers[l];
    list.removeIf([f](const WindowFrameFilter::Follower &x) { return x.hwnd == f; });
    list.append({f, physical});
    filter->placeFollower(l, list.last(), true); // also while it is being shown
#else
    Q_UNUSED(follower);
    Q_UNUSED(leader);
    Q_UNUSED(rect);
#endif
}

void Platform::setClickThrough(QWindow *window)
{
#ifdef Q_OS_WIN
    if (window)
        frameFilter()->clickThrough.insert(reinterpret_cast<HWND>(window->winId()));
#else
    Q_UNUSED(window);
#endif
}

void Platform::setPointerHidden(QWindow *window, bool hidden)
{
    if (!window)
        return;
    if (hidden)
        window->setCursor(Qt::BlankCursor);
    else
        window->unsetCursor();
}

void Platform::setOwner(QWindow *window, QWindow *owner)
{
#ifdef Q_OS_WIN
    if (!window || !owner || !window->handle() || !owner->handle())
        return;
    const HWND w = reinterpret_cast<HWND>(window->winId());
    const HWND o = reinterpret_cast<HWND>(owner->winId());
    if (reinterpret_cast<HWND>(GetWindowLongPtrW(w, GWLP_HWNDPARENT)) != o)
        SetWindowLongPtrW(w, GWLP_HWNDPARENT, reinterpret_cast<LONG_PTR>(o));
    if (IsWindowVisible(w))
        SetWindowPos(w, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
#else
    Q_UNUSED(window);
    Q_UNUSED(owner);
#endif
}

void Platform::openReleases() const
{
    QDesktopServices::openUrl(QUrl(QStringLiteral("https://github.com/inseyven/VLQD/tree/aris-dist")));
}

void Platform::setOnTop(bool onTop)
{
    if (m_onTop == onTop)
        return;
    m_onTop = onTop;
    for (QWindow *w : QGuiApplication::topLevelWindows()) {
        if (w->type() == Qt::ToolTip || w->type() == Qt::Popup)
            continue;
#ifdef Q_OS_WIN
        // directly, so Qt does not recreate our customised native windows
        if (w->handle())
            SetWindowPos(reinterpret_cast<HWND>(w->winId()), onTop ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                         SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
#else
        w->setFlag(Qt::WindowStaysOnTopHint, onTop);
#endif
    }
    emit onTopChanged();
}

void Platform::centerWindow(QWindow *window)
{
    if (!window)
        return;
    QScreen *screen = window->screen() ? window->screen() : QGuiApplication::primaryScreen();
    // the screen under the cursor is where the user is looking
    if (QScreen *at = QGuiApplication::screenAt(QCursor::pos()))
        screen = at;
    if (!screen)
        return;
    const QRect avail = screen->availableGeometry();
    QSize size = window->size();
    size.setWidth(qMin(size.width(), int(avail.width() * 0.92)));
    size.setHeight(qMin(size.height(), int(avail.height() * 0.92)));
    window->setScreen(screen);
    window->setGeometry(QRect(avail.x() + (avail.width() - size.width()) / 2,
                              avail.y() + (avail.height() - size.height()) / 2,
                              size.width(), size.height()));
}

void Platform::fitToScreen(QWindow *window, bool fullScreen)
{
    if (!window)
        return;
    QScreen *screen = QGuiApplication::screenAt(window->geometry().center());
    if (!screen)
        screen = window->screen() ? window->screen() : QGuiApplication::primaryScreen();
    if (!screen)
        return;
    window->setScreen(screen);
    // (a pixel short: a window exactly the screen's size, before it is shown, is
    // taken by Wine, and by some drivers, for a game's exclusive full screen;
    // shown maximized or full screen it gets its exact size anyway)
    window->setGeometry((fullScreen ? screen->geometry() : screen->availableGeometry()).adjusted(0, 0, 0, -1));
}

void Platform::setMaximized(QWindow *window, bool maximized)
{
    if (!window)
        return;
#ifdef Q_OS_WIN
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    const bool zoomed = IsZoomed(hwnd);
    // (maximized Qt's way, over the work area: undone its way)
    if (!maximized && !zoomed && window->visibility() == QWindow::Maximized) {
        window->showNormal();
        return;
    }
    if (zoomed != maximized) {
        // without the system's zoom animation: it scales a snapshot of the
        // window as it was (the small picture over the screen for a moment,
        // before the first frame at the new size). The new size at once,
        // its first frame drawn before it is shown.
        BOOL off = TRUE;
        DwmSetWindowAttribute(hwnd, DWMWA_TRANSITIONS_FORCEDISABLED, &off, sizeof(off));
        ShowWindow(hwnd, maximized ? SW_MAXIMIZE : SW_RESTORE);
        if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
            // the scene at the new size, now (not on the next vsync)
            quick->update();
            QCoreApplication::sendPostedEvents(quick);
        }
        // minimizing and restoring from the taskbar animate as before
        QTimer::singleShot(400, window, [hwnd] {
            BOOL on = FALSE;
            DwmSetWindowAttribute(hwnd, DWMWA_TRANSITIONS_FORCEDISABLED, &on, sizeof(on));
        });
    }
#else
    if (maximized)
        window->showMaximized();
    else
        window->showNormal();
#endif
}

void Platform::setWindowRounded(QWindow *window, bool rounded)
{
#ifdef Q_OS_WIN
    if (!window)
        return;
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    const int corner = rounded ? 2 /* DWMWCP_ROUND */ : 1 /* DWMWCP_DONOTROUND */;
    DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));
    // the 1px DWM border is only wanted on a floating window
    const COLORREF border = rounded ? 0xFFFFFFFF /* DWMWA_COLOR_DEFAULT */ : 0xFFFFFFFE /* DWMWA_COLOR_NONE */;
    DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &border, sizeof(border));
#else
    Q_UNUSED(window);
    Q_UNUSED(rounded);
#endif
}

void Platform::setWindowCorners(QWindow *window, bool rounded, bool border)
{
#ifdef Q_OS_WIN
    if (!window)
        return;
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    const int corner = rounded ? 2 /* DWMWCP_ROUND */ : 1 /* DWMWCP_DONOTROUND */;
    DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, &corner, sizeof(corner));
    const COLORREF color = border ? 0xFFFFFFFF : 0xFFFFFFFE;
    DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &color, sizeof(color));
#else
    Q_UNUSED(window);
    Q_UNUSED(rounded);
    Q_UNUSED(border);
#endif
}

void Platform::setWindowBackdrop(QWindow *window, bool blur, bool dark, int style, qreal cornerRadius)
{
#ifdef Q_OS_WIN
    if (!window)
        return;
    HWND hwnd = reinterpret_cast<HWND>(window->winId());

    const bool plainWindow = window->visibility() == QWindow::Maximized || window->visibility() == QWindow::FullScreen;
    setWindowRounded(window, !plainWindow);
    const BOOL darkMode = dark;
    DwmSetWindowAttribute(hwnd, DWMWA_USE_IMMERSIVE_DARK_MODE, &darkMode, sizeof(darkMode));

    // style 1 (Windows 11 acrylic) needs the system backdrop; anything else uses the
    // blur-behind accent, which also stays while the window is inactive
    const bool systemAcrylic = blur && style == 1 && m_systemBackdrop;

    // rounder corners than the system's: drawn by the scene, transparent
    // outside, and the blur (if any) from a glass window just below
    const bool ownCorners = cornerRadius > 0 && !plainWindow;
    WindowFrameFilter *filter = frameFilter();
    const bool glassWindow = ownCorners && blur && !systemAcrylic;
    if (glassWindow && !filter->backdrops.value(hwnd).hwnd) {
        WindowFrameFilter::Backdrop b;
        if (GlassCompositor::available()) {
            b.hwnd = createGlassWindow(true);
            QString error;
            if (b.hwnd) {
                // (as an active window, from the start)
                SendMessageW(b.hwnd, WM_NCACTIVATE, TRUE, 0);
                b.glass = GlassCompositor::attach(b.hwnd, &error);
            }
            if (!b.glass) {
                note(QStringLiteral("backdrop: the compositor's glass failed (%1), the accent's instead").arg(error));
                if (b.hwnd)
                    DestroyWindow(b.hwnd);
                b.hwnd = nullptr;
            }
        }
        if (!b.hwnd)
            b.hwnd = createGlassWindow(false);
        if (b.hwnd)
            filter->backdrops.insert(hwnd, b);
        else
            note(QStringLiteral("backdrop: no glass window (%1)").arg(GetLastError()));
    }
    const bool useGlassWindow = glassWindow && filter->backdrops.value(hwnd).hwnd;
    if (!useGlassWindow && filter->backdrops.contains(hwnd)) {
        WindowFrameFilter::destroyGlass(filter->backdrops.value(hwnd));
        filter->backdrops.remove(hwnd);
    }

    // the whole window is "frame", so a system backdrop shows wherever the scene is
    // translucent (also keeps the DWM shadow when not blurring)
    MARGINS margins = blur || ownCorners ? MARGINS{-1, -1, -1, -1} : MARGINS{0, 0, 1, 0};
    const HRESULT hrFrame = DwmExtendFrameIntoClientArea(hwnd, &margins);

    HRESULT hrBackdrop = S_OK;
    if (m_systemBackdrop) {
        const int type = systemAcrylic ? 3 /* DWMSBT_TRANSIENTWINDOW */ : 1 /* DWMSBT_NONE */;
        hrBackdrop = DwmSetWindowAttribute(hwnd, DWMWA_SYSTEMBACKDROP_TYPE, &type, sizeof(type));
    }
    // style 2: acrylic through the accent (frosted, also while inactive)
    const AccentBlur wanted = !blur || systemAcrylic ? NoBlur : style == 2 ? FrostedBlur : LightBlur;
    // (with a glass window, that one blurs; this one only shows it)
    const AccentBlur accentBlur = useGlassWindow ? NoBlur : wanted;
    const bool accent = setAccentBlur(hwnd, accentBlur, dark);
    // (the frosted blur stays while the window is moved or resized: lighter
    // for the move, it changed under the pointer, more see-through and darker)
    filter->frosted.remove(hwnd);
    bool region = false;
    bool compositorGlass = false;
    if (useGlassWindow) {
        WindowFrameFilter::Backdrop &b = filter->backdrops[hwnd];
        if (b.radius != cornerRadius)
            b.regionRadius = -1;
        b.radius = cornerRadius;
        b.dark = dark;
        // (the accent's acrylic lags behind the pointer: light while moved)
        b.frosted = wanted == FrostedBlur && !b.glass;
        compositorGlass = b.glass != nullptr;
        filter->setGlassAccent(hwnd, wanted);
        filter->syncBackdrop(hwnd);
        RECT box;
        region = compositorGlass || GetWindowRgnBox(b.hwnd, &box) != ERROR;
        if (!region && filter->regionError)
            note(QStringLiteral("backdrop: the glass has no region (%1)").arg(filter->regionError));
    }
    // own corners: the system's thin border would run across the transparent
    // corners, rounded its way (the scene draws the edge instead), and its
    // shadow would follow the rectangle: no frame of the system's at all, and
    // a shadow of our own around the round corners
    if (ownCorners) {
        const COLORREF noBorder = 0xFFFFFFFE; // DWMWA_COLOR_NONE
        DwmSetWindowAttribute(hwnd, 34 /* DWMWA_BORDER_COLOR */, &noBorder, sizeof(noBorder));
    }
    const int policy = ownCorners ? DWMNCRP_DISABLED : DWMNCRP_USEWINDOWSTYLE;
    DwmSetWindowAttribute(hwnd, DWMWA_NCRENDERING_POLICY, &policy, sizeof(policy));
    bool ownShadow = false;
    if (ownCorners) {
        WindowFrameFilter::Shadow &sh = filter->shadows[hwnd];
        if (!sh.hwnd)
            sh.hwnd = createShadowWindow();
        sh.radius = cornerRadius;
        sh.active = GetForegroundWindow() == hwnd;
        filter->syncShadow(hwnd, true);
        ownShadow = sh.hwnd != nullptr;
    } else if (filter->shadows.contains(hwnd)) {
        DestroyWindow(filter->shadows.value(hwnd).hwnd);
        filter->shadows.remove(hwnd);
    }

    const LONG_PTR st = GetWindowLongPtrW(hwnd, GWL_STYLE);
    const LONG_PTR ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
    note(QStringLiteral("backdrop %1: blur=%2 style=%3 systemAcrylic=%4 accentOk=%5 extendFrame=0x%6 backdropAttr=0x%7 "
                        "style=0x%8 exstyle=0x%9 layered=%10 noRedirection=%11 corners=%12 glassWindow=%13 region=%14 compositor=%15 shadow=%16")
             .arg(window->objectName().isEmpty() ? window->title() : window->objectName())
             .arg(blur).arg(style).arg(systemAcrylic).arg(accent)
             .arg(quint32(hrFrame), 0, 16).arg(quint32(hrBackdrop), 0, 16)
             .arg(quint64(st), 0, 16).arg(quint64(ex), 0, 16)
             .arg(bool(ex & WS_EX_LAYERED)).arg(bool(ex & 0x00200000L))
             .arg(ownCorners ? cornerRadius : 0).arg(useGlassWindow).arg(region).arg(compositorGlass).arg(ownShadow));
#else
    Q_UNUSED(dark);
    Q_UNUSED(style);
#ifdef Q_OS_LINUX
    // (the window's own corners, rounded by the scene: the blur cut to them)
    LinuxBlur::apply(window, blur, cornerRadius);
#elif defined(Q_OS_MACOS)
    Q_UNUSED(cornerRadius);
    if (window)
        MacPlatform::setBackdrop(window, blur, dark, style);
#else
    Q_UNUSED(window);
    Q_UNUSED(blur);
    Q_UNUSED(cornerRadius);
#endif
#endif
}

void Platform::titleBarDoubleClicked(QWindow *window)
{
    if (!window)
        return;
#ifdef Q_OS_MACOS
    MacPlatform::titleBarDoubleClicked(window);
#else
    if (window->visibility() == QWindow::Maximized)
        setMaximized(window, false);
    else if (window->visibility() != QWindow::FullScreen)
        setMaximized(window, true);
#endif
}

void Platform::setTallTitleBar(QWindow *window)
{
#ifdef Q_OS_MACOS
    if (window)
        MacPlatform::setTallTitleBar(window);
#else
    Q_UNUSED(window);
#endif
}

QRectF Platform::trafficLights(QWindow *window) const
{
#ifdef Q_OS_MACOS
    if (window && window->visibility() != QWindow::FullScreen)
        return MacPlatform::trafficLights(window);
#else
    Q_UNUSED(window);
#endif
    return {};
}

void Platform::setWindowButtonsShown(QWindow *window, bool shown)
{
#ifdef Q_OS_MACOS
    if (window)
        MacPlatform::setWindowButtonsShown(window, shown);
#else
    Q_UNUSED(window);
    Q_UNUSED(shown);
#endif
}

void Platform::note(const QString &line)
{
    m_log.append(QDateTime::currentDateTime().toString(Qt::ISODate) + QLatin1Char(' ') + line);
    qInfo("%s", qPrintable(line));
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    QFile file(dir + QStringLiteral("/diagnostics.txt"));
    if (file.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text))
        file.write(m_log.join(QLatin1Char('\n')).toUtf8() + '\n');
}

QString Platform::diagnosticsPath() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/diagnostics.txt");
}

QList<QUrl> Platform::pickMedia(const QString &title)
{
    static const QString filter = tr("Media (%1);;All files (*)").arg(QStringLiteral(
        "*.mkv *.mp4 *.m4v *.mov *.avi *.webm *.ts *.m2ts *.wmv *.flv *.mpg *.mpeg *.3gp *.ogv "
        "*.mp3 *.flac *.m4a *.aac *.ogg *.opus *.wav *.alac *.ape *.wv *.wma *.mka *.dsf *.dff *.m3u *.m3u8 *.pls *.cue *.torrent"));
    return QFileDialog::getOpenFileUrls(nullptr, title,
        QUrl::fromLocalFile(QStandardPaths::writableLocation(QStandardPaths::MoviesLocation)), filter);
}

QString Platform::pickFolder(const QString &title)
{
    const QString dir = QFileDialog::getExistingDirectory(nullptr, title,
        QStandardPaths::writableLocation(QStandardPaths::MoviesLocation));
    return dir.isEmpty() ? QString() : QDir::cleanPath(dir);
}

QUrl Platform::pickSubtitle(const QString &title)
{
    return QFileDialog::getOpenFileUrl(nullptr, title, QUrl(),
        tr("Subtitles (%1);;All files (*)").arg(QStringLiteral("*.srt *.ass *.ssa *.vtt *.sub *.idx *.sup")));
}

QString Platform::pickAddonFile(const QString &title)
{
    return QFileDialog::getOpenFileName(nullptr, title, QStandardPaths::writableLocation(QStandardPaths::DownloadLocation),
        tr("Aris add-ons (%1)").arg(QStringLiteral("*.arise *.arisaddon *.zip")));
}

// A mood is one color and a few choices (Theme.madeMood): its file says those,
// in JSON, and nothing else of it is taken.
QVariantMap Platform::saveMood(const QVariantMap &mood)
{
    QString name = mood.value(QStringLiteral("name")).toString().trimmed();
    if (name.isEmpty())
        name = QStringLiteral("Aris");
    static const QRegularExpression bad(QStringLiteral("[\\\\/:*?\"<>|\\x00-\\x1f]"));
    const QString suggested = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + QLatin1Char('/')
                              + QString(name).remove(bad) + QStringLiteral(".arismood");
    QString path = QFileDialog::getSaveFileName(nullptr, tr("Share a Mood"), suggested, tr("Aris moods (%1)").arg(QStringLiteral("*.arismood")));
    if (path.isEmpty())
        return {};
    if (!isMoodFile(path))
        path += QStringLiteral(".arismood");
    QJsonObject m;
    for (const char *k : {"name", "hue", "vivid", "dark", "sober", "land"})
        if (mood.contains(QLatin1String(k)))
            m.insert(QLatin1String(k), QJsonValue::fromVariant(mood.value(QLatin1String(k))));
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(QJsonDocument(QJsonObject{{QStringLiteral("aris"), 1}, {QStringLiteral("mood"), m}}).toJson()) < 0 || !f.commit())
        return {{QStringLiteral("error"), tr("It could not be saved there: %1").arg(f.errorString())}};
    return {{QStringLiteral("path"), path}};
}

QVariantMap Platform::pickMood()
{
    const QString path = QFileDialog::getOpenFileName(nullptr, tr("A Mood from a File"), QStandardPaths::writableLocation(QStandardPaths::DownloadLocation),
                                                      tr("Aris moods (%1)").arg(QStringLiteral("*.arismood")));
    return path.isEmpty() ? QVariantMap() : readMood(path);
}

QVariantMap Platform::readMood(const QString &path) const
{
    static const QStringList lands{QStringLiteral("house"), QStringLiteral("tree"), QStringLiteral("flowers"), QStringLiteral("balloon"),
                                   QStringLiteral("firs"), QStringLiteral("lighthouse"), QStringLiteral("snow"), QStringLiteral("pumpkins")};
    QFile f(path);
    const QJsonObject m = f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.read(64 * 1024)).object().value(QStringLiteral("mood")).toObject() : QJsonObject();
    const QJsonValue hue = m.value(QStringLiteral("hue")), vivid = m.value(QStringLiteral("vivid"));
    if (!hue.isDouble() || !vivid.isDouble() || hue.toDouble() < 0 || hue.toDouble() > 1 || vivid.toDouble() < 0 || vivid.toDouble() > 1)
        return {{QStringLiteral("error"), tr("That file is not an Aris mood.")}};
    const QString land = m.value(QStringLiteral("land")).toString();
    const QString name = m.value(QStringLiteral("name")).toString().simplified().left(24);
    return {{QStringLiteral("name"), name}, {QStringLiteral("hue"), hue.toDouble()}, {QStringLiteral("vivid"), vivid.toDouble()},
            {QStringLiteral("dark"), m.value(QStringLiteral("dark")).toBool()}, {QStringLiteral("sober"), m.value(QStringLiteral("sober")).toBool()},
            {QStringLiteral("land"), lands.contains(land) ? land : lands.first()}};
}

QString Platform::clipboardText() const
{
    const QClipboard *clipboard = QGuiApplication::clipboard();
    // (a short line: an address, not a page of text)
    const QString text = clipboard ? clipboard->text().trimmed() : QString();
    return text.size() > 2048 ? QString() : text;
}

QVariantList Platform::standardFolders() const
{
    QVariantList out;
    const auto add = [&out](QStandardPaths::StandardLocation where, const QString &kind) {
        const QString path = QStandardPaths::writableLocation(where);
        if (!path.isEmpty() && QDir(path).exists())
            out << QVariantMap{{QStringLiteral("path"), QDir::fromNativeSeparators(path)}, {QStringLiteral("kind"), kind}};
    };
    add(QStandardPaths::MoviesLocation, QStringLiteral("video"));
    add(QStandardPaths::MusicLocation, QStringLiteral("music"));
    return out;
}

int Platform::keyboardModifiers() const
{
    return int(QGuiApplication::queryKeyboardModifiers());
}

namespace {
class TypingEnder : public QObject
{
public:
    using QObject::QObject;
protected:
    bool eventFilter(QObject *watched, QEvent *event) override
    {
        if (event->type() != QEvent::MouseButtonPress)
            return false;
        auto *window = qobject_cast<QQuickWindow *>(watched);
        QQuickItem *field = window ? window->activeFocusItem() : nullptr;
        if (!field || !(field->inherits("QQuickTextInput") || field->inherits("QQuickTextEdit")))
            return false;
        const QPointF scene = static_cast<QMouseEvent *>(event)->scenePosition();
        // (its frame counts as the field: a click in its padding keeps typing)
        QQuickItem *frame = field->parentItem() ? field->parentItem() : field;
        if (frame->contains(frame->mapFromScene(scene)) || field->contains(field->mapFromScene(scene)))
            return false;
        // (focus on the window's root, which already has it, would leave the
        // field active: the field lets it go itself)
        field->setFocus(false, Qt::MouseFocusReason);
        return false;
    }
};
}

void Platform::endTypingOnClickOutside(QWindow *window)
{
    if (!window || window->property("_endsTyping").toBool())
        return;
    window->setProperty("_endsTyping", true);
    window->installEventFilter(new TypingEnder(window));
}
