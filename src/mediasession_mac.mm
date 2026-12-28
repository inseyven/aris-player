// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - the system's media controls on macOS: Now Playing (Control Center,
// the menu bar, the lock screen), the keyboard's media keys, AirPods
#include "mediasession.h"
#include "mpvplayer.h"
#include "thumbnailer.h"

#include <QCoreApplication>
#include <QFileInfo>
#include <QPointer>
#include <QThreadPool>

#import <AppKit/AppKit.h>
#import <MediaPlayer/MediaPlayer.h>
#include <IOKit/pwr_mgt/IOPMLib.h>

#include <cmath>

struct MediaSession::Backend
{
    NSImage *artwork = nil;
    NSMutableArray *targets = [NSMutableArray array];
    // the screen kept on (a video playing) or only the Mac awake (music)
    IOPMAssertionID awake = kIOPMNullAssertionID;
    int awakeKind = 0; // 0 none, 1 system, 2 display

    void keepAwake(int kind)
    {
        if (kind == awakeKind)
            return;
        if (awake != kIOPMNullAssertionID) {
            IOPMAssertionRelease(awake);
            awake = kIOPMNullAssertionID;
        }
        awakeKind = kind;
        if (kind == 0)
            return;
        const CFStringRef type = kind == 2 ? kIOPMAssertionTypePreventUserIdleDisplaySleep
                                           : kIOPMAssertionTypePreventUserIdleSystemSleep;
        if (IOPMAssertionCreateWithName(type, kIOPMAssertionLevelOn,
                                        kind == 2 ? CFSTR("ARIS is playing a video") : CFSTR("ARIS is playing music"),
                                        &awake) != kIOReturnSuccess)
            awake = kIOPMNullAssertionID;
    }
};

namespace {
// a command of the system's, done on the interface thread
template <typename F>
MPRemoteCommandHandlerStatus later(MediaSession *session, F f)
{
    QMetaObject::invokeMethod(session, f, Qt::QueuedConnection);
    return MPRemoteCommandHandlerStatusSuccess;
}
}

MediaSession::MediaSession(MpvPlayer *player, QObject *parent)
    : QObject(parent), m_player(player), d(std::make_unique<Backend>())
{
    MPRemoteCommandCenter *center = [MPRemoteCommandCenter sharedCommandCenter];
    MpvPlayer *p = player;
    auto add = [this](MPRemoteCommand *command, MPRemoteCommandHandlerStatus (^handler)(MPRemoteCommandEvent *)) {
        command.enabled = YES;
        [d->targets addObject:@[command, [command addTargetWithHandler:handler]]];
    };
    add(center.playCommand, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) { return later(this, [p] { p->setPaused(false); }); });
    add(center.pauseCommand, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) { return later(this, [p] { p->setPaused(true); }); });
    add(center.togglePlayPauseCommand, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) { return later(this, [p] { p->togglePause(); }); });
    add(center.stopCommand, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) { return later(this, [p] { p->stop(); }); });
    add(center.nextTrackCommand, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) { return later(this, [p] { p->next(); }); });
    add(center.previousTrackCommand, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *) { return later(this, [p] { p->previous(); }); });
    add(center.changePlaybackPositionCommand, ^MPRemoteCommandHandlerStatus(MPRemoteCommandEvent *e) {
        const double to = static_cast<MPChangePlaybackPositionCommandEvent *>(e).positionTime;
        return later(this, [p, to] { p->jumpTo(to); });
    });

    connect(player, &MpvPlayer::pausedChanged, this, &MediaSession::updateStatus);
    connect(player, &MpvPlayer::idleChanged, this, &MediaSession::updateStatus);
    connect(player, &MpvPlayer::metadataChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::tracksChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::tracksChanged, this, &MediaSession::updateStatus);
    connect(player, &MpvPlayer::listenOnlyChanged, this, &MediaSession::updateStatus);
    connect(player, &MpvPlayer::coverChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::durationChanged, this, &MediaSession::scheduleMetadata);
    connect(player, &MpvPlayer::fileLoaded, this, &MediaSession::scheduleMetadata);
    m_metadataTimer.setSingleShot(true);
    m_metadataTimer.setInterval(250);
    connect(&m_metadataTimer, &QTimer::timeout, this, &MediaSession::updateMetadata);
    // seeks: the system moves the time on by itself between them
    double last = 0;
    connect(player, &MpvPlayer::timeChanged, this, [this, last]() mutable {
        const double now = m_player->time();
        if (std::abs(now - last) > 2.0)
            updateTimeline();
        last = now;
    });
}

MediaSession::~MediaSession()
{
    d->keepAwake(0);
    for (NSArray *pair in d->targets)
        [(MPRemoteCommand *)pair[0] removeTarget:pair[1]];
    [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
}

void MediaSession::attach(QWindow *) {}

void MediaSession::updateStatus()
{
    const bool playing = !m_player->idle() && !m_player->paused();
    d->keepAwake(!playing ? 0 : m_player->hasVideo() && !m_player->listenOnly() ? 2 : 1);
    MPNowPlayingInfoCenter *center = [MPNowPlayingInfoCenter defaultCenter];
    center.playbackState = m_player->idle() ? MPNowPlayingPlaybackStateStopped
                           : m_player->paused() ? MPNowPlayingPlaybackStatePaused : MPNowPlayingPlaybackStatePlaying;
    if (m_player->idle())
        center.nowPlayingInfo = nil;
    else
        updateTimeline();
}

void MediaSession::updateTimeline()
{
    MPNowPlayingInfoCenter *center = [MPNowPlayingInfoCenter defaultCenter];
    if (m_player->idle() || !center.nowPlayingInfo) {
        if (!m_player->idle())
            scheduleMetadata();
        return;
    }
    NSMutableDictionary *info = [center.nowPlayingInfo mutableCopy];
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(m_player->time());
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(m_player->paused() ? 0.0 : m_player->speed());
    center.nowPlayingInfo = info;
}

void MediaSession::scheduleMetadata()
{
    m_metadataTimer.start();
}

void MediaSession::updateMetadata()
{
    if (m_player->idle()) {
        updateStatus();
        return;
    }
    if (m_player->hasCover()) {
        setArtwork(m_player->coverImage());
        m_artworkFor.clear();
    } else if (m_player->hasVideo() && QFileInfo(m_player->path()).isFile()) {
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
        }
    } else {
        d->artwork = nil;
        m_artworkFor.clear();
    }

    NSMutableDictionary *info = [NSMutableDictionary dictionary];
    info[MPMediaItemPropertyTitle] = m_player->title().toNSString();
    if (!m_player->artist().isEmpty())
        info[MPMediaItemPropertyArtist] = m_player->artist().toNSString();
    if (!m_player->album().isEmpty())
        info[MPMediaItemPropertyAlbumTitle] = m_player->album().toNSString();
    if (m_player->duration() > 0)
        info[MPMediaItemPropertyPlaybackDuration] = @(m_player->duration());
    info[MPNowPlayingInfoPropertyMediaType] = @(m_player->hasVideo() ? MPNowPlayingInfoMediaTypeVideo : MPNowPlayingInfoMediaTypeAudio);
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(m_player->time());
    info[MPNowPlayingInfoPropertyPlaybackRate] = @(m_player->paused() ? 0.0 : m_player->speed());
    if (d->artwork) {
        NSImage *image = d->artwork;
        info[MPMediaItemPropertyArtwork] = [[MPMediaItemArtwork alloc] initWithBoundsSize:image.size
                                                                           requestHandler:^NSImage *(CGSize) { return image; }];
    }
    MPNowPlayingInfoCenter *center = [MPNowPlayingInfoCenter defaultCenter];
    center.nowPlayingInfo = info;
    center.playbackState = m_player->paused() ? MPNowPlayingPlaybackStatePaused : MPNowPlayingPlaybackStatePlaying;
}

void MediaSession::setArtwork(const QImage &image)
{
    NSImage *artwork = nil;
    if (!image.isNull()) {
        CGImageRef cg = image.convertToFormat(QImage::Format_ARGB32_Premultiplied).toCGImage();
        if (cg) {
            artwork = [[NSImage alloc] initWithCGImage:cg size:NSMakeSize(image.width(), image.height())];
            CGImageRelease(cg);
        }
    }
    const bool changed = artwork != d->artwork;
    d->artwork = artwork;
    if (changed && !m_metadataTimer.isActive() && !m_player->idle())
        scheduleMetadata();
}
