// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "mirrorplayer.h"

#include <QDateTime>
#include "mpvplayer.h"
#include "settings.h"
#include "torrents.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QLoggingCategory>
#include <QMouseEvent>
#include <QScreen>

#include <QDir>
#include <QFile>
#include <QStandardPaths>

#include <mpv/client.h>
#ifdef Q_OS_WIN
#include <windows.h>
#include <dxgi1_6.h>
#include <vector>
#endif
#include <mpv/stream_cb.h>
#ifdef Q_OS_MACOS
#include "mirrorvideo_mac.h"
#endif

#include <algorithm>
#include <atomic>
#include <functional>
#include <cmath>
#include <thread>

Q_LOGGING_CATEGORY(lcMirror, "visiv.mirror")

namespace {
// the window on the other monitor: black, no frame, no pointer. It never
// takes the keyboard nor the mouse (mpv's own window inside it would keep
// every key from the app: Escape, the shortcuts); VS ends from the app
class Surface : public QWindow
{
public:
    // a double click on the picture: the whole monitor ↔ its work area
    // (mpv's own window, disabled, hands its clicks to this one)
    std::function<void()> doubleClicked;
protected:
    void mouseDoubleClickEvent(QMouseEvent *) override
    {
        if (doubleClicked)
            doubleClicked();
    }
};

// the whole monitor, or its work area (the taskbar stays: that monitor is
// still for using) — Settings › Advanced › Labs
void placeOn(QWindow *surface, QScreen *screen, bool full)
{
#ifdef Q_OS_MACOS
    MirrorVideo::place(surface, screen, full);
    return;
#endif
    if (full) {
        surface->setGeometry(screen->geometry());
        surface->showFullScreen();
    } else {
        if (surface->windowStates() & Qt::WindowFullScreen)
            surface->showNormal();
        surface->setGeometry(screen->availableGeometry());
        surface->show();
    }
}

// (`wanted`: the one chosen, with more than two of them)
QScreen *otherScreen(QWindow *main, const QString &wanted)
{
    const QScreen *mine = main ? main->screen() : QGuiApplication::primaryScreen();
    QScreen *first = nullptr;
    for (QScreen *s : QGuiApplication::screens()) {
        if (s == mine)
            continue;
        if (!first || (!wanted.isEmpty() && s->name() == wanted && first->name() != wanted))
            first = s;
    }
    return first;
}
} // namespace

MirrorPlayer::MirrorPlayer(MpvPlayer *player, Settings *settings, QObject *parent)
    : QObject(parent)
    , m_player(player)
    , m_settings(settings)
{
    m_tick.setInterval(100);
    connect(&m_tick, &QTimer::timeout, this, &MirrorPlayer::follow);
    connect(qGuiApp, &QGuiApplication::screenAdded, this, &MirrorPlayer::availableChanged);
    connect(settings, &Settings::labsVersusFullChanged, this, [this] {
        if (m_surface && m_surface->screen() && !qEnvironmentVariableIsSet("VISIV_VS_TEST"))
            place(m_surface, m_surface->screen());
    });
    connect(qGuiApp, &QGuiApplication::screenRemoved, this, [this] {
        emit availableChanged();
        // (its monitor gone: VS ends)
        if (m_surface && !QGuiApplication::screens().contains(m_surface->screen()))
            stop();
    });
}

MirrorPlayer::~MirrorPlayer()
{
    stop();
}

bool MirrorPlayer::available() const
{
    return QGuiApplication::screens().size() > 1 || qEnvironmentVariableIsSet("VISIV_VS_TEST");
}

#ifdef Q_OS_WIN
namespace {
// the white of SDR (Windows' own slider) of the monitor called `device` (\\.\DISPLAY1)
double sdrWhiteOf(const wchar_t *device)
{
    UINT32 paths = 0, modes = 0;
    if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &paths, &modes) != ERROR_SUCCESS)
        return 0;
    std::vector<DISPLAYCONFIG_PATH_INFO> p(paths);
    std::vector<DISPLAYCONFIG_MODE_INFO> m(modes);
    if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &paths, p.data(), &modes, m.data(), nullptr) != ERROR_SUCCESS)
        return 0;
    for (UINT32 i = 0; i < paths; ++i) {
        DISPLAYCONFIG_SOURCE_DEVICE_NAME name{};
        name.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, sizeof(name), p[i].sourceInfo.adapterId, p[i].sourceInfo.id};
        if (DisplayConfigGetDeviceInfo(&name.header) != ERROR_SUCCESS || wcscmp(name.viewGdiDeviceName, device) != 0)
            continue;
        DISPLAYCONFIG_SDR_WHITE_LEVEL level{};
        level.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SDR_WHITE_LEVEL, sizeof(level), p[i].targetInfo.adapterId, p[i].targetInfo.id};
        if (DisplayConfigGetDeviceInfo(&level.header) == ERROR_SUCCESS)
            return level.SDRWhiteLevel / 1000.0 * 80.0;
    }
    return 0;
}

// what Windows knows of the monitor `at`: its light and its color space
void addLight(QVariantMap *info, HMONITOR at)
{
    IDXGIFactory1 *factory = nullptr;
    if (FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1), reinterpret_cast<void **>(&factory))))
        return;
    IDXGIAdapter1 *adapter = nullptr;
    for (UINT a = 0; factory->EnumAdapters1(a, &adapter) == S_OK; ++a) {
        IDXGIOutput *output = nullptr;
        for (UINT o = 0; adapter->EnumOutputs(o, &output) == S_OK; ++o) {
            IDXGIOutput6 *full = nullptr;
            DXGI_OUTPUT_DESC1 d{};
            if (SUCCEEDED(output->QueryInterface(__uuidof(IDXGIOutput6), reinterpret_cast<void **>(&full)))) {
                if (SUCCEEDED(full->GetDesc1(&d)) && d.Monitor == at) {
                    const bool hdr = d.ColorSpace == DXGI_COLOR_SPACE_RGB_FULL_G2084_NONE_P2020;
                    info->insert(QStringLiteral("hdr"), hdr);
                    info->insert(QStringLiteral("bits"), int(d.BitsPerColor));
                    info->insert(QStringLiteral("peak"), double(d.MaxLuminance));
                    info->insert(QStringLiteral("black"), double(d.MinLuminance));
                    info->insert(QStringLiteral("white"), hdr ? sdrWhiteOf(d.DeviceName) : 0.0);
                    info->insert(QStringLiteral("width"), int(d.DesktopCoordinates.right - d.DesktopCoordinates.left));
                    info->insert(QStringLiteral("height"), int(d.DesktopCoordinates.bottom - d.DesktopCoordinates.top));
                }
                full->Release();
            }
            output->Release();
        }
        adapter->Release();
    }
    factory->Release();
}
} // namespace
#endif

QVariantList MirrorPlayer::monitors(QWindow *mainWindow) const
{
    QVariantList list;
    QWindow *top = mainWindow;
    while (top && top->transientParent())
        top = top->transientParent();
    QScreen *mine = top ? top->screen() : QGuiApplication::primaryScreen();
    QScreen *other = m_surface ? m_surface->screen() : otherScreen(top, m_wanted);
    for (QScreen *s : {mine, other}) {
        if (!s || (s == mine && !list.isEmpty()))
            continue;
        const QSize size = s->size() * s->devicePixelRatio();
        QVariantMap info{{QStringLiteral("name"), s->name()}, {QStringLiteral("width"), size.width()}, {QStringLiteral("height"), size.height()},
                         {QStringLiteral("rate"), s->refreshRate()}, {QStringLiteral("hdr"), false}, {QStringLiteral("bits"), 0},
                         {QStringLiteral("peak"), 0.0}, {QStringLiteral("black"), 0.0}, {QStringLiteral("white"), 0.0}};
#ifdef Q_OS_WIN
        if (auto *native = s->nativeInterface<QNativeInterface::QWindowsScreen>())
            addLight(&info, native->handle());
#elif defined(Q_OS_MACOS)
        MirrorVideo::addLight(&info, s);
#endif
        list << info;
    }
    return list;
}

int MirrorPlayer::others() const
{
    return std::max(0, int(QGuiApplication::screens().size()) - 1);
}

// the next of the other monitors (VS moves to it, if it is on)
void MirrorPlayer::chooseNext(QWindow *mainWindow)
{
    QWindow *top = mainWindow;
    while (top && top->transientParent())
        top = top->transientParent();
    const QScreen *mine = top ? top->screen() : QGuiApplication::primaryScreen();
    const QScreen *now = m_surface ? m_surface->screen() : otherScreen(top, m_wanted);
    QList<QScreen *> all;
    for (QScreen *s : QGuiApplication::screens())
        if (s != mine)
            all << s;
    if (all.size() < 2)
        return;
    QScreen *next = all.at((all.indexOf(const_cast<QScreen *>(now)) + 1) % all.size());
    m_wanted = next->name();
    if (m_surface) {
        m_surface->setScreen(next);
        place(m_surface, next);
        QTimer::singleShot(0, this, &MirrorPlayer::keepKeyboard);
    }
    emit activeChanged();
}

QUrl MirrorPlayer::pattern(const QString &name) const
{
    static const QStringList known{QStringLiteral("blacks"), QStringLiteral("peaks"), QStringLiteral("ramps"),
                                   QStringLiteral("motion"), QStringLiteral("sdr")};
    if (!known.contains(name))
        return {};
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/aris-patterns");
    const QString file = folder + QLatin1Char('/') + name + QStringLiteral(".mkv");
    QFile inside(QStringLiteral(":/patterns/") + name + QStringLiteral(".mkv"));
    if (!QFile::exists(file) || QFile(file).size() != inside.size()) {
        QDir().mkpath(folder);
        QFile::remove(file);
        if (!inside.copy(file))
            return {};
        QFile::setPermissions(file, QFile::ReadOwner | QFile::WriteOwner);
    }
    return QUrl::fromLocalFile(file);
}

QString MirrorPlayer::screenName() const
{
    return m_surface && m_surface->screen() ? m_surface->screen()->name() : QString();
}

void MirrorPlayer::place(QWindow *surface, QScreen *screen)
{
    placeOn(surface, screen, m_settings->labsVersusFull());
}

void MirrorPlayer::toggle(QWindow *mainWindow)
{
    if (active())
        stop();
    else
        start(mainWindow);
}

bool MirrorPlayer::setString(const char *name, const QByteArray &value)
{
    return m_mpv && mpv_set_property_string(m_mpv, name, value.constData()) >= 0;
}

void MirrorPlayer::start(QWindow *mainWindow)
{
    if (m_mpv)
        return;
    QScreen *screen = otherScreen(mainWindow, m_wanted);
    // (testing with one monitor: VISIV_VS_TEST, on its right half)
    const bool testing = !screen && qEnvironmentVariableIsSet("VISIV_VS_TEST");
    if (testing)
        screen = mainWindow ? mainWindow->screen() : QGuiApplication::primaryScreen();
    if (!screen) {
        qCWarning(lcMirror) << "VS: no other monitor";
        return;
    }
    auto *surface = new Surface;
    surface->doubleClicked = [this] {
        // (and the keyboard back to the app at once)
        m_settings->setLabsVersusFull(!m_settings->labsVersusFull());
        QTimer::singleShot(0, this, &MirrorPlayer::keepKeyboard);
    };
    surface->setTitle(QStringLiteral("%1 VS").arg(QGuiApplication::applicationDisplayName()));
    // (never the keyboard: it stays with the app; other windows go over it)
    surface->setFlags(Qt::Window | Qt::FramelessWindowHint | Qt::WindowDoesNotAcceptFocus);
    surface->setScreen(screen);
    if (testing) {
        const QRect g = screen->geometry();
        surface->setGeometry(g.x() + g.width() / 2, g.y(), g.width() / 2, g.height() / 2);
        surface->show();
    } else {
        place(surface, screen);
    }
    m_surface = surface;
    // where the keyboard is now (the app's window in use), else the top of
    // the window it was started from (a video's controls are a layer of the
    // main window that cannot hold the keyboard)
    QWindow *keys = QGuiApplication::focusWindow();
    if (!keys || keys == surface) {
        keys = mainWindow;
        while (keys && keys->transientParent())
            keys = keys->transientParent();
    }
    m_main = keys;

    m_mpv = mpv_create();
    if (!m_mpv) {
        delete surface;
        return;
    }
    const auto opt = [this](const char *name, const QString &value) {
        if (mpv_set_option_string(m_mpv, name, value.toUtf8().constData()) < 0)
            qCWarning(lcMirror) << "option" << name << "=" << value << "rejected";
    };
#ifndef Q_OS_MACOS
    opt("wid", QString::number(qint64(surface->winId())));
#endif
    opt("config", QStringLiteral("no"));
    opt("terminal", QStringLiteral("no"));
    opt("msg-level", QStringLiteral("all=warn"));
    opt("idle", QStringLiteral("yes"));
    opt("keep-open", QStringLiteral("yes"));
    opt("osc", QStringLiteral("no"));
    opt("osd-level", QStringLiteral("0"));
    opt("input-default-bindings", QStringLiteral("no"));
    opt("input-vo-keyboard", QStringLiteral("no"));
    opt("input-cursor", QStringLiteral("no"));
    // (the pointer shows over it, as over the rest of that monitor, and hides at rest)
    opt("cursor-autohide", QStringLiteral("1000"));
    opt("ytdl", QStringLiteral("no"));
    // the sound is the main player's
    opt("ao", QStringLiteral("null"));
    opt("aid", QStringLiteral("no"));
    opt("pause", QStringLiteral("yes"));
    // the picture made as the main one's, for this monitor
#ifdef Q_OS_MACOS
    opt("vo", QStringLiteral("libmpv")); // (drawn by MirrorVideo)
#else
    opt("vo", QStringLiteral("gpu-next,gpu,"));
#endif
    opt("profile", QStringLiteral("gpu-hq"));
    opt("scale", QStringLiteral("ewa_lanczossharp"));
    opt("cscale", QStringLiteral("ewa_lanczossharp"));
    opt("dither-depth", QStringLiteral("auto"));
    opt("tone-mapping", QStringLiteral("auto"));
    opt("hdr-compute-peak", QStringLiteral("auto"));
#ifdef Q_OS_WIN
    opt("gpu-api", QStringLiteral("d3d11"));
    opt("gpu-context", QStringLiteral("d3d11"));
    opt("target-colorspace-hint", QStringLiteral("yes"));
    opt("target-colorspace-hint-mode", m_settings->hdrMode() == 1 ? QStringLiteral("source") : QStringLiteral("target"));
    opt("hwdec", m_settings->hardwareDecoding() ? QStringLiteral("d3d11va") : QStringLiteral("no"));
#else
    opt("hwdec", m_settings->hardwareDecoding() ? QStringLiteral("auto-safe") : QStringLiteral("no"));
#endif
    if (mpv_initialize(m_mpv) < 0) {
        qCWarning(lcMirror) << "VS: mpv did not start";
        mpv_terminate_destroy(m_mpv);
        m_mpv = nullptr;
        delete surface;
        return;
    }
#ifdef Q_OS_MACOS
    m_video = MirrorVideo::create(surface, m_mpv);
    if (!m_video) {
        mpv_terminate_destroy(m_mpv);
        m_mpv = nullptr;
        delete surface;
        return;
    }
#endif
    // a torrent's files, read through the same engine
    if (TorrentEngine *engine = m_player->m_torrents) {
        struct Cookie { std::shared_ptr<TorrentEngine::Stream> stream; };
        mpv_stream_cb_add_ro(m_mpv, TorrentEngine::kProtocol, engine, [](void *user, char *uri, mpv_stream_cb_info *info) -> int {
            auto stream = static_cast<TorrentEngine *>(user)->openStream(QString::fromUtf8(uri));
            if (!stream)
                return MPV_ERROR_LOADING_FAILED;
            info->cookie = new Cookie{stream};
            info->read_fn = [](void *c, char *buf, uint64_t n) -> int64_t {
                return TorrentEngine::read(static_cast<Cookie *>(c)->stream.get(), buf, n);
            };
            info->seek_fn = [](void *c, int64_t offset) -> int64_t {
                const int64_t r = TorrentEngine::seek(static_cast<Cookie *>(c)->stream.get(), offset);
                return r < 0 ? MPV_ERROR_GENERIC : r;
            };
            info->size_fn = [](void *c) -> int64_t { return TorrentEngine::size(static_cast<Cookie *>(c)->stream.get()); };
            info->close_fn = [](void *c) { delete static_cast<Cookie *>(c); };
            info->cancel_fn = [](void *c) { TorrentEngine::cancel(static_cast<Cookie *>(c)->stream.get()); };
            return 0;
        });
    }
    mpv_set_wakeup_callback(m_mpv, [](void *self) {
        QMetaObject::invokeMethod(static_cast<MirrorPlayer *>(self), &MirrorPlayer::drainEvents, Qt::QueuedConnection);
    }, this);
    m_loaded.clear();
    m_ready = false;
    m_paused = true;
    m_speed = 1;
    m_ticks = 0;
    m_tick.start();
    // (the keyboard stays with the app)
    if (m_main) {
        QPointer<QWindow> main = m_main;
        for (int ms : {150, 600})
            QTimer::singleShot(ms, this, [main] { if (main) main->requestActivate(); });
    }
    qCInfo(lcMirror) << "VS on" << screen->name();
    emit activeChanged();
    follow();
}

void MirrorPlayer::stop()
{
    if (!m_mpv && !m_surface)
        return;
    // (untouched only to compare: what was on is on again)
    m_player->setUntouched(false);
    m_tick.stop();
    if (mpv_handle *mpv = m_mpv) {
        m_mpv = nullptr;
        mpv_set_wakeup_callback(mpv, nullptr, nullptr);
#ifdef Q_OS_MACOS
        // (what draws it goes before mpv does)
        delete m_video;
        m_video = nullptr;
#endif
        // (its video window is a child of ours: destroying it waits on this
        // thread's messages, so they keep coming meanwhile)
        std::atomic<bool> done{false};
        std::thread worker([mpv, &done] {
            mpv_terminate_destroy(mpv);
            done = true;
        });
        QElapsedTimer timer;
        timer.start();
        while (!done && timer.elapsed() < 5000)
            QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
        if (done)
            worker.join();
        else
            worker.detach();
    }
    if (m_surface)
        m_surface->deleteLater();
    m_surface = nullptr;
    m_loaded.clear();
    if (m_drift != 0) {
        m_drift = 0;
        emit driftChanged();
    }
    emit activeChanged();
}

void MirrorPlayer::drainEvents()
{
    while (m_mpv) {
        mpv_event *event = mpv_wait_event(m_mpv, 0);
        if (!event || event->event_id == MPV_EVENT_NONE)
            break;
        if (event->event_id == MPV_EVENT_FILE_LOADED) {
            m_ready = true;
            follow();
        } else if (event->event_id == MPV_EVENT_END_FILE) {
            m_ready = false;
        } else if (event->event_id == MPV_EVENT_SHUTDOWN) {
            break;
        }
    }
}

// a string property of the main player, the same here
void MirrorPlayer::copyString(const char *name)
{
    if (!m_player->m_mpv)
        return;
    char *theirs = mpv_get_property_string(m_player->m_mpv, name);
    char *mine = mpv_get_property_string(m_mpv, name);
    const QByteArray value = theirs ? QByteArray(theirs) : QByteArray();
    if (theirs && (!mine || qstrcmp(theirs, mine) != 0))
        setString(name, value);
    mpv_free(theirs);
    mpv_free(mine);
}

void MirrorPlayer::load(const QString &path)
{
    m_loaded = path;
    m_ready = false;
    // a link's headers, as the main player sends them
    for (const char *name : {"user-agent", "referrer", "http-header-fields"})
        copyString(name);
    const QByteArray file = path.toUtf8();
    const char *args[] = {"loadfile", file.constData(), "replace", nullptr};
    mpv_command_async(m_mpv, 0, args);
    setString("pause", "yes");
    m_paused = true;
}

// the keyboard never stays on VS's window (nor mpv's inside it): Escape and
// every shortcut belong to the app, so it goes back where VS was started
void MirrorPlayer::keepKeyboard()
{
    if (!m_surface || !m_main)
        return;
    bool taken = QGuiApplication::focusWindow() == m_surface.data();
#ifdef Q_OS_WIN
    const HWND surface = HWND(m_surface->winId());
    // mpv's own window inside ours takes no keys (its clicks go to ours): the
    // keyboard — Escape, every shortcut — stays with the app
    EnumChildWindows(surface, [](HWND child, LPARAM) -> BOOL {
        if (IsWindowEnabled(child))
            EnableWindow(child, FALSE);
        return TRUE;
    }, 0);
    const HWND front = GetForegroundWindow();
    const HWND focus = GetFocus();
    taken = taken || front == surface || IsChild(surface, front) || (focus && (focus == surface || IsChild(surface, focus)));
#endif
    // (and the app in front with no window of its own holding the keys:
    // the keyboard went somewhere it cannot be seen, mpv's window)
    if (!taken && QGuiApplication::applicationState() == Qt::ApplicationActive && !QGuiApplication::focusWindow())
        taken = true;
#ifdef Q_OS_WIN
    if (!taken && front) {
        DWORD pid = 0;
        GetWindowThreadProcessId(front, &pid);
        taken = pid == GetCurrentProcessId() && !QGuiApplication::focusWindow();
    }
#endif
    if (taken) {
        // (said once a second at most)
        static qint64 lastSaid = 0;
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (now - lastSaid > 1000) {
            lastSaid = now;
            qCWarning(lcMirror) << "VS: keyboard back to" << m_main->title() << m_main->objectName();
        }
        m_main->requestActivate();
#ifdef Q_OS_WIN
        const HWND main = HWND(m_main->winId());
        SetForegroundWindow(main);
        SetFocus(main);
#endif
    }
}

void MirrorPlayer::follow()
{
    if (!m_mpv || !m_player->m_mpv)
        return;
    keepKeyboard();
    char *path = mpv_get_property_string(m_player->m_mpv, "path");
    const QString playing = path ? QString::fromUtf8(path) : QString();
    mpv_free(path);
    if (playing.isEmpty() || m_player->idle()) {
        if (!m_loaded.isEmpty()) {
            const char *args[] = {"stop", nullptr};
            mpv_command_async(m_mpv, 0, args);
            m_loaded.clear();
            m_ready = false;
        }
        return;
    }
    if (playing != m_loaded) {
        load(playing);
        return;
    }
    if (!m_ready)
        return;

    // now and then: the subtitles and the picture's settings, as there
#ifdef Q_OS_MACOS
    if (m_ticks % 5 == 0)
        m_video->look(!m_player->hdrFormat().isEmpty());
#endif
    if (++m_ticks % 10 == 1) {

        for (const char *name : {"sid", "secondary-sid", "sub-delay", "sub-visibility", "sub-scale", "sub-pos",
                                 "vf", "video-crop", "video-aspect-override", "panscan", "video-rotate",
                                 "video-zoom", "glsl-shaders", "loop-file", "brightness", "contrast",
                                 "saturation", "gamma", "target-colorspace-hint-mode"})
            copyString(name);
    }

    double theirs = 0, mine = 0, speed = 1;
    int paused = 0;
    if (mpv_get_property(m_player->m_mpv, "time-pos", MPV_FORMAT_DOUBLE, &theirs) < 0
        || mpv_get_property(m_mpv, "time-pos", MPV_FORMAT_DOUBLE, &mine) < 0)
        return;
    mpv_get_property(m_player->m_mpv, "pause", MPV_FORMAT_FLAG, &paused);
    mpv_get_property(m_player->m_mpv, "speed", MPV_FORMAT_DOUBLE, &speed);
    if (bool(paused) != m_paused) {
        m_paused = paused;
        setString("pause", paused ? "yes" : "no");
    }
    const double diff = mine - theirs;
    if (m_ticks % 10 == 0)
        qCDebug(lcMirror) << "VS: main" << theirs << "here" << mine << "apart (ms)" << int(std::lround(diff * 1000));
    const int drift = int(std::lround(-diff * 1000));
    if (drift != m_drift) {
        m_drift = drift;
        emit driftChanged();
    }
    const auto seekTo = [this](double t) {
        const QByteArray at = QByteArray::number(t, 'f', 3);
        const char *args[] = {"seek", at.constData(), "absolute+exact", nullptr};
        mpv_command_async(m_mpv, 0, args);
    };
    double want = speed;
    if (std::abs(diff) > 0.5) {
        // far (a seek there, a slow start here): there at once
        seekTo(theirs + (paused ? 0 : 0.08));
    } else if (paused) {
        // still: on the very same frame
        if (std::abs(diff) > 0.02)
            seekTo(theirs);
    } else if (std::abs(diff) > 0.012) {
        // close: a little faster or slower until it is there (unseen)
        want = speed * (1 + std::clamp(-diff * 0.6, -0.04, 0.04));
    }
    if (std::abs(want - m_speed) > 0.0005) {
        m_speed = want;
        mpv_set_property(m_mpv, "speed", MPV_FORMAT_DOUBLE, &want);
    }
}
