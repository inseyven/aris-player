// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: aris.browser.render() (see the header)
#include "pagerenderer.h"

#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLoggingCategory>
#include <QPointer>
#include <QWindow>

Q_LOGGING_CATEGORY(lcPages, "visiv.pages")

namespace {
PageRenderer *g_renderer = nullptr;
}

PageRenderer *PageRenderer::instance()
{
    return g_renderer;
}

#ifndef Q_OS_WIN

PageRenderer::PageRenderer(QObject *parent) : QObject(parent) { g_renderer = this; }
PageRenderer::~PageRenderer()
{
    if (g_renderer == this)
        g_renderer = nullptr;
}
QString PageRenderer::unavailable() { return tr("Pages are rendered only on Windows for now."); }
void PageRenderer::render(const Request &, const Done &done)
{
    const QString why = unavailable();
    QMetaObject::invokeMethod(this, [done, why] { done({}, why); }, Qt::QueuedConnection);
}
bool PageRenderer::checking() const { return false; }
QString PageRenderer::checkingSite() const { return {}; }
QString PageRenderer::checkingAddon() const { return {}; }
void PageRenderer::placeCheck(QWindow *, qreal, qreal, qreal, qreal) {}
void PageRenderer::cancelCheck() {}

#else

#include <windows.h>
#include <objbase.h>

#include "WebView2.h"

#include <QDir>
#include <QElapsedTimer>
#include <QRandomGenerator>
#include <QSet>
#include <QStandardPaths>
#include <QTimer>

#include <atomic>
#include <cmath>

namespace {

const wchar_t *const kHiddenClass = L"ArisPageRenderer";
const wchar_t *const kCheckClass = L"ArisPageCheck";
constexpr int kAtOnce = 2;              // pages loading at the same time
constexpr qint64 kHtmlLimit = 4 * 1024 * 1024;
constexpr int kMediaLimit = 40;
constexpr qint64 kCheckMs = 3 * 60 * 1000; // the person's time for a check
constexpr qint64 kCheckAfterMs = 5000;   // a check that may pass by itself first

QString hex(HRESULT hr) { return QStringLiteral("0x%1").arg(quint32(hr), 8, 16, QLatin1Char('0')); }
const wchar_t *wide(const QString &s) { return reinterpret_cast<const wchar_t *>(s.utf16()); }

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
using PermissionRequested = Handler<ICoreWebView2PermissionRequestedEventHandler, IID_ICoreWebView2PermissionRequestedEventHandler,
                                    ICoreWebView2 *, ICoreWebView2PermissionRequestedEventArgs *>;
using ResourceRequested = Handler<ICoreWebView2WebResourceRequestedEventHandler, IID_ICoreWebView2WebResourceRequestedEventHandler,
                                  ICoreWebView2 *, ICoreWebView2WebResourceRequestedEventArgs *>;
using ResponseReceived = Handler<ICoreWebView2WebResourceResponseReceivedEventHandler,
                                 IID_ICoreWebView2WebResourceResponseReceivedEventHandler, ICoreWebView2 *,
                                 ICoreWebView2WebResourceResponseReceivedEventArgs *>;
using DownloadStarting = Handler<ICoreWebView2DownloadStartingEventHandler, IID_ICoreWebView2DownloadStartingEventHandler,
                                 ICoreWebView2 *, ICoreWebView2DownloadStartingEventArgs *>;
using ScriptDone = Handler<ICoreWebView2ExecuteScriptCompletedHandler, IID_ICoreWebView2ExecuteScriptCompletedHandler, HRESULT, LPCWSTR>;

QString take(LPWSTR s)
{
    const QString out = s ? QString::fromWCharArray(s) : QString();
    if (s)
        CoTaskMemFree(s);
    return out;
}

// a value ExecuteScript gives back (JSON), as a JSON value
QJsonValue fromScript(LPCWSTR json)
{
    if (!json)
        return {};
    const QByteArray text = "[" + QString::fromWCharArray(json).toUtf8() + "]";
    const QJsonDocument doc = QJsonDocument::fromJson(text);
    return doc.isArray() && !doc.array().isEmpty() ? doc.array().first() : QJsonValue();
}

// a JS string literal of `s`
QString literal(const QString &s)
{
    return QString::fromUtf8(QJsonDocument(QJsonArray{s}).toJson(QJsonDocument::Compact)).mid(1).chopped(1);
}

// the profile's name: the add-on's id, as WebView2 takes it
QString profileName(const QString &addon)
{
    QString out;
    for (const QChar c : addon)
        out += (c.isLetterOrNumber() && c.unicode() < 128) || c == u'-' || c == u'_' ? c : QChar(u'_');
    return QStringLiteral("addon-") + out.left(48);
}

// what a response is, as a video's or a song's ("" when it is not one: a
// piece of one, a page, a picture)
QString mediaType(const QString &url, const QString &mime)
{
    const QString path = QUrl(url).path().toLower();
    const QString m = mime.section(QLatin1Char(';'), 0, 0).trimmed().toLower();
    if (m == u"application/vnd.apple.mpegurl" || m == u"application/x-mpegurl" || m == u"audio/mpegurl" || path.endsWith(QLatin1String(".m3u8")))
        return QStringLiteral("hls");
    if (m == u"application/dash+xml" || path.endsWith(QLatin1String(".mpd")))
        return QStringLiteral("dash");
    // (a piece of a stream: not the stream)
    if (m == u"video/mp2t" || m == u"video/iso.segment" || path.endsWith(QLatin1String(".ts")) || path.endsWith(QLatin1String(".m4s")))
        return {};
    static const QStringList files{QStringLiteral(".mp4"), QStringLiteral(".m4v"), QStringLiteral(".webm"), QStringLiteral(".mkv"),
                                   QStringLiteral(".mov"), QStringLiteral(".mp3"), QStringLiteral(".m4a"), QStringLiteral(".aac"),
                                   QStringLiteral(".ogg"), QStringLiteral(".opus"), QStringLiteral(".flac")};
    for (const QString &f : files)
        if (path.endsWith(f))
            return QStringLiteral("file");
    if (m.startsWith(QLatin1String("video/")) || m.startsWith(QLatin1String("audio/")))
        return QStringLiteral("file");
    return {};
}

LRESULT CALLBACK plainProc(HWND hwnd, UINT message, WPARAM w, LPARAM l)
{
    // (the check: closing it is giving up)
    if (message == WM_CLOSE) {
        if (g_renderer)
            QMetaObject::invokeMethod(g_renderer, [] { if (g_renderer) g_renderer->cancelCheck(); }, Qt::QueuedConnection);
        return 0;
    }
    return DefWindowProcW(hwnd, message, w, l);
}

} // namespace

// WebView2 itself: one environment (its own folder, apart from protected
// video's) and the windows its pages live in
struct PageRenderer::Engine
{
    enum State { Idle, Starting, Ready, Failed };
    State state = Idle;
    QString error;
    Com<ICoreWebView2Environment> environment;
    HWND hidden = nullptr; // out of sight: where pages load
    HWND check = nullptr;  // over the sheet: where a check is shown
};

struct PageRenderer::Job
{
    Request request;
    Done done;
    Com<ICoreWebView2Controller> controller;
    Com<ICoreWebView2> view;
    QTimer *timer = nullptr;
    QElapsedTimer clock;
    qint64 paused = 0;       // time the person had the check
    qint64 shownAt = -1;
    qint64 lastRequest = 0;  // (for "idle")
    qint64 challengedAt = -1;
    qint64 mediaAt = -1;
    int status = 0;
    QString blocked;         // where its page was kept from going
    QString nonce;
    QJsonValue result;
    QString scriptError;
    QJsonArray media;
    QSet<QString> mediaSeen;
    bool loaded = false;
    bool ready = false;
    bool scriptSent = false;
    bool scriptDone = false;
    bool polling = false;
    bool collecting = false;
    bool finished = false;
    bool shown = false;

    qint64 elapsed() const { return clock.elapsed() - paused - (shownAt >= 0 ? clock.elapsed() - shownAt : 0); }
};

PageRenderer::PageRenderer(QObject *parent) : QObject(parent)
{
    g_renderer = this;
}

PageRenderer::~PageRenderer()
{
    for (const auto &job : std::vector(m_running))
        finish(job.get(), {}, QStringLiteral("ARIS is closing"));
    m_queue.clear();
    if (m_engine) {
        m_engine->environment.reset();
        if (m_engine->hidden)
            DestroyWindow(m_engine->hidden);
        if (m_engine->check)
            DestroyWindow(m_engine->check);
        delete m_engine;
    }
    if (g_renderer == this)
        g_renderer = nullptr;
}

QString PageRenderer::unavailable()
{
    HMODULE dll = loaderDll();
    if (!dll)
        return tr("WebView2Loader.dll is missing beside ARIS.exe.");
    auto version = reinterpret_cast<BrowserVersion>(GetProcAddress(dll, "GetAvailableCoreWebView2BrowserVersionString"));
    LPWSTR v = nullptr;
    if (!version || FAILED(version(nullptr, &v)) || !v)
        return tr("Rendering pages needs Microsoft Edge WebView2, which is not on this computer.");
    CoTaskMemFree(v);
    return {};
}

void PageRenderer::render(const Request &request, const Done &done)
{
    auto job = std::make_shared<Job>();
    job->request = request;
    job->request.timeoutMs = qBound(2000, request.timeoutMs, 25000); // (the add-on's answer waits 30 s)
    job->done = done;
    const QString why = unavailable();
    if (!why.isEmpty()) {
        QMetaObject::invokeMethod(this, [done, why] { done({}, why); }, Qt::QueuedConnection);
        return;
    }
    m_queue.push_back(job);
    next();
}

void PageRenderer::next()
{
    if (!m_engine)
        m_engine = new Engine;
    Engine *e = m_engine;
    if (e->state == Engine::Failed) {
        const auto queue = std::move(m_queue);
        m_queue.clear();
        for (const auto &job : queue)
            job->done({}, e->error);
        return;
    }
    if (e->state == Engine::Ready) {
        while (!m_queue.empty() && int(m_running.size()) < kAtOnce) {
            auto job = m_queue.front();
            m_queue.erase(m_queue.begin());
            m_running.push_back(job);
            start(job.get());
        }
        return;
    }
    if (e->state == Engine::Starting)
        return;

    e->state = Engine::Starting;
    // (WebView2 lives in a single-threaded apartment: the interface's thread)
    static const HRESULT apartment = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    Q_UNUSED(apartment)
    static const bool registered = [] {
        WNDCLASSW c{};
        c.lpfnWndProc = &plainProc;
        c.hInstance = GetModuleHandleW(nullptr);
        c.lpszClassName = kHiddenClass;
        RegisterClassW(&c);
        c.lpszClassName = kCheckClass;
        c.hbrBackground = static_cast<HBRUSH>(GetStockObject(WHITE_BRUSH));
        return RegisterClassW(&c) != 0;
    }();
    Q_UNUSED(registered)
    // out of sight, never in the taskbar or Alt+Tab; a page's size
    e->hidden = CreateWindowExW(WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, kHiddenClass, L"", WS_POPUP, -32000, -32000, 1280, 800,
                                nullptr, nullptr, GetModuleHandleW(nullptr), nullptr);
    ShowWindow(e->hidden, SW_SHOWNOACTIVATE);
    const QString data = QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                                                  + QStringLiteral("/webview2-pages"));
    // (a page out of sight runs as one in sight: its timers, its scripts)
    qputenv("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
            "--autoplay-policy=no-user-gesture-required --disable-background-timer-throttling "
            "--disable-renderer-backgrounding --disable-backgrounding-occluded-windows");
    auto create = reinterpret_cast<CreateEnvironment>(GetProcAddress(loaderDll(), "CreateCoreWebView2EnvironmentWithOptions"));
    QPointer<PageRenderer> self(this);
    const auto failed = [self](const QString &why) {
        if (!self || !self->m_engine)
            return;
        qCWarning(lcPages).noquote() << "pages:" << why;
        self->m_engine->state = Engine::Failed;
        self->m_engine->error = why;
        self->next();
    };
    auto *done = handler<EnvironmentDone>([self, failed](HRESULT hr, ICoreWebView2Environment *environment) -> HRESULT {
        if (!self || !self->m_engine)
            return S_OK;
        if (FAILED(hr) || !environment) {
            failed(tr("WebView2 did not start (%1).").arg(hex(hr)));
            return S_OK;
        }
        environment->AddRef();
        self->m_engine->environment.reset(environment);
        self->m_engine->state = Engine::Ready;
        self->next();
        return S_OK;
    });
    const HRESULT hr = create ? create(nullptr, wide(data), nullptr, done) : E_NOINTERFACE;
    done->Release();
    if (FAILED(hr))
        failed(tr("WebView2 did not start (%1).").arg(hex(hr)));
}

void PageRenderer::start(Job *job)
{
    job->clock.start();
    job->lastRequest = 0;
    job->nonce = QString::number(QRandomGenerator::global()->generate64(), 36);
    QPointer<PageRenderer> self(this);
    std::weak_ptr<Job> weak;
    for (const auto &j : m_running)
        if (j.get() == job)
            weak = j;
    // (its deadline, and the steps it waits for)
    job->timer = new QTimer(this);
    job->timer->setInterval(250);
    connect(job->timer, &QTimer::timeout, this, [this, weak] {
        if (auto j = weak.lock())
            tick(j.get());
    });
    job->timer->start();

    auto *made = handler<ControllerDone>([self, weak](HRESULT hr, ICoreWebView2Controller *controller) -> HRESULT {
        auto job = weak.lock();
        if (!self || !job || job->finished) {
            if (controller)
                controller->Close();
            return S_OK;
        }
        if (FAILED(hr) || !controller) {
            self->finish(job.get(), {}, tr("WebView2 did not start (%1).").arg(hex(hr)));
            return S_OK;
        }
        controller->AddRef();
        job->controller.reset(controller);
        controller->get_CoreWebView2(job->view.put());
        if (!job->view) {
            self->finish(job.get(), {}, tr("WebView2 did not start (no view)."));
            return S_OK;
        }
        const Request &r = job->request;
        Com<ICoreWebView2Settings> settings;
        if (SUCCEEDED(job->view->get_Settings(settings.put()))) {
            settings->put_AreDefaultContextMenusEnabled(FALSE);
            settings->put_AreDevToolsEnabled(qEnvironmentVariableIsSet("VISIV_PAGES_DEVTOOLS") ? TRUE : FALSE);
            settings->put_IsStatusBarEnabled(FALSE);
            settings->put_IsZoomControlEnabled(FALSE);
            settings->put_AreDefaultScriptDialogsEnabled(FALSE);
            settings->put_AreHostObjectsAllowed(FALSE);
            Com<ICoreWebView2Settings4> settings4;
            if (SUCCEEDED(settings->QueryInterface(IID_ICoreWebView2Settings4, reinterpret_cast<void **>(settings4.put())))) {
                settings4->put_IsGeneralAutofillEnabled(FALSE);
                settings4->put_IsPasswordAutosaveEnabled(FALSE);
            }
        }
        // (no sound out of sight)
        Com<ICoreWebView2_8> view8;
        if (SUCCEEDED(job->view->QueryInterface(IID_ICoreWebView2_8, reinterpret_cast<void **>(view8.put()))))
            view8->put_IsMuted(TRUE);
        EventRegistrationToken token;
        // its page: only where the add-on may go
        auto *going = handler<NavigationStarting>([weak](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *args) -> HRESULT {
            auto job = weak.lock();
            if (!job)
                return S_OK;
            LPWSTR uri = nullptr;
            args->get_Uri(&uri);
            const QUrl url(take(uri));
            QString why;
            if (url.scheme() == u"about" || (job->request.mayGo && job->request.mayGo(url, &why)))
                return S_OK;
            job->blocked = why.isEmpty() ? url.host() : why;
            qCWarning(lcPages).noquote() << "pages:" << job->request.addon << "kept from going to" << url.host() << why;
            args->put_Cancel(TRUE);
            return S_OK;
        });
        job->view->add_NavigationStarting(going, &token);
        going->Release();
        // its frames: anywhere on the web, but not at home
        auto *framing = handler<NavigationStarting>([weak](ICoreWebView2 *, ICoreWebView2NavigationStartingEventArgs *args) -> HRESULT {
            auto job = weak.lock();
            if (!job)
                return S_OK;
            LPWSTR uri = nullptr;
            args->get_Uri(&uri);
            const QUrl url(take(uri));
            const QString scheme = url.scheme().toLower();
            const bool web = scheme == u"https" || scheme == u"http";
            if (scheme == u"about" || scheme == u"data" || scheme == u"blob")
                return S_OK;
            if (!web || (!job->request.localNetwork && job->request.isHome && job->request.isHome(url.host())))
                args->put_Cancel(TRUE);
            return S_OK;
        });
        job->view->add_FrameNavigationStarting(framing, &token);
        framing->Release();
        auto *loaded = handler<NavigationCompleted>([self, weak](ICoreWebView2 *, ICoreWebView2NavigationCompletedEventArgs *args) -> HRESULT {
            auto job = weak.lock();
            if (!self || !job || job->finished)
                return S_OK;
            BOOL ok = FALSE;
            args->get_IsSuccess(&ok);
            int status = 0;
            Com<ICoreWebView2NavigationCompletedEventArgs2> args2;
            if (SUCCEEDED(args->QueryInterface(IID_ICoreWebView2NavigationCompletedEventArgs2, reinterpret_cast<void **>(args2.put()))))
                args2->get_HttpStatusCode(&status);
            if (status)
                job->status = status;
            // (an error page of the server's is still its page: a check is often one)
            if (ok || status) {
                job->loaded = true;
                return S_OK;
            }
            if (job->loaded)
                return S_OK; // (a later one: what is there stays)
            if (!job->blocked.isEmpty()) {
                self->finish(job.get(), {}, job->blocked);
                return S_OK;
            }
            COREWEBVIEW2_WEB_ERROR_STATUS error = COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN;
            args->get_WebErrorStatus(&error);
            if (error != COREWEBVIEW2_WEB_ERROR_STATUS_OPERATION_CANCELED)
                self->finish(job.get(), {}, tr("the page did not load (%1)").arg(int(error)));
            return S_OK;
        });
        job->view->add_NavigationCompleted(loaded, &token);
        loaded->Release();
        // what it asks for: nothing at home; and when (for "idle")
        auto *asked = handler<ResourceRequested>([self, weak](ICoreWebView2 *, ICoreWebView2WebResourceRequestedEventArgs *args) -> HRESULT {
            auto job = weak.lock();
            if (!self || !job)
                return S_OK;
            job->lastRequest = job->clock.elapsed();
            Com<ICoreWebView2WebResourceRequest> request;
            if (FAILED(args->get_Request(request.put())) || !request)
                return S_OK;
            LPWSTR uri = nullptr;
            request->get_Uri(&uri);
            const QUrl url(take(uri));
            const QString scheme = url.scheme().toLower();
            if ((scheme == u"http" || scheme == u"https") && !job->request.localNetwork && job->request.isHome
                && job->request.isHome(url.host()) && self->m_engine && self->m_engine->environment) {
                Com<ICoreWebView2WebResourceResponse> refused;
                if (SUCCEEDED(self->m_engine->environment->CreateWebResourceResponse(nullptr, 403, L"Forbidden", L"", refused.put())))
                    args->put_Response(refused.p);
            }
            return S_OK;
        });
        Com<ICoreWebView2_22> view22;
        if (SUCCEEDED(job->view->QueryInterface(IID_ICoreWebView2_22, reinterpret_cast<void **>(view22.put()))))
            view22->AddWebResourceRequestedFilterWithRequestSourceKinds(L"*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL,
                                                                        COREWEBVIEW2_WEB_RESOURCE_REQUEST_SOURCE_KINDS_ALL);
        else
            job->view->AddWebResourceRequestedFilter(L"*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL);
        job->view->add_WebResourceRequested(asked, &token);
        asked->Release();
        // its videos and songs (with what they were asked with)
        Com<ICoreWebView2_2> view2;
        if (r.captureMedia && SUCCEEDED(job->view->QueryInterface(IID_ICoreWebView2_2, reinterpret_cast<void **>(view2.put())))) {
            auto *answered = handler<ResponseReceived>([weak](ICoreWebView2 *, ICoreWebView2WebResourceResponseReceivedEventArgs *args) -> HRESULT {
                auto job = weak.lock();
                if (!job || job->finished)
                    return S_OK;
                job->lastRequest = job->clock.elapsed();
                Com<ICoreWebView2WebResourceRequest> request;
                Com<ICoreWebView2WebResourceResponseView> response;
                if (FAILED(args->get_Request(request.put())) || FAILED(args->get_Response(response.put())) || !request || !response)
                    return S_OK;
                int status = 0;
                response->get_StatusCode(&status);
                if (status < 200 || status >= 300)
                    return S_OK;
                LPWSTR uri = nullptr;
                request->get_Uri(&uri);
                const QString url = take(uri);
                QString mime;
                Com<ICoreWebView2HttpResponseHeaders> responseHeaders;
                if (SUCCEEDED(response->get_Headers(responseHeaders.put())) && responseHeaders) {
                    LPWSTR value = nullptr;
                    if (SUCCEEDED(responseHeaders->GetHeader(L"Content-Type", &value)))
                        mime = take(value);
                }
                const QString type = mediaType(url, mime);
                const QString scheme = QUrl(url).scheme();
                if (type.isEmpty() || (scheme != u"https" && scheme != u"http") || job->mediaSeen.contains(url)
                    || job->media.size() >= kMediaLimit)
                    return S_OK;
                job->mediaSeen.insert(url);
                QJsonObject headers;
                Com<ICoreWebView2HttpRequestHeaders> requestHeaders;
                if (SUCCEEDED(request->get_Headers(requestHeaders.put())) && requestHeaders) {
                    for (const wchar_t *name : {L"Referer", L"Origin", L"User-Agent", L"Cookie"}) {
                        LPWSTR value = nullptr;
                        if (SUCCEEDED(requestHeaders->GetHeader(name, &value))) {
                            const QString v = take(value);
                            if (!v.isEmpty())
                                headers.insert(QString::fromWCharArray(name), v);
                        }
                    }
                }
                job->media.append(QJsonObject{{QStringLiteral("url"), url}, {QStringLiteral("type"), type},
                                              {QStringLiteral("mime"), mime.section(QLatin1Char(';'), 0, 0).trimmed()},
                                              {QStringLiteral("headers"), headers}});
                if (job->mediaAt < 0)
                    job->mediaAt = job->clock.elapsed();
                return S_OK;
            });
            view2->add_WebResourceResponseReceived(answered, &token);
            answered->Release();
        }
        // what its script gives back
        auto *message = handler<MessageReceived>([weak](ICoreWebView2 *, ICoreWebView2WebMessageReceivedEventArgs *args) -> HRESULT {
            auto job = weak.lock();
            LPWSTR json = nullptr;
            if (!job || FAILED(args->get_WebMessageAsJson(&json)))
                return S_OK;
            const QJsonObject o = QJsonDocument::fromJson(take(json).toUtf8()).object();
            if (o.value(QStringLiteral("aris")).toString() != job->nonce || job->scriptDone)
                return S_OK;
            job->scriptDone = true;
            if (o.value(QStringLiteral("ok")).toBool())
                job->result = fromScript(reinterpret_cast<LPCWSTR>(o.value(QStringLiteral("value")).toString().utf16()));
            else
                job->scriptError = o.value(QStringLiteral("error")).toString().left(500);
            return S_OK;
        });
        job->view->add_WebMessageReceived(message, &token);
        message->Release();
        // no windows, no downloads, nothing asked of the person
        auto *windows = handler<NewWindowRequested>([](ICoreWebView2 *, ICoreWebView2NewWindowRequestedEventArgs *args) -> HRESULT {
            args->put_Handled(TRUE);
            return S_OK;
        });
        job->view->add_NewWindowRequested(windows, &token);
        windows->Release();
        Com<ICoreWebView2_4> view4;
        if (SUCCEEDED(job->view->QueryInterface(IID_ICoreWebView2_4, reinterpret_cast<void **>(view4.put())))) {
            auto *download = handler<DownloadStarting>([](ICoreWebView2 *, ICoreWebView2DownloadStartingEventArgs *args) -> HRESULT {
                args->put_Cancel(TRUE);
                args->put_Handled(TRUE);
                return S_OK;
            });
            view4->add_DownloadStarting(download, &token);
            download->Release();
        }
        auto *permission = handler<PermissionRequested>([](ICoreWebView2 *, ICoreWebView2PermissionRequestedEventArgs *args) -> HRESULT {
            args->put_State(COREWEBVIEW2_PERMISSION_STATE_DENY);
            return S_OK;
        });
        job->view->add_PermissionRequested(permission, &token);
        permission->Release();
        auto *crashed = handler<ProcessFailed>([self, weak](ICoreWebView2 *, ICoreWebView2ProcessFailedEventArgs *args) -> HRESULT {
            auto job = weak.lock();
            COREWEBVIEW2_PROCESS_FAILED_KIND kind = COREWEBVIEW2_PROCESS_FAILED_KIND_BROWSER_PROCESS_EXITED;
            args->get_ProcessFailedKind(&kind);
            if (self && job)
                self->finish(job.get(), {}, tr("the page stopped (%1)").arg(int(kind)));
            return S_OK;
        });
        job->view->add_ProcessFailed(crashed, &token);
        crashed->Release();
        RECT bounds{0, 0, 1280, 800};
        controller->put_Bounds(bounds);
        controller->put_IsVisible(TRUE);
        job->view->Navigate(wide(r.url.toString(QUrl::FullyEncoded)));
        return S_OK;
    });
    // a profile of its own (its cookies, its storage), where WebView2 has them
    HRESULT hr = E_NOINTERFACE;
    Com<ICoreWebView2Environment10> environment10;
    if (SUCCEEDED(m_engine->environment->QueryInterface(IID_ICoreWebView2Environment10, reinterpret_cast<void **>(environment10.put())))) {
        Com<ICoreWebView2ControllerOptions> options;
        if (SUCCEEDED(environment10->CreateCoreWebView2ControllerOptions(options.put())) && options) {
            options->put_ProfileName(wide(profileName(job->request.addon)));
            options->put_IsInPrivateModeEnabled(FALSE);
            hr = environment10->CreateCoreWebView2ControllerWithOptions(m_engine->hidden, options.p, made);
        }
    }
    if (FAILED(hr))
        hr = m_engine->environment->CreateCoreWebView2Controller(m_engine->hidden, made);
    made->Release();
    if (FAILED(hr))
        finish(job, {}, tr("WebView2 did not start (%1).").arg(hex(hr)));
}

// every quarter of a second: is it ready, is it asking for a check, is
// it out of time
void PageRenderer::tick(Job *job)
{
    if (job->finished || job->collecting)
        return;
    // the person has it: their time, not the page's
    if (job->shown) {
        if (job->clock.elapsed() - job->shownAt > kCheckMs) {
            finish(job, {}, tr("the website’s check was not done in time"));
            return;
        }
    } else if (job->elapsed() > job->request.timeoutMs) {
        // what it has, if it is far enough (the videos it found, or none)
        if (job->ready && (!job->scriptSent || job->scriptDone))
            collect(job);
        else
            finish(job, {}, job->ready ? tr("its script in the page did not answer in time")
                                       : tr("the page was not ready in time (%1)").arg(job->request.waitFor.isEmpty()
                                                                                          ? QStringLiteral("load") : job->request.waitFor));
        return;
    }
    if (!job->loaded || job->polling || !job->view)
        return;
    const QString waitFor = job->request.waitFor.isEmpty() ? QStringLiteral("load") : job->request.waitFor;
    // (what a check of the usual kinds shows, and the add-on's own idea of one)
    const QString script = QStringLiteral(
        "(function(){var sel=%1,own=%2,check=false,ready=false;"
        "var known=['#challenge-form','#challenge-running','#cf-challenge-running','.cf-turnstile',"
        "'iframe[src*=\"challenges.cloudflare.com\"]','iframe[src*=\"hcaptcha.com\"]','iframe[src*=\"/recaptcha/\"]',"
        "'.g-recaptcha','.h-captcha','#ddg-captcha'];if(own)known.push(own);"
        "for(var i=0;i<known.length&&!check;i++){try{check=!!document.querySelector(known[i])}catch(e){}}"
        "if(!check)check=/^(just a moment|un momento|attention required|checking your browser|ddos-guard|verify you are human|one more step)/i.test(document.title||'');"
        "if(sel==='load'||sel==='idle')ready=document.readyState==='complete';"
        "else{try{ready=document.readyState!=='loading'&&!!document.querySelector(sel)}catch(e){return{bad:true}}}"
        "return{ready:ready,check:check};})()")
                               .arg(literal(waitFor), literal(job->request.challenge));
    job->polling = true;
    QPointer<PageRenderer> self(this);
    std::weak_ptr<Job> weak;
    for (const auto &j : m_running)
        if (j.get() == job)
            weak = j;
    auto *done = handler<ScriptDone>([self, weak, waitFor](HRESULT hr, LPCWSTR json) -> HRESULT {
        auto job = weak.lock();
        if (!self || !job || job->finished)
            return S_OK;
        job->polling = false;
        if (FAILED(hr))
            return S_OK;
        const QJsonObject o = fromScript(json).toObject();
        if (o.value(QStringLiteral("bad")).toBool()) {
            self->finish(job.get(), {}, QStringLiteral("waitFor is not a CSS selector: %1").arg(waitFor.left(120)));
            return S_OK;
        }
        const bool check = o.value(QStringLiteral("check")).toBool();
        bool ready = o.value(QStringLiteral("ready")).toBool();
        if (waitFor == u"idle")
            ready = ready && job->clock.elapsed() - job->lastRequest > 800;
        // a check: a moment to pass by itself, then the person's
        if (check) {
            if (job->challengedAt < 0)
                job->challengedAt = job->clock.elapsed();
            if (!job->shown && job->clock.elapsed() - job->challengedAt > kCheckAfterMs)
                self->showCheck(job.get());
            return S_OK;
        }
        job->challengedAt = -1;
        // (done: the sheet away, the page goes on out of sight)
        if (job->shown)
            self->hideCheck(job.get());
        if (!ready || job->shown)
            return S_OK;
        job->ready = true;
        // the add-on's own script, in the page (its answer, by message)
        if (!job->request.script.isEmpty() && !job->scriptSent) {
            job->scriptSent = true;
            const QString run = QStringLiteral(
                "(async function(){var n=%1;try{var f=(%2);var v=await (typeof f==='function'?f():f);"
                "chrome.webview.postMessage({aris:n,ok:true,value:JSON.stringify(v===undefined?null:v)})}"
                "catch(e){chrome.webview.postMessage({aris:n,ok:false,error:String(e&&e.message||e)})}})()")
                                    .arg(literal(job->nonce), job->request.script);
            auto *sent = handler<ScriptDone>([](HRESULT, LPCWSTR) -> HRESULT { return S_OK; });
            job->view->ExecuteScript(wide(run), sent);
            sent->Release();
            return S_OK;
        }
        if (job->scriptSent && !job->scriptDone)
            return S_OK;
        // its videos: until one comes (and a moment for the others)
        if (job->request.captureMedia && (job->mediaAt < 0 || job->clock.elapsed() - job->mediaAt < 700))
            return S_OK;
        self->collect(job.get());
        return S_OK;
    });
    if (FAILED(job->view->ExecuteScript(wide(script), done)))
        job->polling = false;
    done->Release();
}

// what it gives back: the page as it is now
void PageRenderer::collect(Job *job)
{
    if (job->collecting || job->finished || !job->view)
        return;
    job->collecting = true;
    QPointer<PageRenderer> self(this);
    std::weak_ptr<Job> weak;
    for (const auto &j : m_running)
        if (j.get() == job)
            weak = j;
    auto *done = handler<ScriptDone>([self, weak](HRESULT, LPCWSTR json) -> HRESULT {
        auto job = weak.lock();
        if (!self || !job || job->finished)
            return S_OK;
        QString html = fromScript(json).toString();
        if (html.size() > kHtmlLimit)
            html.truncate(int(kHtmlLimit));
        LPWSTR source = nullptr;
        job->view->get_Source(&source);
        QJsonObject result{{QStringLiteral("url"), take(source)}, {QStringLiteral("status"), job->status},
                           {QStringLiteral("html"), html}, {QStringLiteral("result"), job->result},
                           {QStringLiteral("media"), job->media}};
        if (!job->scriptError.isEmpty())
            result.insert(QStringLiteral("error"), job->scriptError);
        self->finish(job.get(), result, {});
        return S_OK;
    });
    if (FAILED(job->view->ExecuteScript(L"document.documentElement?document.documentElement.outerHTML:''", done)))
        finish(job, {}, tr("the page could not be read"));
    done->Release();
}

void PageRenderer::finish(Job *job, const QJsonObject &result, const QString &error)
{
    if (job->finished)
        return;
    job->finished = true;
    if (job->shown)
        hideCheck(job);
    if (job->timer) {
        job->timer->stop();
        job->timer->deleteLater();
        job->timer = nullptr;
    }
    if (job->controller)
        job->controller->Close();
    job->view.reset();
    job->controller.reset();
    std::shared_ptr<Job> keep;
    for (auto it = m_running.begin(); it != m_running.end(); ++it) {
        if (it->get() == job) {
            keep = *it;
            m_running.erase(it);
            break;
        }
    }
    if (!error.isEmpty())
        qCWarning(lcPages).noquote() << "pages:" << job->request.addon << job->request.url.host() << error;
    if (job->done)
        job->done(result, error);
    // (the next, once this one is put away)
    QTimer::singleShot(0, this, [this] { next(); });
}

// ---- a check, for the person ------------------------------------------------------

bool PageRenderer::checking() const { return m_check != nullptr; }

QString PageRenderer::checkingSite() const
{
    return m_check ? m_check->request.url.host().remove(QRegularExpression(QStringLiteral("^www\\."))) : QString();
}

QString PageRenderer::checkingAddon() const { return m_check ? m_check->request.addonName : QString(); }

void PageRenderer::showCheck(Job *job)
{
    if (m_check && m_check != job) {
        finish(job, {}, tr("the website asks to check that a person is there (another check is open)"));
        return;
    }
    job->shown = true;
    job->shownAt = job->clock.elapsed();
    m_check = job;
    if (job->request.waiting)
        job->request.waiting(true);
    emit checkingChanged();
}

void PageRenderer::hideCheck(Job *job)
{
    if (!job->shown)
        return;
    job->paused += job->clock.elapsed() - job->shownAt;
    job->shown = false;
    job->shownAt = -1;
    if (job->controller && m_engine) {
        job->controller->put_ParentWindow(m_engine->hidden);
        job->controller->put_Bounds(RECT{0, 0, 1280, 800});
    }
    HWND owner = nullptr;
    if (m_engine && m_engine->check) {
        owner = GetWindow(m_engine->check, GW_OWNER);
        ShowWindow(m_engine->check, SW_HIDE);
    }
    if (owner)
        SetForegroundWindow(owner);
    if (m_check == job)
        m_check = nullptr;
    if (job->request.waiting)
        job->request.waiting(false);
    emit checkingChanged();
}

void PageRenderer::placeCheck(QWindow *window, qreal x, qreal y, qreal width, qreal height)
{
    if (!m_check || !m_check->controller || !window || !m_engine)
        return;
    const HWND main = reinterpret_cast<HWND>(window->winId());
    const qreal dpr = window->devicePixelRatio();
    POINT at{LONG(std::lround(x * dpr)), LONG(std::lround(y * dpr))};
    ClientToScreen(main, &at);
    const int w = std::max(1, int(std::lround(width * dpr))), h = std::max(1, int(std::lround(height * dpr)));
    // a window of its own over the sheet's room, owned by ARIS's (always above it)
    if (!m_engine->check)
        m_engine->check = CreateWindowExW(WS_EX_TOOLWINDOW, kCheckClass, L"Aris", WS_POPUP | WS_CLIPCHILDREN, at.x, at.y, w, h, main,
                                          nullptr, GetModuleHandleW(nullptr), nullptr);
    SetWindowLongPtrW(m_engine->check, GWLP_HWNDPARENT, reinterpret_cast<LONG_PTR>(main));
    SetWindowPos(m_engine->check, HWND_TOP, at.x, at.y, w, h, SWP_SHOWWINDOW);
    HWND parent = nullptr;
    m_check->controller->get_ParentWindow(&parent);
    if (parent != m_engine->check)
        m_check->controller->put_ParentWindow(m_engine->check);
    m_check->controller->put_Bounds(RECT{0, 0, w, h});
    m_check->controller->MoveFocus(COREWEBVIEW2_MOVE_FOCUS_REASON_PROGRAMMATIC);
}

void PageRenderer::cancelCheck()
{
    if (m_check)
        finish(m_check, {}, tr("the website’s check was not done"));
}

#endif
