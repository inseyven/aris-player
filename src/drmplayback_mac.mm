// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: protected video on macOS (see drmplayback.h): FairPlay, the only
// protection macOS has, played by AVFoundation. The keys stay inside the
// system; ARIS only carries its request to the add-on's licence server and
// the answer back. The picture is a layer of the system's, below the scene
// (MpvVideoItem puts it there).
#include "drmplayback.h"

#include <QCoreApplication>
#include <QLocale>
#include <QLoggingCategory>
#include <QPointer>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <cmath>

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>

Q_LOGGING_CATEGORY(lcDrm, "visiv.drm")

namespace {
NSURL *toNs(const QString &url) { return [NSURL URLWithString:QUrl(url).toString(QUrl::FullyEncoded).toNSString()]; }

// (what an address says of itself in the log: no query, no user)
QString said(const QString &url)
{
    return QUrl(url).adjusted(QUrl::RemoveQuery | QUrl::RemoveUserInfo | QUrl::RemoveFragment).toString();
}

// a licence as it comes: its bytes, or written as text (Base64, alone, in
// <ckc>…</ckc>, or in JSON's "ckc" or "license")
NSData *licenceOf(NSData *answer)
{
    NSString *text = [[NSString alloc] initWithData:answer encoding:NSUTF8StringEncoding];
    if (!text)
        return answer;
    text = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if ([text hasPrefix:@"{"]) {
        NSDictionary *o = [NSJSONSerialization JSONObjectWithData:answer options:0 error:nil];
        if ([o isKindOfClass:NSDictionary.class])
            for (NSString *key in @[@"ckc", @"CkcMessage", @"license", @"License"])
                if ([o[key] isKindOfClass:NSString.class]) {
                    text = o[key];
                    break;
                }
    }
    if ([text hasPrefix:@"<ckc>"] && [text hasSuffix:@"</ckc>"])
        text = [text substringWithRange:NSMakeRange(5, text.length - 11)];
    NSData *bytes = [[NSData alloc] initWithBase64EncodedString:text options:NSDataBase64DecodingIgnoreUnknownCharacters];
    return bytes.length > 0 ? bytes : answer;
}

bool sameLanguage(NSString *tag, const QString &wanted)
{
    if (tag.length == 0)
        return false;
    const QLocale::Language a = QLocale::codeToLanguage(QString::fromNSString(tag).section(QLatin1Char('-'), 0, 0), QLocale::AnyLanguageCode);
    return a != QLocale::AnyLanguage && a == QLocale::codeToLanguage(wanted.section(QLatin1Char('-'), 0, 0), QLocale::AnyLanguageCode);
}
}

// the keys: asked of the system, of the licence server, given to the system
@interface ArisFairPlay : NSObject <AVContentKeySessionDelegate>
@property(nonatomic) NSURL *licence;
@property(nonatomic) NSURL *certificateUrl;
@property(nonatomic) NSDictionary<NSString *, NSString *> *headers;
@property(nonatomic) NSString *shape; // how the request is sent: "" its bytes, "form", "json"
@property(nonatomic) NSString *contentId;
@property(nonatomic) NSData *certificate;
@property(nonatomic) NSURLSession *web;
@property(nonatomic) std::function<void(QString)> failed;
@property(nonatomic) std::function<void(QString)> log;
@end

@implementation ArisFairPlay
- (void)fail:(const QString &)why
{
    auto failed = self.failed;
    const QString words = why;
    dispatch_async(dispatch_get_main_queue(), ^{ if (failed) failed(words); });
}
- (void)say:(const QString &)line
{
    auto log = self.log;
    const QString words = line;
    dispatch_async(dispatch_get_main_queue(), ^{ if (log) log(words); });
}
- (void)contentKeySession:(AVContentKeySession *)session didProvideContentKeyRequest:(AVContentKeyRequest *)request { [self answer:request]; }
- (void)contentKeySession:(AVContentKeySession *)session didProvideRenewingContentKeyRequest:(AVContentKeyRequest *)request { [self answer:request]; }
- (void)contentKeySession:(AVContentKeySession *)session contentKeyRequest:(AVContentKeyRequest *)request didFailWithError:(NSError *)error
{
    [self say:QStringLiteral("the key failed: ") + QString::fromNSString(error.description).left(600)];
    [self fail:DrmPlayback::tr("macOS refused its licence.")];
}
- (void)answer:(AVContentKeyRequest *)request
{
    if (self.certificate) {
        [self ask:request];
        return;
    }
    // the service's certificate, once
    [[self.web dataTaskWithURL:self.certificateUrl completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        const NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? static_cast<NSHTTPURLResponse *>(response).statusCode : 0;
        if (error || status != 200 || data.length == 0) {
            [self say:QStringLiteral("its certificate did not come (%1)").arg(int(status))];
            [request processContentKeyResponseError:error ? error : [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil]];
            [self fail:DrmPlayback::tr("Its certificate could not be read.")];
            return;
        }
        self.certificate = data;
        [self ask:request];
    }] resume];
}
- (void)ask:(AVContentKeyRequest *)request
{
    // (what the key is called: what follows skd:// in the playlist)
    NSString *identifier = [request.identifier isKindOfClass:NSString.class] ? static_cast<NSString *>(request.identifier) : @"";
    NSString *name = self.contentId.length > 0 ? self.contentId
                     : [identifier hasPrefix:@"skd://"] ? [identifier substringFromIndex:6] : identifier;
    [request makeStreamingContentKeyRequestDataForApp:self.certificate contentIdentifier:[name dataUsingEncoding:NSUTF8StringEncoding] options:nil
                                    completionHandler:^(NSData *spc, NSError *error) {
        if (error || !spc) {
            [self say:QStringLiteral("no key request: ") + QString::fromNSString(error.description).left(600)];
            [request processContentKeyResponseError:error];
            [self fail:DrmPlayback::tr("macOS refused its licence.")];
            return;
        }
        NSMutableURLRequest *post = [NSMutableURLRequest requestWithURL:self.licence];
        post.HTTPMethod = @"POST";
        NSString *text = [spc base64EncodedStringWithOptions:0];
        if ([self.shape isEqualToString:@"form"]) {
            NSString *safe = [text stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
            NSString *asset = [name stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
            post.HTTPBody = [[NSString stringWithFormat:@"spc=%@&assetId=%@", safe, asset] dataUsingEncoding:NSUTF8StringEncoding];
            [post setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
        } else if ([self.shape isEqualToString:@"json"]) {
            post.HTTPBody = [NSJSONSerialization dataWithJSONObject:@{@"spc": text, @"assetId": name} options:0 error:nil];
            [post setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        } else {
            post.HTTPBody = spc;
            [post setValue:@"application/octet-stream" forHTTPHeaderField:@"Content-Type"];
        }
        [self.headers enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *) { [post setValue:value forHTTPHeaderField:key]; }];
        [self say:QStringLiteral("licence asked (%1 bytes)").arg(int(spc.length))];
        [[self.web dataTaskWithRequest:post completionHandler:^(NSData *data, NSURLResponse *response, NSError *failure) {
            const NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? static_cast<NSHTTPURLResponse *>(response).statusCode : 0;
            [self say:QStringLiteral("licence answered %1 (%2 bytes)").arg(int(status)).arg(int(data.length))];
            if (failure || status < 200 || status >= 300 || data.length == 0) {
                [request processContentKeyResponseError:failure ? failure : [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:nil]];
                [self fail:DrmPlayback::tr("Its licence server did not give a licence.")];
                return;
            }
            [request processContentKeyResponse:[AVContentKeyResponse contentKeyResponseWithFairPlayStreamingKeyResponseData:licenceOf(data)]];
        }] resume];
    }];
}
@end

struct DrmPlayback::Web
{
    AVPlayer *player = nil;
    AVPlayerItem *item = nil;
    AVPlayerLayer *layer = nil;
    AVContentKeySession *keys = nil;
    ArisFairPlay *fairPlay = nil;
    AVMediaSelectionGroup *audible = nil, *legible = nil;
    id ended = nil;
    QTimer *watch = nullptr;
    double start = 0;
    QStringList languages;
    bool loaded = false;  // its length and tracks known
    CGSize shown = CGSizeZero; // the picture's size, once one is shown (it grows with the connection)
    bool failed = false;
    QString lastTracks;
};

DrmPlayback::DrmPlayback(QObject *parent) : QObject(parent) {}
DrmPlayback::~DrmPlayback() { close(); }

QString DrmPlayback::unavailable() { return {}; }

void *DrmPlayback::layer() const { return m_web ? (__bridge void *)m_web->layer : nullptr; }

void DrmPlayback::open(quintptr, const QVariantMap &stream)
{
    close();
    m_open = true;
    const QVariantMap drm = stream.value(QStringLiteral("drm")).toMap();
    const QString url = stream.value(QStringLiteral("url")).toString();
    const QString system = drm.value(QStringLiteral("system")).toString();
    QPointer<DrmPlayback> self(this);
    const auto later = [self](const QString &why) {
        QMetaObject::invokeMethod(self.data(), [self, why] { if (self && self->m_open) emit self->failed(why); }, Qt::QueuedConnection);
    };
    if (system != u"fairplay") {
        qCWarning(lcDrm).noquote() << "drm:" << system << "asked for: macOS has only FairPlay";
        later(tr("It is protected with %1, which Macs do not have: only FairPlay plays here.")
                  .arg(system == u"widevine" ? QStringLiteral("Widevine") : QStringLiteral("PlayReady")));
        return;
    }
    qCWarning(lcDrm).noquote() << "drm: opening" << said(url) << "with FairPlay";

    auto *web = new Web;
    m_web = web;
    web->start = stream.value(QStringLiteral("start")).toDouble();
    web->languages = stream.value(QStringLiteral("audioLanguages")).toStringList();

    ArisFairPlay *keys = [ArisFairPlay new];
    keys.licence = toNs(drm.value(QStringLiteral("licenseUrl")).toString());
    keys.certificateUrl = toNs(drm.value(QStringLiteral("certificateUrl")).toString());
    keys.shape = drm.value(QStringLiteral("request")).toString().toNSString();
    keys.contentId = drm.value(QStringLiteral("contentId")).toString().toNSString();
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    const QVariantMap asked = drm.value(QStringLiteral("headers")).toMap();
    for (auto it = asked.constBegin(); it != asked.constEnd(); ++it)
        headers[it.key().toNSString()] = it.value().toString().toNSString();
    keys.headers = headers;
    // (nothing of it kept on this computer)
    keys.web = [NSURLSession sessionWithConfiguration:NSURLSessionConfiguration.ephemeralSessionConfiguration];
    keys.failed = [self, web](const QString &why) {
        if (self && self->m_web == web && !web->failed) {
            web->failed = true;
            emit self->failed(why);
        }
    };
    keys.log = [](const QString &line) { qCWarning(lcDrm).noquote() << "drm:" << line; };
    web->fairPlay = keys;
    web->keys = [AVContentKeySession contentKeySessionWithKeySystem:AVContentKeySystemFairPlayStreaming];
    [web->keys setDelegate:keys queue:dispatch_queue_create("aris.fairplay", DISPATCH_QUEUE_SERIAL)];

    AVURLAsset *asset = [AVURLAsset URLAssetWithURL:toNs(url) options:nil];
    [web->keys addContentKeyRecipient:asset];
    web->item = [AVPlayerItem playerItemWithAsset:asset];
    web->player = [AVPlayer playerWithPlayerItem:web->item];
    web->player.volume = float(std::clamp(stream.value(QStringLiteral("volume"), 1.0).toDouble(), 0.0, 1.0));
    web->player.muted = stream.value(QStringLiteral("muted")).toBool();
    web->player.allowsExternalPlayback = NO;
    // (which subtitles: the person's choice, not the system's)
    web->player.appliesMediaSelectionCriteriaAutomatically = NO;
    web->player.preventsDisplaySleepDuringVideoPlayback = YES;
    web->layer = [AVPlayerLayer playerLayerWithPlayer:web->player];
    web->layer.videoGravity = AVLayerVideoGravityResizeAspect;
    web->layer.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
    web->ended = [NSNotificationCenter.defaultCenter addObserverForName:AVPlayerItemDidPlayToEndTimeNotification object:web->item
                                                                  queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *) {
        if (self && self->m_web == web)
            emit self->ended();
    }];
    web->watch = new QTimer(this);
    web->watch->setInterval(200);
    connect(web->watch, &QTimer::timeout, this, &DrmPlayback::look);
    web->watch->start();
    [web->player play];
}

// where it is, five times a second
void DrmPlayback::look()
{
    Web *web = m_web;
    if (!web || web->failed)
        return;
    if (web->item.status == AVPlayerItemStatusFailed) {
        web->failed = true;
        NSError *e = web->item.error;
        NSError *under = e.userInfo[NSUnderlyingErrorKey];
        qCWarning(lcDrm).noquote() << "drm: error" << int(e.code) << QString::fromNSString(e.localizedDescription)
                                   << QString::fromNSString(under.description).left(800);
        const bool screen = e.code == AVErrorDisplayWasDisabled;
        const bool server = [e.domain isEqualToString:NSURLErrorDomain];
        emit failed(screen ? tr("This screen or computer does not meet what its licence asks for.")
                    : server ? tr("Its server did not answer.") : tr("It could not play (%1).").arg(int(e.code)));
        return;
    }
    const bool ready = web->item.status == AVPlayerItemStatusReadyToPlay;
    if (ready && !web->loaded) {
        web->loaded = true;
        if (web->start > 0)
            [web->player seekToTime:CMTimeMakeWithSeconds(web->start, 600)];
        QPointer<DrmPlayback> self(this);
        AVAsset *asset = web->item.asset;
        [asset loadMediaSelectionGroupForMediaCharacteristic:AVMediaCharacteristicAudible completionHandler:^(AVMediaSelectionGroup *group, NSError *) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self || self->m_web != web)
                    return;
                web->audible = group;
                // (the first of the person's languages it has)
                for (const QString &wanted : std::as_const(web->languages)) {
                    AVMediaSelectionOption *found = nil;
                    for (AVMediaSelectionOption *o in group.options)
                        if (sameLanguage(o.extendedLanguageTag, wanted)) {
                            found = o;
                            break;
                        }
                    if (found) {
                        [web->item selectMediaOption:found inMediaSelectionGroup:group];
                        break;
                    }
                }
                self->sayTracks();
            });
        }];
        [asset loadMediaSelectionGroupForMediaCharacteristic:AVMediaCharacteristicLegible completionHandler:^(AVMediaSelectionGroup *group, NSError *) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self || self->m_web != web)
                    return;
                web->legible = group;
                if (group)
                    [web->item selectMediaOption:nil inMediaSelectionGroup:group];
                self->sayTracks();
            });
        }];
    }
    const CGSize size = web->item.presentationSize;
    if (ready && web->layer.readyForDisplay && size.width > 0 && !CGSizeEqualToSize(size, web->shown)) {
        web->shown = size;
        qCWarning(lcDrm).noquote() << "drm: playing," << int(size.width) << "x" << int(size.height);
        emit started(int(size.width), int(size.height));
    }
    const double length = CMTIME_IS_NUMERIC(web->item.duration) ? CMTimeGetSeconds(web->item.duration) : 0;
    const double now = CMTimeGetSeconds(web->player.currentTime);
    emit state(std::isfinite(now) ? now : 0, length, web->player.timeControlStatus == AVPlayerTimeControlStatusPaused,
               web->player.timeControlStatus == AVPlayerTimeControlStatusWaitingToPlayAtSpecifiedRate, length > 0);
}

void DrmPlayback::sayTracks()
{
    Web *web = m_web;
    if (!web)
        return;
    const auto list = [web](AVMediaSelectionGroup *group, bool text) {
        QVariantList out;
        AVMediaSelectionOption *chosen = group ? [web->item.currentMediaSelection selectedMediaOptionInMediaSelectionGroup:group] : nil;
        int id = 0;
        for (AVMediaSelectionOption *o in group.options)
            out << QVariantMap{{QStringLiteral("id"), ++id}, {QStringLiteral("language"), QString::fromNSString(o.extendedLanguageTag)},
                               {QStringLiteral("label"), QString::fromNSString(o.displayName)}, {QStringLiteral("channels"), 0},
                               {QStringLiteral("forced"), text && [o hasMediaCharacteristic:AVMediaCharacteristicContainsOnlyForcedSubtitles]},
                               {QStringLiteral("selected"), [o isEqual:chosen]}};
        return out;
    };
    emit tracks(list(web->audible, false), list(web->legible, true));
}

void DrmPlayback::close()
{
    if (Web *web = m_web) {
        m_web = nullptr;
        delete web->watch;
        if (web->ended)
            [NSNotificationCenter.defaultCenter removeObserver:web->ended];
        web->fairPlay.failed = nullptr;
        web->fairPlay.log = nullptr;
        [web->fairPlay.web invalidateAndCancel];
        [web->player pause];
        [web->player replaceCurrentItemWithPlayerItem:nil];
        web->layer.player = nil;
        [web->layer removeFromSuperlayer];
        [web->keys expire];
        delete web;
    }
    m_open = false;
}

void DrmPlayback::setPaused(bool paused)
{
    if (m_web)
        paused ? [m_web->player pause] : [m_web->player play];
}

void DrmPlayback::seek(double seconds)
{
    if (m_web)
        [m_web->player seekToTime:CMTimeMakeWithSeconds(std::max(0.0, seconds), 600) toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
}

void DrmPlayback::setVolume(double volume, bool muted)
{
    if (!m_web)
        return;
    m_web->player.volume = float(std::clamp(volume, 0.0, 1.0));
    m_web->player.muted = muted;
}

void DrmPlayback::selectAudio(int id)
{
    if (!m_web || !m_web->audible || id < 1 || id > int(m_web->audible.options.count))
        return;
    [m_web->item selectMediaOption:m_web->audible.options[NSUInteger(id - 1)] inMediaSelectionGroup:m_web->audible];
    sayTracks();
}

void DrmPlayback::selectText(int id)
{
    if (!m_web || !m_web->legible || id > int(m_web->legible.options.count))
        return;
    [m_web->item selectMediaOption:id > 0 ? m_web->legible.options[NSUInteger(id - 1)] : nil inMediaSelectionGroup:m_web->legible];
    sayTracks();
}
