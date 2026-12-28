// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - the window's glass through Windows.UI.Composition (see the header).
// MinGW's headers lack these interfaces, so they are called by their place
// in the vtable, as Windows.winmd lists their methods (each interface's
// first method after IInspectable's six is slot 6; ICompositorDesktopInterop
// is a plain IUnknown, its first method slot 3).
#include "glasscompositor.h"

#ifdef Q_OS_WIN
#include <dwmapi.h>
#include <algorithm>
#include <cmath>
#include <roapi.h>
#include <unknwn.h>
#include <winstring.h>

#include <QDir>
#include <QList>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>

namespace {

struct Vec2 { float x; float y; };
struct Vec3 { float x; float y; float z; };

template <typename... A>
HRESULT call(void *object, int slot, A... args)
{
    using Fn = HRESULT (STDMETHODCALLTYPE *)(void *, A...);
    return reinterpret_cast<Fn>((*static_cast<void ***>(object))[slot])(object, args...);
}

void *query(void *object, const GUID &iid)
{
    void *out = nullptr;
    if (!object || FAILED(static_cast<IUnknown *>(object)->QueryInterface(iid, &out)))
        return nullptr;
    return out;
}

void releaseObject(void *&object)
{
    if (object)
        static_cast<IUnknown *>(object)->Release();
    object = nullptr;
}

// (Windows.winmd)
const GUID IID_ICompositor_ = {0xB403CA50, 0x7F8C, 0x4E83, {0x98, 0x5F, 0xCC, 0x45, 0x06, 0x00, 0x36, 0xD8}};
const GUID IID_ICompositor3_ = {0xC9DD8EF0, 0x6EB1, 0x4E3C, {0xA6, 0x58, 0x67, 0x5D, 0x9C, 0x64, 0xD4, 0xAB}};
const GUID IID_ICompositorDesktopInterop_ = {0x29E691FA, 0x4567, 0x4DCA, {0xB3, 0x19, 0xD0, 0xF2, 0x07, 0xEB, 0x68, 0x07}};
const GUID IID_ICompositionTarget_ = {0xA1BEA8BA, 0xD726, 0x4663, {0x81, 0x29, 0x6B, 0x5E, 0x79, 0x27, 0xFF, 0xA6}};
const GUID IID_IVisual_ = {0x117E202D, 0xA859, 0x4C89, {0x87, 0x3B, 0xC2, 0xAA, 0x56, 0x67, 0x88, 0xE3}};
const GUID IID_ICompositionBrush_ = {0xAB0D7608, 0x30C0, 0x40E9, {0xB5, 0x68, 0xB6, 0x0A, 0x6B, 0xD1, 0xFB, 0x46}};
const GUID IID_IContainerVisual_ = {0x02F6BC74, 0xED20, 0x4773, {0xAF, 0xE6, 0xD4, 0x9B, 0x4A, 0x93, 0xDB, 0x32}};

// the vtable slots
enum : int {
    Compositor_CreateContainerVisual = 9,
    Compositor_CreateSpriteVisual = 22,
    Compositor3_CreateHostBackdropBrush = 6,
    DesktopInterop_CreateDesktopWindowTarget = 3,
    Target_put_Root = 7,
    Visual_put_IsVisible = 19,
    Visual_put_Offset = 21,
    Visual_put_Opacity = 23,
    Visual_put_Size = 36,
    SpriteVisual_put_Brush = 7,
    ContainerVisual_get_Children = 6,
    VisualCollection_InsertAtTop = 9,
    VisualCollection_RemoveAll = 12,
};

struct DispatcherQueueOptions { DWORD dwSize; int threadType; int apartmentType; };

void *s_queueController = nullptr;
void *s_compositor = nullptr;    // ICompositor
void *s_compositor3 = nullptr;
void *s_interop = nullptr;       // ICompositorDesktopInterop
bool s_tried = false;

DWORD windowsBuild()
{
    using RtlGetVersionPtr = LONG (WINAPI *)(PRTL_OSVERSIONINFOW);
    static const auto rtlGetVersion = reinterpret_cast<RtlGetVersionPtr>(
        GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "RtlGetVersion"));
    RTL_OSVERSIONINFOW info{};
    info.dwOSVersionInfoSize = sizeof(info);
    return rtlGetVersion && rtlGetVersion(&info) == 0 ? info.dwBuildNumber : 0;
}

// what happened the last time (a file beside the settings): "trying" left
// behind means it did not come through, and it is not tried again
QString markPath()
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/glass-compositor");
}
QByteArray mark()
{
    QFile f(markPath());
    return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed() : QByteArray();
}
void setMark(const QByteArray &value)
{
    QDir().mkpath(QFileInfo(markPath()).absolutePath());
    QFile f(markPath());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        f.write(value);
        f.flush();
    }
}

bool ensureCompositor(QString *error)
{
    if (s_compositor)
        return true;
    if (s_tried) {
        *error = QStringLiteral("compositor unavailable");
        return false;
    }
    s_tried = true;
    // a dispatcher queue on this thread first: the compositor commits through it
    using CreateQueuePtr = HRESULT (WINAPI *)(DispatcherQueueOptions, void **);
    HMODULE messaging = LoadLibraryW(L"CoreMessaging.dll");
    const auto createQueue = messaging ? reinterpret_cast<CreateQueuePtr>(
        GetProcAddress(messaging, "CreateDispatcherQueueController")) : nullptr;
    if (!createQueue) {
        *error = QStringLiteral("no CreateDispatcherQueueController");
        return false;
    }
    const DispatcherQueueOptions options{sizeof(DispatcherQueueOptions), 2 /* DQTYPE_THREAD_CURRENT */, 0 /* DQTAT_COM_NONE */};
    // (one may be there already: the compositor goes with it then)
    HRESULT hr = createQueue(options, &s_queueController);
    Q_UNUSED(hr);
    static const wchar_t name[] = L"Windows.UI.Composition.Compositor";
    HSTRING_HEADER header;
    HSTRING className = nullptr;
    hr = WindowsCreateStringReference(name, UINT32(wcslen(name)), &header, &className);
    IInspectable *instance = nullptr;
    if (SUCCEEDED(hr))
        hr = RoActivateInstance(className, &instance);
    if (FAILED(hr) || !instance) {
        *error = QStringLiteral("compositor 0x%1").arg(quint32(hr), 0, 16);
        return false;
    }
    s_compositor = query(instance, IID_ICompositor_);
    s_compositor3 = query(instance, IID_ICompositor3_);
    s_interop = query(instance, IID_ICompositorDesktopInterop_);
    instance->Release();
    if (!s_compositor || !s_compositor3 || !s_interop) {
        *error = QStringLiteral("compositor interfaces %1%2%3")
                     .arg(s_compositor ? 1 : 0).arg(s_compositor3 ? 1 : 0).arg(s_interop ? 1 : 0);
        releaseObject(s_compositor);
        releaseObject(s_compositor3);
        releaseObject(s_interop);
        return false;
    }
    return true;
}

} // namespace

// The host backdrop does not follow a visual's rounded clip (it was drawn
// square under the corners): only the rectangle of each visual bounds it. So
// the glass is a stack of rectangles, a pixel high along the corners'
// curves (a staircase a hair inside the scene's anti-aliased corner, as a
// window region would be) and one for all the straight middle.
struct GlassCompositor::Glass
{
    void *windowTarget = nullptr;  // IDesktopWindowTarget
    void *target = nullptr;        // ICompositionTarget
    void *container = nullptr;     // IContainerVisual
    void *root = nullptr;          // IVisual (the container's)
    void *children = nullptr;      // IVisualCollection
    void *backdrop = nullptr;      // ICompositionBackdropBrush
    void *brush = nullptr;         // ICompositionBrush (shared by the pieces)
    struct Piece { void *sprite = nullptr; void *visual = nullptr; };
    QList<Piece> pieces;
    // the corner's rows: inset from the side, first row, rows
    struct Step { float inset; int y; int rows; };
    QList<Step> steps;
    int width = -1;
    int height = -1;
    float radius = -1;
    float opacity = -1;
    bool confirmed = false;
};

namespace {

void releasePieces(GlassCompositor::Glass *g)
{
    if (g->children)
        call(g->children, VisualCollection_RemoveAll);
    for (auto &p : g->pieces) {
        releaseObject(p.visual);
        releaseObject(p.sprite);
    }
    g->pieces.clear();
}

bool addPiece(GlassCompositor::Glass *g)
{
    GlassCompositor::Glass::Piece p;
    if (FAILED(call(s_compositor, Compositor_CreateSpriteVisual, &p.sprite)) || !p.sprite)
        return false;
    p.visual = query(p.sprite, IID_IVisual_);
    if (!p.visual || FAILED(call(p.sprite, SpriteVisual_put_Brush, g->brush))
        || FAILED(call(g->children, VisualCollection_InsertAtTop, p.visual))) {
        releaseObject(p.visual);
        releaseObject(p.sprite);
        return false;
    }
    g->pieces.append(p);
    return true;
}

// the corner's rows, from the top: where the curve is at each row's middle,
// rows with the same whole-pixel inset together
QList<GlassCompositor::Glass::Step> stepsFor(float radius)
{
    QList<GlassCompositor::Glass::Step> steps;
    const int rows = int(std::ceil(radius));
    for (int i = 0; i < rows; ++i) {
        const float dy = radius - (i + 0.5f);
        const float inset = std::round(radius - std::sqrt(std::max(0.0f, radius * radius - dy * dy)));
        if (!steps.isEmpty() && steps.last().inset == inset)
            ++steps.last().rows;
        else
            steps.append({inset, i, 1});
    }
    return steps;
}

void place(void *visual, float x, float y, float w, float h)
{
    call(visual, Visual_put_Offset, Vec3{x, y, 0.0f});
    call(visual, Visual_put_Size, Vec2{std::max(0.0f, w), std::max(0.0f, h)});
}

} // namespace

bool GlassCompositor::available()
{
    static const bool ok = [] {
        if (windowsBuild() < 22000)
            return false;
        const QByteArray last = mark();
        if (last == "trying") {
            // it went no further the last time: not again
            setMark("off");
            return false;
        }
        return last != "off";
    }();
    return ok;
}

GlassCompositor::Glass *GlassCompositor::attach(HWND hwnd, QString *error)
{
    if (mark() != "ok")
        setMark("trying");
    if (!ensureCompositor(error)) {
        setMark("off");
        return nullptr;
    }
    // (Windows 11: a window of a desktop app may show its host backdrop)
    const BOOL yes = TRUE;
    HRESULT hr = DwmSetWindowAttribute(hwnd, 17 /* DWMWA_USE_HOSTBACKDROPBRUSH */, &yes, sizeof(yes));
    if (FAILED(hr)) {
        *error = QStringLiteral("host backdrop attribute 0x%1").arg(quint32(hr), 0, 16);
        setMark("off");
        return nullptr;
    }
    auto *g = new Glass;
    hr = call(s_interop, DesktopInterop_CreateDesktopWindowTarget, hwnd, BOOL(TRUE), &g->windowTarget);
    if (SUCCEEDED(hr))
        g->target = query(g->windowTarget, IID_ICompositionTarget_);
    if (g->target)
        hr = call(s_compositor, Compositor_CreateContainerVisual, &g->container);
    if (g->container) {
        g->root = query(g->container, IID_IVisual_);
        hr = call(g->container, ContainerVisual_get_Children, &g->children);
    }
    if (g->root && g->children)
        hr = call(s_compositor3, Compositor3_CreateHostBackdropBrush, &g->backdrop);
    if (g->backdrop)
        g->brush = query(g->backdrop, IID_ICompositionBrush_);
    if (g->brush)
        hr = call(g->target, Target_put_Root, g->root);
    if (!g->brush || FAILED(hr)) {
        *error = QStringLiteral("glass visual 0x%1 (%2%3%4%5%6%7)").arg(quint32(hr), 0, 16)
                     .arg(g->windowTarget ? 1 : 0).arg(g->target ? 1 : 0).arg(g->container ? 1 : 0)
                     .arg(g->children ? 1 : 0).arg(g->backdrop ? 1 : 0).arg(g->brush ? 1 : 0);
        release(g);
        setMark("off");
        return nullptr;
    }
    return g;
}

void GlassCompositor::update(Glass *g, int width, int height, float radius, float opacity)
{
    if (!g)
        return;
    radius = std::max(0.0f, std::min(radius, std::min(width, height) / 2.0f));
    bool layout = width != g->width || height != g->height;
    if (radius != g->radius) {
        // the pieces for these corners: the top's rows, the bottom's, the middle
        releasePieces(g);
        g->steps = stepsFor(radius);
        const int count = 2 * int(g->steps.size()) + 1;
        for (int i = 0; i < count; ++i)
            if (!addPiece(g))
                break;
        g->radius = radius;
        layout = true;
    }
    if (layout && g->pieces.size() == 2 * g->steps.size() + 1) {
        const float w = float(width), h = float(height);
        int i = 0;
        for (const Glass::Step &s : std::as_const(g->steps)) {
            place(g->pieces[i++].visual, s.inset, float(s.y), w - 2 * s.inset, float(s.rows));
            place(g->pieces[i++].visual, s.inset, h - float(s.y + s.rows), w - 2 * s.inset, float(s.rows));
        }
        const float band = std::ceil(radius);
        place(g->pieces[i].visual, 0.0f, band, w, h - 2 * band);
        call(g->root, Visual_put_Size, Vec2{w, h});
        g->width = width;
        g->height = height;
    }
    if (opacity != g->opacity) {
        call(g->root, Visual_put_Opacity, opacity);
        g->opacity = opacity;
    }
    // it came through all of it once: it is used from now on
    if (!g->confirmed) {
        g->confirmed = true;
        if (mark() != "ok")
            setMark("ok");
    }
}

void GlassCompositor::release(Glass *g)
{
    if (!g)
        return;
    if (g->target)
        call(g->target, Target_put_Root, static_cast<void *>(nullptr));
    releasePieces(g);
    releaseObject(g->brush);
    releaseObject(g->backdrop);
    releaseObject(g->children);
    releaseObject(g->root);
    releaseObject(g->container);
    releaseObject(g->target);
    releaseObject(g->windowTarget);
    delete g;
}
#endif
