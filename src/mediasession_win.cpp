// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "mediasession.h"
#include "mpvplayer.h"
#include "thumbnailer.h"

#include <QBuffer>
#include <QCoreApplication>
#include <QFileInfo>
#include <QPointer>
#include <QThreadPool>
#include <QUrl>
#include <QWindow>

#include <atomic>
#include <functional>

// ---------------------------------------------------------------------------
// Windows: SystemMediaTransportControls (WinRT, through the ABI)
// ---------------------------------------------------------------------------
#include <windows.h>
#include <eventtoken.h>
#include <inspectable.h>
#include <roapi.h>
#include <shcore.h>
#include <shlwapi.h>
#include <systemmediatransportcontrolsinterop.h>
#include <winstring.h>

// interfaces of Windows.Media (vtables as in windows.media.idl). Not in an
// anonymous namespace: GCC would see that nothing in this file implements
// them and treat every call as unreachable.
namespace visiv_winrt {

using WinBool = unsigned char;
struct IDisplayUpdater;
struct IMusicProperties;
struct IVideoProperties;
struct ITimeline;

const IID IID_Smtc = {0x99fa3ff4, 0x1742, 0x42a6, {0x90, 0x2e, 0x08, 0x7d, 0x41, 0xf9, 0x65, 0xec}};
const IID IID_Smtc2 = {0xea98d2f6, 0x7f3c, 0x4af2, {0xa5, 0x86, 0x72, 0x88, 0x98, 0x08, 0xef, 0xb1}};
const IID IID_Timeline = {0x5125316a, 0xc3a2, 0x475b, {0x85, 0x07, 0x93, 0x53, 0x4d, 0xc8, 0x8f, 0x15}};
// TypedEventHandler<SystemMediaTransportControls, ...EventArgs> (parameterized IIDs)
const IID IID_ButtonHandler = {0x0557e996, 0x7b23, 0x5bae, {0xaa, 0x81, 0xea, 0x0d, 0x67, 0x11, 0x43, 0xa4}};
const IID IID_PositionHandler = {0x44e34f15, 0xbdc0, 0x50a7, {0xac, 0xe4, 0x39, 0xe9, 0x1f, 0xb7, 0x53, 0xf1}};
const IID IID_StreamReferenceStatics = {0x857309dc, 0x3fbf, 0x4e7d, {0x98, 0x6f, 0xef, 0x3b, 0x1a, 0x07, 0xa9, 0x64}};
const IID IID_RandomAccessStream = {0x905a0fe1, 0xbc53, 0x11df, {0x8c, 0x49, 0x00, 0x1e, 0x4f, 0xc6, 0x86, 0xda}};
const IID IID_Interop = {0xddb0472d, 0xc911, 0x4a1f, {0x86, 0xd9, 0xdc, 0x3d, 0x71, 0xa9, 0x5f, 0x5a}};
const IID IID_Agile = {0x94ea2b94, 0xe9cc, 0x49e0, {0xc0, 0xff, 0xee, 0x64, 0xca, 0x8f, 0x5b, 0x90}};

struct ISmtc : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_PlaybackStatus(int *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_PlaybackStatus(int) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_DisplayUpdater(IDisplayUpdater **) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_SoundLevel(int *) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPlayEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPlayEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsStopEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsStopEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPauseEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPauseEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsRecordEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsRecordEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsFastForwardEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsFastForwardEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsRewindEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsRewindEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsPreviousEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsPreviousEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsNextEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsNextEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsChannelUpEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsChannelUpEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_IsChannelDownEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_IsChannelDownEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_ButtonPressed(IUnknown *handler, EventRegistrationToken *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_ButtonPressed(EventRegistrationToken token) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_PropertyChanged(IUnknown *handler, EventRegistrationToken *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_PropertyChanged(EventRegistrationToken token) = 0;
};

struct ISmtc2 : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_AutoRepeatMode(int *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AutoRepeatMode(int) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ShuffleEnabled(WinBool *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_ShuffleEnabled(WinBool) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_PlaybackRate(double *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_PlaybackRate(double) = 0;
    virtual HRESULT STDMETHODCALLTYPE UpdateTimelineProperties(ITimeline *) = 0;
    virtual HRESULT STDMETHODCALLTYPE add_PlaybackPositionChangeRequested(IUnknown *handler, EventRegistrationToken *token) = 0;
    virtual HRESULT STDMETHODCALLTYPE remove_PlaybackPositionChangeRequested(EventRegistrationToken token) = 0;
    // (rate, shuffle and repeat requests follow; not used)
};

struct IDisplayUpdater : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_Type(int *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Type(int) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AppMediaId(HSTRING *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AppMediaId(HSTRING) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Thumbnail(IInspectable **) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Thumbnail(IInspectable *) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MusicProperties(IMusicProperties **) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_VideoProperties(IVideoProperties **) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_ImageProperties(IInspectable **) = 0;
    virtual HRESULT STDMETHODCALLTYPE CopyFromFileAsync(int, IInspectable *, IInspectable **) = 0;
    virtual HRESULT STDMETHODCALLTYPE ClearAll() = 0;
    virtual HRESULT STDMETHODCALLTYPE Update() = 0;
};

struct IMusicProperties : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_Title(HSTRING *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Title(HSTRING) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_AlbumArtist(HSTRING *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_AlbumArtist(HSTRING) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Artist(HSTRING *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Artist(HSTRING) = 0;
};

struct IVideoProperties : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_Title(HSTRING *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Title(HSTRING) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Subtitle(HSTRING *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Subtitle(HSTRING) = 0;
};

// Windows.Foundation.TimeSpan: 100 ns units
struct ITimeline : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_StartTime(INT64 *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_StartTime(INT64) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_EndTime(INT64 *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_EndTime(INT64) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MinSeekTime(INT64 *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_MinSeekTime(INT64) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_MaxSeekTime(INT64 *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_MaxSeekTime(INT64) = 0;
    virtual HRESULT STDMETHODCALLTYPE get_Position(INT64 *) = 0;
    virtual HRESULT STDMETHODCALLTYPE put_Position(INT64) = 0;
};

struct IButtonArgs : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_Button(int *) = 0;
};

struct IPositionArgs : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE get_RequestedPlaybackPosition(INT64 *) = 0;
};

struct IStreamReferenceStatics : IInspectable
{
    virtual HRESULT STDMETHODCALLTYPE CreateFromFile(IInspectable *, IInspectable **) = 0;
    virtual HRESULT STDMETHODCALLTYPE CreateFromUri(IInspectable *, IInspectable **) = 0;
    virtual HRESULT STDMETHODCALLTYPE CreateFromStream(IInspectable *, IInspectable **) = 0;
};

} // namespace visiv_winrt

namespace {
using namespace visiv_winrt;

// an HSTRING that frees itself
struct HString
{
    HSTRING h = nullptr;
    explicit HString(const QString &s) { WindowsCreateString(reinterpret_cast<LPCWSTR>(s.utf16()), UINT32(s.size()), &h); }
    ~HString() { if (h) WindowsDeleteString(h); }
    operator HSTRING() const { return h; }
};

template <typename T> struct Ref
{
    T *p = nullptr;
    ~Ref() { if (p) p->Release(); }
    T **put() { if (p) { p->Release(); p = nullptr; } return &p; }
    void **putVoid() { return reinterpret_cast<void **>(put()); }
    T *operator->() const { return p; }
    explicit operator bool() const { return p; }
};

// TypedEventHandler<SystemMediaTransportControls, Args>: called on a system
// thread, forwards to the GUI thread
template <typename Args>
class Handler final : public IUnknown
{
public:
    Handler(const IID &iid, std::function<void(Args *)> fn) : m_iid(iid), m_fn(std::move(fn)) {}
    HRESULT STDMETHODCALLTYPE QueryInterface(REFIID riid, void **out) override
    {
        if (IsEqualIID(riid, IID_IUnknown) || IsEqualIID(riid, m_iid) || IsEqualIID(riid, IID_Agile)) {
            *out = this;
            AddRef();
            return S_OK;
        }
        *out = nullptr;
        return E_NOINTERFACE;
    }
    ULONG STDMETHODCALLTYPE AddRef() override { return ++m_refs; }
    ULONG STDMETHODCALLTYPE Release() override
    {
        const ULONG r = --m_refs;
        if (r == 0)
            delete this;
        return r;
    }
    // the delegate's Invoke(sender, args)
    virtual HRESULT STDMETHODCALLTYPE Invoke(IInspectable *, Args *args)
    {
        if (args)
            m_fn(args);
        return S_OK;
    }

private:
    ~Handler() = default;
    IID m_iid;
    std::function<void(Args *)> m_fn;
    std::atomic<ULONG> m_refs{1};
};

} // namespace

struct MediaSession::Backend
{
    Ref<ISmtc> smtc;
    Ref<ISmtc2> smtc2;
    Ref<IDisplayUpdater> updater;
    EventRegistrationToken buttonToken{};
    EventRegistrationToken positionToken{};
    QImage artwork;
};

MediaSession::MediaSession(MpvPlayer *player, QObject *parent)
    : QObject(parent)
    , m_player(player)
    , d(std::make_unique<Backend>())
{
}

MediaSession::~MediaSession()
{
    if (d->smtc) {
        d->smtc->remove_ButtonPressed(d->buttonToken);
        if (d->smtc2)
            d->smtc2->remove_PlaybackPositionChangeRequested(d->positionToken);
    }
}

void MediaSession::attach(QWindow *window)
{
    if (!window || d->smtc)
        return;
    Ref<ISystemMediaTransportControlsInterop> interop;
    const HString cls(QStringLiteral("Windows.Media.SystemMediaTransportControls"));
    if (FAILED(RoGetActivationFactory(cls, IID_Interop, interop.putVoid())) || !interop)
        return;
    if (FAILED(interop->GetForWindow(reinterpret_cast<HWND>(window->winId()), IID_Smtc, d->smtc.putVoid())) || !d->smtc)
        return;
    d->smtc->QueryInterface(IID_Smtc2, d->smtc2.putVoid());
    d->smtc->get_DisplayUpdater(d->updater.put());

    QPointer<MediaSession> self(this);
    auto *buttons = new Handler<IButtonArgs>(IID_ButtonHandler, [self](IButtonArgs *args) {
        int button = -1;
        args->get_Button(&button);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, button] {
            if (!self)
                return;
            MpvPlayer *p = self->m_player;
            switch (button) {
            case 0: p->setPaused(false); break; // Play
            case 1: p->setPaused(true); break;  // Pause
            case 2: p->stop(); break;           // Stop
            case 4: p->seekRelative(10); break; // FastForward
            case 5: p->seekRelative(-10); break; // Rewind
            case 6: p->next(); break;
            case 7: p->previous(); break;
            default: break;
            }
        }, Qt::QueuedConnection);
    });
    d->smtc->add_ButtonPressed(buttons, &d->buttonToken);
    buttons->Release();

    if (d->smtc2) {
        auto *seek = new Handler<IPositionArgs>(IID_PositionHandler, [self](IPositionArgs *args) {
            INT64 position = 0;
            args->get_RequestedPlaybackPosition(&position);
            QMetaObject::invokeMethod(QCoreApplication::instance(), [self, position] {
                if (self)
                    self->m_player->jumpTo(double(position) / 1e7);
            }, Qt::QueuedConnection);
        });
        d->smtc2->add_PlaybackPositionChangeRequested(seek, &d->positionToken);
        seek->Release();
    }

    d->smtc->put_IsEnabled(true);
    d->smtc->put_IsPlayEnabled(true);
    d->smtc->put_IsPauseEnabled(true);
    d->smtc->put_IsStopEnabled(true);
    d->smtc->put_IsNextEnabled(true);
    d->smtc->put_IsPreviousEnabled(true);
    d->smtc->put_IsFastForwardEnabled(true);
    d->smtc->put_IsRewindEnabled(true);

    connect(m_player, &MpvPlayer::pausedChanged, this, &MediaSession::updateStatus);
    connect(m_player, &MpvPlayer::idleChanged, this, &MediaSession::updateStatus);
    connect(m_player, &MpvPlayer::metadataChanged, this, &MediaSession::scheduleMetadata);
    connect(m_player, &MpvPlayer::tracksChanged, this, &MediaSession::scheduleMetadata);
    connect(m_player, &MpvPlayer::coverChanged, this, &MediaSession::scheduleMetadata);
    connect(m_player, &MpvPlayer::durationChanged, this, &MediaSession::updateTimeline);
    m_metadataTimer.setSingleShot(true);
    m_metadataTimer.setInterval(250);
    connect(&m_metadataTimer, &QTimer::timeout, this, &MediaSession::updateMetadata);
    // the system interpolates the position; it is corrected every few seconds
    m_timelineTimer.setInterval(5000);
    connect(&m_timelineTimer, &QTimer::timeout, this, &MediaSession::updateTimeline);
    updateStatus();
}

void MediaSession::updateStatus()
{
    if (!d->smtc)
        return;
    // Closed hides the panel; Playing / Paused
    d->smtc->put_PlaybackStatus(m_player->idle() ? 0 : (m_player->paused() ? 4 : 3));
    if (m_player->idle())
        m_timelineTimer.stop();
    else
        m_timelineTimer.start();
    updateTimeline();
}

void MediaSession::updateTimeline()
{
    if (!d->smtc2 || m_player->idle() || m_player->duration() <= 0)
        return;
    Ref<IInspectable> instance;
    const HString cls(QStringLiteral("Windows.Media.SystemMediaTransportControlsTimelineProperties"));
    if (FAILED(RoActivateInstance(cls, instance.put())) || !instance)
        return;
    Ref<ITimeline> timeline;
    if (FAILED(instance->QueryInterface(IID_Timeline, timeline.putVoid())) || !timeline)
        return;
    const INT64 end = INT64(m_player->duration() * 1e7);
    timeline->put_StartTime(0);
    timeline->put_EndTime(end);
    timeline->put_MinSeekTime(0);
    timeline->put_MaxSeekTime(end);
    timeline->put_Position(INT64(m_player->time() * 1e7));
    d->smtc2->UpdateTimelineProperties(timeline.p);
}

void MediaSession::scheduleMetadata()
{
    m_metadataTimer.start();
}

void MediaSession::updateMetadata()
{
    if (!d->updater || m_player->idle())
        return;
    const bool video = m_player->hasVideo();
    d->updater->put_Type(video ? 2 : 1);
    if (video) {
        Ref<IVideoProperties> props;
        if (SUCCEEDED(d->updater->get_VideoProperties(props.put())) && props) {
            props->put_Title(HString(m_player->title()));
            props->put_Subtitle(HString(m_player->artist()));
        }
    } else {
        Ref<IMusicProperties> props;
        if (SUCCEEDED(d->updater->get_MusicProperties(props.put())) && props) {
            props->put_Title(HString(m_player->title()));
            props->put_Artist(HString(m_player->artist()));
            props->put_AlbumArtist(HString(m_player->album()));
        }
    }

    // artwork: the cover, or a frame of the video (decoded off the GUI thread)
    if (m_player->hasCover()) {
        setArtwork(m_player->coverImage());
    } else if (video && QFileInfo(m_player->path()).isFile()) {
        const QString path = m_player->path();
        if (path != m_artworkFor) {
            m_artworkFor = path;
            const int request = ++m_artworkRequest;
            QPointer<MediaSession> self(this);
            QThreadPool::globalInstance()->start([self, path, request] {
                const QImage frame = Thumbnailer::frameAt(path, -1, 0.15, 480);
                QMetaObject::invokeMethod(QCoreApplication::instance(), [self, frame, request] {
                    if (self && request == self->m_artworkRequest)
                        self->setArtwork(frame);
                }, Qt::QueuedConnection);
            });
        } else {
            setArtwork(d->artwork);
        }
    } else {
        setArtwork(QImage());
    }
}

void MediaSession::setArtwork(const QImage &image)
{
    if (!d->updater)
        return;
    d->artwork = image;
    if (image.isNull()) {
        d->updater->put_Thumbnail(nullptr);
    } else {
        QByteArray png;
        QBuffer buffer(&png);
        buffer.open(QIODevice::WriteOnly);
        image.save(&buffer, "PNG");
        Ref<IStream> stream;
        stream.p = SHCreateMemStream(reinterpret_cast<const BYTE *>(png.constData()), UINT(png.size()));
        Ref<IInspectable> ras;
        Ref<IStreamReferenceStatics> statics;
        Ref<IInspectable> reference;
        const HString cls(QStringLiteral("Windows.Storage.Streams.RandomAccessStreamReference"));
        if (stream && SUCCEEDED(CreateRandomAccessStreamOverStream(stream.p, BSOS_DEFAULT, IID_RandomAccessStream, ras.putVoid()))
            && SUCCEEDED(RoGetActivationFactory(cls, IID_StreamReferenceStatics, statics.putVoid())) && statics
            && SUCCEEDED(statics->CreateFromStream(ras.p, reference.put())))
            d->updater->put_Thumbnail(reference.p);
    }
    d->updater->Update();
}

