// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: protected video through WebView2 (see the header)
#include "drmplayback.h"

#include <QtGlobal>
#ifndef Q_OS_MACOS // (drmplayback_mac.mm)

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QPointer>
#include <QUrl>

Q_LOGGING_CATEGORY(lcDrm, "visiv.drm")

#ifdef Q_OS_WIN
#include <windows.h>
#include <objbase.h>

#include "WebView2.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QStandardPaths>

#include <atomic>
#include <functional>

namespace {

const wchar_t *const kHost = L"player.aris.invalid";
const wchar_t *const kPage = L"https://player.aris.invalid/player.html";
const wchar_t *const kClass = L"ArisProtectedVideo";

QString hex(HRESULT hr) { return QStringLiteral("0x%1").arg(quint32(hr), 8, 16, QLatin1Char('0')); }
const wchar_t *wide(const QString &s) { return reinterpret_cast<const wchar_t *>(s.utf16()); }

// WebView2Loader.dll (Microsoft's, beside ARIS.exe): its two functions
using CreateEnvironment = HRESULT(STDAPICALLTYPE *)(PCWSTR, PCWSTR, ICoreWebView2EnvironmentOptions *,
                                                    ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler *);
using BrowserVersion = HRESULT(STDAPICALLTYPE *)(PCWSTR, LPWSTR *);
HMODULE loaderDll()
{
    static HMODULE dll = [] {
        const QString path = QDir::toNativeSeparators(QCoreApplication::applicationDirPath() + QStringLiteral("/WebView2Loader.dll"));
        return LoadLibraryW(wide(path));
    }();
    return dll;
}

// a COM pointer, released when done
template <typename T>
struct Com
{
    T *p = nullptr;
    Com() = default;
    Com(const Com &) = delete;
    Com &operator=(const Com &) = delete;
    ~Com() { reset(); }
    void reset(T *next = nullptr)
    {
        if (p)
            p->Release();
        p = next;
    }
    T **put()
    {
        reset();
        return &p;
    }
    T *operator->() const { return p; }
    explicit operator bool() const { return p != nullptr; }
};

// a handler WebView2 calls back (its interface, its IID, Invoke's arguments)
template <typename I, const IID &Iid, typename... A>
class Handler final : public I
{
public:
    explicit Handler(std::function<HRESULT(A...)> fn) : m_fn(std::move(fn)) {}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **out) override
    {
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, Iid)) {
            *out = static_cast<I *>(this);
            AddRef();
            return S_OK;
        }
        *out = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++m_refs; }
    ULONG STDMETHODCALLTYPE Release() override
    {
        const ULONG left = --m_refs;
        if (left == 0)
            delete this;
        return left;
    }
    HRESULT STDMETHODCALLTYPE Invoke(A... args) override { return m_fn(args...); }

private:
    std::atomic<ULONG> m_refs{1};
    std::function<HRESULT(A...)> m_fn;
};
// (given to WebView2, which keeps its own reference: ours let go at once)
template <typename H, typename F>
H *handler(F fn) { return new H(std::function(fn)); }

using EnvironmentDone = Handler<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler,
                                IID_ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler, HRESULT, ICoreWebView2Environment *>;
using ControllerDone = Handler<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler,
                               IID_ICoreWebView2CreateCoreWebView2ControllerCompletedHandler, HRESULT, ICoreWebView2Controller *>;
using MessageReceived = Handler<ICoreWebView2WebMessageReceivedEventHandler, IID_ICoreWebView2WebMessageReceivedEventHandler,
                                ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *>;
using NavigationStarting = Handler<ICoreWebView2NavigationStartingEventHandler, IID_ICoreWebView2NavigationStartingEventHandler,
                                   ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *>;
using NavigationCompleted = Handler<ICoreWebView2NavigationCompletedEventHandler, IID_ICoreWebView2NavigationCompletedEventHandler,
                                    ICoreWebView2 *, ICoreWebView2NavigationCompletedEventArgs *>;
using NewWindowRequested = Handler<ICoreWebView2NewWindowRequestedEventHandler, IID_ICoreWebView2NewWindowRequestedEventHandler,
                                   ICoreWebView2 *, ICoreWebView2NewWindowRequestedEventArgs *>;
using ProcessFailed = Handler<ICoreWebView2ProcessFailedEventHandler, IID_ICoreWebView2ProcessFailedEventHandler,
                              ICoreWebView2 *, ICoreWebView2ProcessFailedEventArgs *>;
using FocusChanged = Handler<ICoreWebView2FocusChangedEventHandler, IID_ICoreWebView2FocusChangedEventHandler,
                             ICoreWebView2Controller *, IUnknown *>;
using PermissionRequested = Handler<ICoreWebView2PermissionRequestedEventHandler, IID_ICoreWebView2PermissionRequestedEventHandler,
                                    ICoreWebView2 *, ICoreWebView2PermissionRequestedEventArgs *>;

// the player's page, from the program to a folder of its own (WebView2 serves
// it from there as https://player.aris.invalid/)
QString playerFolder()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/drm-player");
    QDir().mkpath(dir);
    for (const QString &name : {QStringLiteral("player.html"), QStringLiteral("player.js"), QStringLiteral("shaka-player.compiled.js")}) {
        QFile from(QStringLiteral(":/drm/") + name);
        if (!from.open(QIODevice::ReadOnly))
            continue;
        const QByteArray bytes = from.readAll();
        QFile to(dir + QLatin1Char('/') + name);
        if (to.open(QIODevice::ReadOnly) && to.readAll() == bytes)
            continue;
        to.close();
        if (to.open(QIODevice::WriteOnly | QIODevice::Truncate))
            to.write(bytes);
    }
    return QDir::toNativeSeparators(dir);
}

QString take(LPWSTR s)
{
    const QString out = s ? QString::fromWCharArray(s) : QString();
    if (s)
        CoTaskMemFree(s);
    return out;
}

} // namespace

// the page and its window
struct DrmPlayback::Web
{
    QPointer<DrmPlayback> owner;
    HWND window = nullptr;
    Com<ICoreWebView2Environment> environment;
    Com<ICoreWebView2Controller> controller;
    Com<ICoreWebView2> view;
    bool closed = false;

    void fit() const
    {
        if (!controller || !window)
            return;
        RECT r;
        GetClientRect(window, &r);
        controller->put_Bounds(r);
    }
    static LRESULT CALLBACK proc(HWND hwnd, UINT message, WPARAM w, LPARAM l)
    {
        if (message == WM_SIZE) {
            if (auto *web = reinterpret_cast<Web *>(GetWindowLongPtrW(hwnd, GWLP_USERDATA)))
                web->fit();
            return 0;
        }
        if (message == WM_ERASEBKGND) {
            RECT r;
            GetClientRect(hwnd, &r);
            FillRect(reinterpret_cast<HDC>(w), &r, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
            return 1;
        }
        return DefWindowProcW(hwnd, message, w, l);
    }
};

DrmPlayback::DrmPlayback(QObject *parent) : QObject(parent) {}

DrmPlayback::~DrmPlayback() { close(); }

QString DrmPlayback::unavailable()
{
    HMODULE dll = loaderDll();
    if (!dll)
        return tr("WebView2Loader.dll is missing beside ARIS.exe.");
    auto version = reinterpret_cast<BrowserVersion>(GetProcAddress(dll, "GetAvailableCoreWebView2BrowserVersionString"));
    LPWSTR v = nullptr;
    if (!version || FAILED(version(nullptr, &v)) || !v)
        return tr("Protected video needs Microsoft Edge WebView2, which is not on this computer.");
    CoTaskMemFree(v);
    return {};
}

void DrmPlayback::open(quintptr host, const QVariantMap &stream)
{
    close();
    m_open = true;
    m_ready = false;
    m_pending = stream;
    const QString why = unavailable();
    if (!why.isEmpty()) {
        QMetaObject::invokeMethod(this, [this, why] { emit failed(why); }, Qt::QueuedConnection);
        return;
    }
    if (stream.value(QStringLiteral("drm")).toMap().value(QStringLiteral("system")).toString() == u"fairplay") {
        QMetaObject::invokeMethod(this, [this] { emit failed(tr("It is protected with FairPlay, which only Apple's devices have.")); }, Qt::QueuedConnection);
        return;
    }
    {
        HMODULE dll = loaderDll();
        LPWSTR v = nullptr;
        if (auto version = reinterpret_cast<BrowserVersion>(GetProcAddress(dll, "GetAvailableCoreWebView2BrowserVersionString")))
            version(nullptr, &v);
        // (where from, not what it carries: no query, no user)
        const QUrl url(stream.value(QStringLiteral("url")).toString());
        qCWarning(lcDrm).noquote() << "drm: opening" << url.adjusted(QUrl::RemoveQuery | QUrl::RemoveUserInfo | QUrl::RemoveFragment).toString()
                                   << "with WebView2" << take(v);
    }

    // its window, over mpv's in the video's
    static const bool registered = [] {
        WNDCLASSW c{};
        c.lpfnWndProc = &Web::proc;
        c.hInstance = GetModuleHandleW(nullptr);
        c.lpszClassName = kClass;
        c.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
        return RegisterClassW(&c) != 0;
    }();
    Q_UNUSED(registered)
    // (WebView2 lives in a single-threaded apartment: the interface's thread)
    static const HRESULT apartment = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (apartment == RPC_E_CHANGED_MODE)
        qCWarning(lcDrm) << "drm: the interface's thread is not single-threaded for COM";
    auto *web = new Web;
    web->owner = this;
    m_web = web;
    RECT r{0, 0, 16, 16};
    GetClientRect(reinterpret_cast<HWND>(host), &r);
    web->window = CreateWindowExW(0, kClass, L"", WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN | WS_CLIPSIBLINGS, 0, 0,
                                  r.right - r.left, r.bottom - r.top, reinterpret_cast<HWND>(host), nullptr,
                                  GetModuleHandleW(nullptr), nullptr);
    SetWindowLongPtrW(web->window, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(web));
    // (nothing to click or type in it: the interface over it takes all that)
    EnableWindow(web->window, FALSE);
    SetWindowPos(web->window, HWND_TOP, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);

    const QString folder = playerFolder();
    const QString data = QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/webview2"));
    // (it starts playing by itself: nobody clicks inside it)
    qputenv("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS", "--autoplay-policy=no-user-gesture-required");

    auto create = reinterpret_cast<CreateEnvironment>(GetProcAddress(loaderDll(), "CreateCoreWebView2EnvironmentWithOptions"));
    QPointer<DrmPlayback> self(this);
    const auto fail = [self, web](const QString &why) {
        if (self && self->m_web == web && !web->closed) {
            qCWarning(lcDrm).noquote() << "drm:" << why;
            emit self->failed(why);
        }
    };
    auto *environmentDone = handler<EnvironmentDone>([self, web, folder, fail](HRESULT hr, ICoreWebView2Environment *environment) -> HRESULT {
        if (!self || self->m_web != web || web->closed)
            return S_OK;
        if (FAILED(hr) || !environment) {
            fail(tr("WebView2 did not start (%1).").arg(hex(hr)));
            return S_OK;
        }
        environment->AddRef();
        web->environment.reset(environment);
        auto *controllerDone = handler<ControllerDone>([self, web, folder, fail](HRESULT hr, ICoreWebView2Controller *controller) -> HRESULT {
            if (controller && (!self || self->m_web != web || web->closed)) {
                controller->Close();
                return S_OK;
            }
            if (FAILED(hr) || !controller) {
                fail(tr("WebView2 did not start (%1).").arg(hex(hr)));
                return S_OK;
            }
            controller->AddRef();
            web->controller.reset(controller);
            controller->get_CoreWebView2(web->view.put());
            if (!web->view) {
                fail(tr("WebView2 did not start (no view)."));
                return S_OK;
            }
            // black under the video, nothing of a browser around it
            Com<ICoreWebView2Controller2> controller2;
            if (SUCCEEDED(controller->QueryInterface(IID_ICoreWebView2Controller2, reinterpret_cast<void **>(controller2.put()))))
                controller2->put_DefaultBackgroundColor(COREWEBVIEW2_COLOR{255, 0, 0, 0});
            Com<ICoreWebView2Settings> settings;
            if (SUCCEEDED(web->view->get_Settings(settings.put()))) {
                settings->put_AreDefaultContextMenusEnabled(FALSE);
                settings->put_AreDevToolsEnabled(qEnvironmentVariableIsSet("VISIV_DRM_DEVTOOLS") ? TRUE : FALSE);
                settings->put_IsStatusBarEnabled(FALSE);
                settings->put_IsZoomControlEnabled(FALSE);
                settings->put_AreDefaultScriptDialogsEnabled(FALSE);
            }
            Com<ICoreWebView2_3> view3;
            if (FAILED(web->view->QueryInterface(IID_ICoreWebView2_3, reinterpret_cast<void **>(view3.put())))
                || FAILED(view3->SetVirtualHostNameToFolderMapping(kHost, wide(folder), COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY))) {
                fail(tr("This WebView2 is too old for protected video."));
                return S_OK;
            }
            EventRegistrationToken token;
            // its words to ARIS
            auto *message = handler<MessageReceived>([self, web](ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *args) -> HRESULT {
                LPWSTR json = nullptr;
                if (self && self->m_web == web && SUCCEEDED(args->get_WebMessageAsJson(&json)))
                    self->received(take(json));
                return S_OK;
            });
            web->view->add_WebMessageReceived(message, &token);
            message->Release();
            // only its own page: nowhere else
            auto *navigation = handler<NavigationStarting>([](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *args) -> HRESULT {
                LPWSTR uri = nullptr;
                args->get_Uri(&uri);
                const QString u = take(uri);
                if (!u.startsWith(QStringLiteral("https://player.aris.invalid/"))) {
                    qCWarning(lcDrm).noquote() << "drm: kept from going to" << u.left(200);
                    args->put_Cancel(TRUE);
                }
                return S_OK;
            });
            web->view->add_NavigationStarting(navigation, &token);
            navigation->Release();
            auto *loaded = handler<NavigationCompleted>([fail](ICoreWebView2 *, ICoreWebView2NavigationCompletedEventArgs *args) -> HRESULT {
                BOOL ok = FALSE;
                args->get_IsSuccess(&ok);
                if (!ok) {
                    COREWEBVIEW2_WEB_ERROR_STATUS status = COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN;
                    args->get_WebErrorStatus(&status);
                    fail(tr("The protected player did not load (%1).").arg(int(status)));
                }
                return S_OK;
            });
            web->view->add_NavigationCompleted(loaded, &token);
            loaded->Release();
            auto *windows = handler<NewWindowRequested>([](ICoreWebView2 *, ICoreWebView2NewWindowRequestedEventArgs *args) -> HRESULT {
                args->put_Handled(TRUE); // (no other window)
                return S_OK;
            });
            web->view->add_NewWindowRequested(windows, &token);
            windows->Release();
            auto *crashed = handler<ProcessFailed>([fail](ICoreWebView2 *, ICoreWebView2ProcessFailedEventArgs *args) -> HRESULT {
                COREWEBVIEW2_PROCESS_FAILED_KIND kind = COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED;
                args->get_ProcessFailedKind(&kind);
                fail(tr("The protected player stopped (%1).").arg(int(kind)));
                return S_OK;
            });
            web->view->add_ProcessFailed(crashed, &token);
            crashed->Release();
            // (nothing asked of the user: no camera, no microphone, no place)
            auto *permission = handler<PermissionRequested>([](ICoreWebView2 *, ICoreWebView2PermissionRequestedEventArgs *args) -> HRESULT {
                COREWEBVIEW2_PERMISSION_KIND kind = COREWEBVIEW2_PERMISSION_KIND_UNKNOWN_PERMISSION;
                args->get_PermissionKind(&kind);
                qCWarning(lcDrm).noquote() << "drm: permission asked and refused:" << int(kind);
                args->put_State(COREWEBVIEW2_PERMISSION_STATE_DENY);
                return S_OK;
            });
            web->view->add_PermissionRequested(permission, &token);
            permission->Release();
            // (the keyboard stays with ARIS's window)
            auto *focus = handler<FocusChanged>([self, web](ICoreWebView2Controller *, IUnknown *) -> HRESULT {
                if (self && self->m_web == web && web->window)
                    SetFocus(GetAncestor(web->window, GA_ROOT));
                return S_OK;
            });
            controller->add_GotFocus(focus, &token);
            focus->Release();
            web->fit();
            controller->put_IsVisible(TRUE);
            web->view->Navigate(kPage);
            return S_OK;
        });
        const HRESULT made = environment->CreateCoreWebView2Controller(web->window, controllerDone);
        controllerDone->Release();
        if (FAILED(made))
            fail(tr("WebView2 did not start (%1).").arg(hex(made)));
        return S_OK;
    });
    const HRESULT hr = create(nullptr, wide(data), nullptr, environmentDone);
    environmentDone->Release();
    if (FAILED(hr))
        fail(tr("WebView2 did not start (%1).").arg(hex(hr)));
}

void DrmPlayback::close()
{
    m_ready = false;
    m_pending.clear();
    if (m_web) {
        Web *web = m_web;
        m_web = nullptr;
        web->closed = true;
        if (web->controller)
            web->controller->Close();
        web->view.reset();
        web->controller.reset();
        web->environment.reset();
        if (web->window) {
            SetWindowLongPtrW(web->window, GWLP_USERDATA, 0);
            DestroyWindow(web->window);
        }
        delete web;
    }
    m_open = false;
}

void DrmPlayback::post(const QVariantMap &message)
{
    if (!m_web || !m_web->view)
        return;
    const QString json = QString::fromUtf8(QJsonDocument(QJsonObject::fromVariantMap(message)).toJson(QJsonDocument::Compact));
    m_web->view->PostWebMessageAsJson(wide(json));
}

#else // not Windows: none of it

DrmPlayback::DrmPlayback(QObject *parent) : QObject(parent) {}
DrmPlayback::~DrmPlayback() = default;
QString DrmPlayback::unavailable() { return tr("Protected video plays only on Windows and Mac, for now."); }
void DrmPlayback::open(quintptr, const QVariantMap &)
{
    m_open = true;
    QMetaObject::invokeMethod(this, [this] { emit failed(unavailable()); }, Qt::QueuedConnection);
}
void DrmPlayback::close() { m_open = false; }
void DrmPlayback::post(const QVariantMap &) {}

#endif

void DrmPlayback::setPaused(bool paused) { post({{QStringLiteral("cmd"), QStringLiteral("pause")}, {QStringLiteral("value"), paused}}); }

void DrmPlayback::seek(double seconds) { post({{QStringLiteral("cmd"), QStringLiteral("seek")}, {QStringLiteral("t"), std::max(0.0, seconds)}}); }

void DrmPlayback::setVolume(double volume, bool muted)
{
    post({{QStringLiteral("cmd"), QStringLiteral("volume")}, {QStringLiteral("v"), std::clamp(volume, 0.0, 1.0)}, {QStringLiteral("muted"), muted}});
}

void DrmPlayback::selectAudio(int id) { post({{QStringLiteral("cmd"), QStringLiteral("audio")}, {QStringLiteral("id"), id}}); }

void DrmPlayback::selectText(int id) { post({{QStringLiteral("cmd"), QStringLiteral("text")}, {QStringLiteral("id"), id}}); }

// why it did not play, in words (Shaka Player's codes)
static QString reason(int code)
{
    switch (code) {
    case 6001: // no such protection here
    case 6002:
        return DrmPlayback::tr("This computer cannot play this kind of protected video.");
    case 6007: // the licence server's answer: an error, or none
        return DrmPlayback::tr("Its licence server did not give a licence.");
    case 6008:
    case 6006:
        return DrmPlayback::tr("Windows refused its licence.");
    case 6012:
        return DrmPlayback::tr("It names no licence server.");
    case 6014:
        return DrmPlayback::tr("Its licence has expired.");
    case 4012: // what the licence asks of the screen (HDCP), or of this computer
    case 4036:
        return DrmPlayback::tr("This screen or computer does not meet what its licence asks for.");
    case 1001:
    case 1002:
    case 1003:
        return DrmPlayback::tr("Its server did not answer.");
    default:
        return code ? DrmPlayback::tr("It could not play (%1).").arg(code) : DrmPlayback::tr("It could not play.");
    }
}

// what the page says
void DrmPlayback::received(const QString &json)
{
    const QJsonObject m = QJsonDocument::fromJson(json.toUtf8()).object();
    const QString ev = m.value(QStringLiteral("ev")).toString();
    if (ev == u"ready") {
        // (what this computer can play, for the log)
        QStringList systems;
        const QJsonObject ks = m.value(QStringLiteral("keySystems")).toObject();
        for (auto it = ks.constBegin(); it != ks.constEnd(); ++it)
            systems << it.key() + (it.value().toBool() ? QStringLiteral(" yes") : QStringLiteral(" no"));
        qCWarning(lcDrm).noquote() << "drm:" << m.value(QStringLiteral("version")).toString() << "ready"
                                   << (m.value(QStringLiteral("supported")).toBool() ? "" : "(browser not supported)") << "in"
                                   << m.value(QStringLiteral("agent")).toString();
        qCWarning(lcDrm).noquote() << "drm: this computer:" << systems.join(QStringLiteral(", "));
        m_ready = true;
        if (!m_pending.isEmpty()) {
            QVariantMap load = m_pending;
            load.insert(QStringLiteral("cmd"), QStringLiteral("load"));
            post(load);
        }
    } else if (ev == u"state") {
        emit state(m.value(QStringLiteral("t")).toDouble(), m.value(QStringLiteral("d")).toDouble(), m.value(QStringLiteral("paused")).toBool(),
                   m.value(QStringLiteral("buffering")).toBool(), m.value(QStringLiteral("seekable")).toBool());
    } else if (ev == u"playing") {
        qCWarning(lcDrm).noquote() << "drm: playing," << m.value(QStringLiteral("width")).toInt() << "x" << m.value(QStringLiteral("height")).toInt();
        emit started(m.value(QStringLiteral("width")).toInt(), m.value(QStringLiteral("height")).toInt());
    } else if (ev == u"ended") {
        emit ended();
    } else if (ev == u"error") {
        const QString message = m.value(QStringLiteral("message")).toString();
        const int code = m.value(QStringLiteral("code")).toInt();
        qCWarning(lcDrm).noquote() << "drm: error" << code << message << m.value(QStringLiteral("data")).toString().left(1500);
        emit failed(reason(code));
    } else if (ev == u"tracks") {
        emit tracks(m.value(QStringLiteral("audio")).toArray().toVariantList(), m.value(QStringLiteral("text")).toArray().toVariantList());
    } else if (ev == u"log") {
        qCWarning(lcDrm).noquote() << "drm: page:" << m.value(QStringLiteral("line")).toString().left(1500);
    }
}

#endif // not macOS
