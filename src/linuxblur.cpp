// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "linuxblur.h"

#include <QEvent>
#include <QGuiApplication>
#include <QVector>
#include <qpa/qplatformnativeinterface.h>
#include <cmath>
#include <cstring>

#include <wayland-client.h>
#include "wayland/kde-blur-client.h"
#include <xcb/xcb.h>

namespace {

QPlatformNativeInterface *native()
{
    return QGuiApplication::platformNativeInterface();
}

bool isWayland() { return QGuiApplication::platformName().startsWith(QLatin1String("wayland")); }
bool isX11() { return QGuiApplication::platformName() == QLatin1String("xcb"); }

// ---- Wayland: the blur manager, bound once on a queue of our own ----
org_kde_kwin_blur_manager *s_manager = nullptr;
bool s_asked = false;
bool s_available = false;

void onGlobal(void *, wl_registry *registry, uint32_t name, const char *interface, uint32_t)
{
    if (std::strcmp(interface, org_kde_kwin_blur_manager_interface.name) == 0 && !s_manager)
        s_manager = static_cast<org_kde_kwin_blur_manager *>(
            wl_registry_bind(registry, name, &org_kde_kwin_blur_manager_interface, 1));
}
void onGlobalRemove(void *, wl_registry *, uint32_t) {}
const wl_registry_listener s_registryListener = { onGlobal, onGlobalRemove };

void askWayland()
{
    auto *display = static_cast<wl_display *>(native()->nativeResourceForIntegration("wl_display"));
    if (!display)
        return;
    wl_event_queue *queue = wl_display_create_queue(display);
    auto *wrapper = static_cast<wl_display *>(wl_proxy_create_wrapper(display));
    wl_proxy_set_queue(reinterpret_cast<wl_proxy *>(wrapper), queue);
    wl_registry *registry = wl_display_get_registry(wrapper);
    wl_registry_add_listener(registry, &s_registryListener, nullptr);
    wl_display_roundtrip_queue(display, queue);
    wl_registry_destroy(registry);
    wl_proxy_wrapper_destroy(wrapper);
    // (the manager and the blurs have no events: the queue is not needed again)
    s_available = s_manager != nullptr;
}

// ---- X11: KWin's property, announced on the root window ----
xcb_connection_t *x11Connection()
{
    return static_cast<xcb_connection_t *>(native()->nativeResourceForIntegration("connection"));
}

xcb_atom_t blurAtom(xcb_connection_t *c, bool onlyIfExists)
{
    static const char name[] = "_KDE_NET_WM_BLUR_BEHIND_REGION";
    xcb_intern_atom_reply_t *reply = xcb_intern_atom_reply(c, xcb_intern_atom(c, onlyIfExists, sizeof(name) - 1, name), nullptr);
    const xcb_atom_t atom = reply ? reply->atom : XCB_ATOM_NONE;
    free(reply);
    return atom;
}

void askX11()
{
    xcb_connection_t *c = x11Connection();
    if (!c)
        return;
    const xcb_atom_t atom = blurAtom(c, true);
    if (atom == XCB_ATOM_NONE)
        return;
    const xcb_screen_t *screen = xcb_setup_roots_iterator(xcb_get_setup(c)).data;
    if (!screen)
        return;
    xcb_get_property_reply_t *reply = xcb_get_property_reply(
        c, xcb_get_property(c, false, screen->root, atom, XCB_ATOM_ANY, 0, 0), nullptr);
    s_available = reply && reply->type != XCB_ATOM_NONE;
    free(reply);
}

// the window's shape as rows of rectangles: round corners of `r`
QVector<QRect> shape(int w, int h, qreal r)
{
    QVector<QRect> rects;
    const int radius = int(std::ceil(std::min<qreal>(r, std::min(w, h) / 2.0)));
    if (radius <= 0 || w <= 0 || h <= 0) {
        rects.append(QRect(0, 0, w, h));
        return rects;
    }
    for (int y = 0; y < radius; ++y) {
        const qreal dy = radius - y - 0.5;
        const int inset = int(std::round(radius - std::sqrt(std::max<qreal>(0, qreal(radius) * radius - dy * dy))));
        rects.append(QRect(inset, y, w - 2 * inset, 1));
        rects.append(QRect(inset, h - 1 - y, w - 2 * inset, 1));
    }
    rects.append(QRect(0, radius, w, h - 2 * radius));
    return rects;
}

} // namespace

bool LinuxBlur::available()
{
    if (!s_asked) {
        s_asked = true;
        if (qEnvironmentVariableIsSet("VISIV_NO_LINUX_BLUR"))
            return false;
        if (isWayland())
            askWayland();
        else if (isX11())
            askX11();
    }
    return s_available;
}

void LinuxBlur::apply(QWindow *window, bool blur, qreal radius)
{
    if (!window || !available())
        return;
    LinuxBlur *self = nullptr;
    for (QObject *child : window->children())
        if ((self = dynamic_cast<LinuxBlur *>(child)))
            break;
    if (!self) {
        if (!blur)
            return;
        self = new LinuxBlur(window);
    }
    if (self->m_blur == blur && qFuzzyCompare(self->m_radius + 1, radius + 1))
        return;
    self->m_blur = blur;
    self->m_radius = radius;
    self->update();
}

LinuxBlur::LinuxBlur(QWindow *window)
    : QObject(window), m_window(window)
{
    window->installEventFilter(this);
}

bool LinuxBlur::eventFilter(QObject *watched, QEvent *event)
{
    if (watched == m_window) {
        switch (event->type()) {
        case QEvent::Resize:
        case QEvent::Show:
        case QEvent::PlatformSurface:
            update();
            break;
        case QEvent::Expose:
            // (Wayland: a new surface after the window was hidden)
            if (isWayland() && native()->nativeResourceForWindow("surface", m_window) != m_wlSurface)
                update();
            break;
        default:
            break;
        }
    }
    return QObject::eventFilter(watched, event);
}

void LinuxBlur::clear()
{
    if (m_wlBlur) {
        org_kde_kwin_blur_release(static_cast<org_kde_kwin_blur *>(m_wlBlur));
        m_wlBlur = nullptr;
    }
}

void LinuxBlur::update()
{
    if (!m_window)
        return;
    const int w = m_window->width();
    const int h = m_window->height();

    if (isWayland()) {
        auto *surface = static_cast<wl_surface *>(native()->nativeResourceForWindow("surface", m_window));
        if (surface != m_wlSurface) {
            // (the old surface is gone with its blur: only forget it)
            if (m_wlBlur)
                wl_proxy_destroy(static_cast<wl_proxy *>(m_wlBlur));
            m_wlBlur = nullptr;
            m_wlSurface = surface;
        }
        if (!surface || !s_manager)
            return;
        if (!m_blur) {
            if (m_wlBlur) {
                org_kde_kwin_blur_manager_unset(s_manager, surface);
                clear();
                m_window->requestUpdate();
            }
            return;
        }
        auto *compositor = static_cast<wl_compositor *>(native()->nativeResourceForIntegration("compositor"));
        if (!compositor)
            return;
        if (!m_wlBlur)
            m_wlBlur = org_kde_kwin_blur_manager_create(s_manager, surface);
        wl_region *region = wl_compositor_create_region(compositor);
        for (const QRect &r : shape(w, h, m_radius))
            wl_region_add(region, r.x(), r.y(), r.width(), r.height());
        auto *blur = static_cast<org_kde_kwin_blur *>(m_wlBlur);
        org_kde_kwin_blur_set_region(blur, region);
        org_kde_kwin_blur_commit(blur);
        wl_region_destroy(region);
        // (applies with the surface's next commit: its next frame)
        m_window->requestUpdate();
        return;
    }

    if (isX11()) {
        xcb_connection_t *c = x11Connection();
        if (!c || !m_window->handle())
            return;
        const xcb_atom_t atom = blurAtom(c, false);
        const auto id = xcb_window_t(m_window->winId());
        if (!m_blur) {
            xcb_delete_property(c, id, atom);
        } else {
            const qreal dpr = m_window->devicePixelRatio();
            QVector<uint32_t> data;
            for (const QRect &r : shape(int(std::round(w * dpr)), int(std::round(h * dpr)), m_radius * dpr))
                data << uint32_t(r.x()) << uint32_t(r.y()) << uint32_t(r.width()) << uint32_t(r.height());
            xcb_change_property(c, XCB_PROP_MODE_REPLACE, id, atom, XCB_ATOM_CARDINAL, 32, uint32_t(data.size()), data.constData());
        }
        xcb_flush(c);
    }
}
