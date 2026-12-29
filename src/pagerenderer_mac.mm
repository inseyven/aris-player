// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: aris.browser.render() on macOS, in WebKit (see pagerenderer.h). Each
// add-on has a data store of its own. What a page asks for is seen from a
// world of ARIS's own inside it (its timings, its video and audio elements):
// nothing of the page's own scripts is touched.
#include "pagerenderer.h"
#include "pagerenderer_p.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QElapsedTimer>
#include <QLoggingCategory>
#include <QPointer>
#include <QRegularExpression>
#include <QSet>
#include <QTimer>
#include <QWindow>

#include <cmath>

#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

Q_DECLARE_LOGGING_CATEGORY(lcPages)

using namespace pages;

namespace {

NSString *const kWorld = @"aris";
NSString *const kSeen = @"arisSeen";

// (in each frame, in ARIS's own world) what it asks for, and its videos and
// songs, silent: out of sight nobody hears them
NSString *const kWatch = @R"js((function(){
if(window.__aris)return;window.__aris=true;
var h=window.webkit.messageHandlers.arisSeen;
function say(u,m){try{h.postMessage({u:String(u||''),m:String(m||''),p:location.href})}catch(e){}}
function entries(l){for(var i=0;i<l.length;i++){var e=l[i];if(e.responseStatus>=400)continue;say(e.name,e.contentType||(e.initiatorType==='video'?'video/*':e.initiatorType==='audio'?'audio/*':''))}}
try{new PerformanceObserver(function(l){entries(l.getEntries())}).observe({type:'resource',buffered:true})}catch(e){}
function look(e){var t=e.target;if(!t||!(t instanceof HTMLMediaElement))return;t.muted=true;
var s=t.currentSrc||t.src;if(/^https?:/i.test(s))say(s,t.tagName==='AUDIO'?'audio/*':'video/*')}
['loadstart','play','playing','loadedmetadata','volumechange'].forEach(function(n){document.addEventListener(n,look,true)});
})())js";

NSURL *toNs(const QUrl &url) { return [NSURL URLWithString:url.toString(QUrl::FullyEncoded).toNSString()]; }
QUrl fromNs(NSURL *url) { return url ? QUrl(QString::fromNSString(url.absoluteString)) : QUrl(); }

// the add-on's data store: always the same one for its id
NSUUID *storeId(const QString &addon)
{
    const QByteArray hash = QCryptographicHash::hash(("aris-addon:" + addon.toUtf8()), QCryptographicHash::Sha256);
    return [[NSUUID alloc] initWithUUIDBytes:reinterpret_cast<const unsigned char *>(hash.constData())];
}

// nothing at home, whatever in the page asks for it: the addresses
// PageRenderer::Request::isHome knows, as WebKit's own rules
NSString *homeRules()
{
    static const char *const hosts[] = {
        "localhost", "[^./:]+",
        "[^/:]+\\\\.(local|localhost|lan|home|internal|intranet|corp)", "[^/:]+\\\\.home\\\\.arpa",
        "0[0-9.]*", "0x[0-9a-f.]+", "127\\\\.[0-9.]+", "10\\\\.[0-9.]+", "192\\\\.168\\\\.[0-9.]+", "169\\\\.254\\\\.[0-9.]+",
        "172\\\\.1[6-9]\\\\.[0-9.]+", "172\\\\.2[0-9]\\\\.[0-9.]+", "172\\\\.3[01]\\\\.[0-9.]+",
        "100\\\\.6[4-9]\\\\.[0-9.]+", "100\\\\.[7-9][0-9]\\\\.[0-9.]+", "100\\\\.1[01][0-9]\\\\.[0-9.]+", "100\\\\.12[0-7]\\\\.[0-9.]+",
        "\\\\[[^/]*\\\\]",
    };
    QStringList rules;
    // (WebKit's rules have no «or»: one for each)
    for (const char *h : hosts) {
        QStringList all{QString::fromLatin1(h)};
        if (all.first().contains(QLatin1Char('('))) {
            const QString whole = all.takeFirst();
            const qsizetype a = whole.indexOf(QLatin1Char('(')), b = whole.indexOf(QLatin1Char(')'));
            for (const QString &one : whole.mid(a + 1, b - a - 1).split(QLatin1Char('|')))
                all << whole.left(a) + one + whole.mid(b + 1);
        }
        for (const QString &one : std::as_const(all))
            rules << QStringLiteral("{\"trigger\":{\"url-filter\":\"^[a-z]+://([^/@]*@)?%1[:/]\"},\"action\":{\"type\":\"block\"}}").arg(one);
    }
    return (QLatin1Char('[') + rules.join(QLatin1Char(',')) + QLatin1Char(']')).toNSString();
}

} // namespace

// (the check: closing its window is giving up)
@interface ArisCheckWindow : NSPanel
@end
@implementation ArisCheckWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)cancelOperation:(id)sender
{
    if (PageRenderer *r = PageRenderer::instance())
        r->cancelCheck();
}
@end

@interface WKWebView (Aris)
- (void)_setWindowOcclusionDetectionEnabled:(BOOL)enabled;
@end

@interface ArisPage : NSObject <WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler>
@property(nonatomic) std::function<bool(WKNavigationAction *)> mayGo;
@property(nonatomic) std::function<void(int)> answered;
@property(nonatomic) std::function<void()> loaded;
@property(nonatomic) std::function<void(NSError *)> failed;
@property(nonatomic) std::function<void()> crashed;
@property(nonatomic) std::function<void(NSDictionary *)> seen;
@end

@implementation ArisPage
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
                                                  decisionHandler:(void (^)(WKNavigationActionPolicy))decide
{
    decide(!action.shouldPerformDownload && self.mayGo && self.mayGo(action) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)view decidePolicyForNavigationResponse:(WKNavigationResponse *)response
                                                    decisionHandler:(void (^)(WKNavigationResponsePolicy))decide
{
    if (response.forMainFrame && [response.response isKindOfClass:NSHTTPURLResponse.class] && self.answered)
        self.answered(int(static_cast<NSHTTPURLResponse *>(response.response).statusCode));
    // (nothing is downloaded)
    decide(response.canShowMIMEType ? WKNavigationResponsePolicyAllow : WKNavigationResponsePolicyCancel);
}
- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation { if (self.loaded) self.loaded(); }
- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { if (self.failed) self.failed(error); }
- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error { if (self.failed) self.failed(error); }
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view { if (self.crashed) self.crashed(); }
// no other window, no question, no camera
- (WKWebView *)webView:(WKWebView *)view createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration
    forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features { return nil; }
- (void)webView:(WKWebView *)view requestMediaCapturePermissionForOrigin:(WKSecurityOrigin *)origin initiatedByFrame:(WKFrameInfo *)frame
           type:(WKMediaCaptureType)type decisionHandler:(void (^)(WKPermissionDecision))decide { decide(WKPermissionDecisionDeny); }
- (void)webView:(WKWebView *)view runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters initiatedByFrame:(WKFrameInfo *)frame
    completionHandler:(void (^)(NSArray<NSURL *> *))done { done(nil); }
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message
{
    if (self.seen && [message.body isKindOfClass:NSDictionary.class])
        self.seen(message.body);
}
@end

struct PageRenderer::Engine
{
    enum State { Idle, Starting, Ready, Failed };
    State state = Idle;
    QString error;
    WKContentRuleList *rules = nil; // (nothing at home)
    NSWindow *hidden = nil;         // out of sight: where pages load
    ArisCheckWindow *check = nil;   // over the sheet: where a check is shown
};

struct PageRenderer::Job
{
    Request request;
    Done done;
    WKWebView *view = nil;
    ArisPage *page = nil;
    QTimer *timer = nullptr;
    QElapsedTimer clock;
    qint64 paused = 0;       // time the person had the check
    qint64 shownAt = -1;
    qint64 lastRequest = 0;  // (for "idle")
    qint64 challengedAt = -1;
    qint64 mediaAt = -1;
    int status = 0;
    QString blocked;         // where its page was kept from going
    QJsonValue result;
    QString scriptError;
    struct Media { QString url, type, mime, page; };
    std::vector<Media> media;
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

PageRenderer::PageRenderer(QObject *parent) : QObject(parent) { setInstance(this); }

PageRenderer::~PageRenderer()
{
    for (const auto &job : std::vector(m_running))
        finish(job.get(), {}, QStringLiteral("ARIS is closing"));
    m_queue.clear();
    if (m_engine) {
        [m_engine->hidden close];
        [m_engine->check close];
        delete m_engine;
        m_engine = nullptr;
    }
    if (instance() == this)
        setInstance(nullptr);
}

QString PageRenderer::unavailable() { return {}; }

void PageRenderer::render(const Request &request, const Done &done)
{
    auto job = std::make_shared<Job>();
    job->request = request;
    job->request.timeoutMs = qBound(2000, request.timeoutMs, 25000); // (the add-on's answer waits 30 s)
    job->done = done;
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
    // seen by nobody and in nobody's way: see-through, no clicks, in no list
    // of windows (off the screen altogether, WebKit would put its page to sleep)
    e->hidden = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 1280, 800) styleMask:NSWindowStyleMaskBorderless
                                              backing:NSBackingStoreBuffered defer:NO];
    e->hidden.releasedWhenClosed = NO;
    e->hidden.alphaValue = 0;
    e->hidden.ignoresMouseEvents = YES;
    e->hidden.excludedFromWindowsMenu = YES;
    e->hidden.hasShadow = NO;
    e->hidden.animationBehavior = NSWindowAnimationBehaviorNone;
    e->hidden.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary
                                   | NSWindowCollectionBehaviorIgnoresCycle | NSWindowCollectionBehaviorTransient;
    e->hidden.accessibilityElement = NO;

    QPointer<PageRenderer> self(this);
    [WKContentRuleListStore.defaultStore compileContentRuleListForIdentifier:@"aris-home" encodedContentRuleList:homeRules()
                                                           completionHandler:^(WKContentRuleList *list, NSError *error) {
        if (!self || !self->m_engine)
            return;
        // (without them a page could look around the home: no page then)
        if (!list) {
            self->m_engine->state = Engine::Failed;
            self->m_engine->error = tr("WebKit did not start (%1).").arg(QString::fromNSString(error.localizedDescription));
            qCWarning(lcPages).noquote() << "pages:" << QString::fromNSString(error.description);
        } else {
            self->m_engine->rules = list;
            self->m_engine->state = Engine::Ready;
        }
        self->next();
    }];
}

void PageRenderer::start(Job *job)
{
    job->clock.start();
    QPointer<PageRenderer> self(this);
    std::weak_ptr<Job> weak;
    for (const auto &j : m_running)
        if (j.get() == job)
            weak = j;
    job->timer = new QTimer(this);
    job->timer->setInterval(250);
    connect(job->timer, &QTimer::timeout, this, [this, weak] {
        if (auto j = weak.lock())
            tick(j.get());
    });
    job->timer->start();

    WKWebViewConfiguration *c = [WKWebViewConfiguration new];
    c.websiteDataStore = [WKWebsiteDataStore dataStoreForIdentifier:storeId(job->request.addon)];
    c.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    c.preferences.javaScriptCanOpenWindowsAutomatically = NO;
    // (out of sight it runs as one in sight: its timers, its scripts)
    c.preferences.inactiveSchedulingPolicy = WKInactiveSchedulingPolicyNone;
    // (the whole name of the system's own browser: some websites only know those)
    c.applicationNameForUserAgent = @"Version/18.6 Safari/605.1.15";
    if (!job->request.localNetwork)
        [c.userContentController addContentRuleList:m_engine->rules];
    ArisPage *page = [ArisPage new];
    job->page = page;
    WKContentWorld *world = [WKContentWorld worldWithName:kWorld];
    [c.userContentController addScriptMessageHandler:page contentWorld:world name:kSeen];
    [c.userContentController addUserScript:[[WKUserScript alloc] initWithSource:kWatch
                                                                  injectionTime:WKUserScriptInjectionTimeAtDocumentStart
                                                               forMainFrameOnly:NO
                                                                 inContentWorld:world]];

    page.mayGo = [weak](WKNavigationAction *action) {
        auto job = weak.lock();
        if (!job || job->finished)
            return false;
        const QUrl url = fromNs(action.request.URL);
        const QString scheme = url.scheme().toLower();
        if (scheme == u"about")
            return true;
        // (a window of its own: none)
        if (!action.targetFrame)
            return false;
        if (action.targetFrame.mainFrame) {
            QString why;
            if (job->request.mayGo && job->request.mayGo(url, &why))
                return true;
            job->blocked = why.isEmpty() ? url.host() : why;
            qCWarning(lcPages).noquote() << "pages:" << job->request.addon << "kept from going to" << url.host() << why;
            return false;
        }
        // its frames: anywhere on the web, but not at home
        if (scheme == u"data" || scheme == u"blob")
            return true;
        return (scheme == u"https" || scheme == u"http")
               && (job->request.localNetwork || !job->request.isHome || !job->request.isHome(url.host()));
    };
    page.answered = [weak](int status) {
        if (auto job = weak.lock())
            job->status = status;
    };
    page.loaded = [weak] {
        if (auto job = weak.lock())
            job->loaded = true;
    };
    page.failed = [self, weak](NSError *error) {
        auto job = weak.lock();
        if (!self || !job || job->finished || job->loaded)
            return; // (a later one: what is there stays)
        if (!job->blocked.isEmpty()) {
            self->finish(job.get(), {}, job->blocked);
            return;
        }
        // (given up for another page: that one's answer comes)
        if ([error.domain isEqualToString:NSURLErrorDomain] && error.code == NSURLErrorCancelled)
            return;
        self->finish(job.get(), {}, tr("the page did not load (%1)").arg(int(error.code)));
    };
    page.crashed = [self, weak] {
        auto job = weak.lock();
        if (self && job)
            self->finish(job.get(), {}, tr("the page stopped (%1)").arg(0));
    };
    page.seen = [weak](NSDictionary *said) {
        auto job = weak.lock();
        if (!job || job->finished)
            return;
        job->lastRequest = job->clock.elapsed();
        const auto text = [said](NSString *key) {
            id v = said[key];
            return [v isKindOfClass:NSString.class] ? QString::fromNSString(v) : QString();
        };
        const QString url = text(@"u"), mime = text(@"m");
        if (!job->request.captureMedia || url.size() > 16384)
            return;
        const QString type = mediaType(url, mime);
        const QUrl address(url);
        const QString scheme = address.scheme().toLower();
        if (type.isEmpty() || (scheme != u"https" && scheme != u"http") || job->mediaSeen.contains(url)
            || int(job->media.size()) >= kMediaLimit
            || (!job->request.localNetwork && job->request.isHome && job->request.isHome(address.host())))
            return;
        job->mediaSeen.insert(url);
        job->media.push_back({url, type, mime.endsWith(QLatin1String("/*")) ? QString() : mime, text(@"p")});
        job->mediaAt = job->clock.elapsed();
    };

    WKWebView *view = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 1280, 800) configuration:c];
    view.navigationDelegate = page;
    view.UIDelegate = page;
    view.allowsLinkPreview = NO;
    // (a page out of sight runs as one in sight, its animation frames too.
    // Not in WebKit's public headers: where it is not, those pages just wait)
    if ([view respondsToSelector:@selector(_setWindowOcclusionDetectionEnabled:)])
        [view _setWindowOcclusionDetectionEnabled:NO];
    view.inspectable = qEnvironmentVariableIsSet("VISIV_PAGES_DEVTOOLS");
    job->view = view;
    [m_engine->hidden.contentView addSubview:view];
    if (NSScreen *screen = NSScreen.screens.firstObject)
        [m_engine->hidden setFrameOrigin:screen.frame.origin];
    [m_engine->hidden orderFrontRegardless];
    [view loadRequest:[NSURLRequest requestWithURL:toNs(job->request.url)]];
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
    job->polling = true;
    QPointer<PageRenderer> self(this);
    std::weak_ptr<Job> weak;
    for (const auto &j : m_running)
        if (j.get() == job)
            weak = j;
    WKContentWorld *world = [WKContentWorld worldWithName:kWorld];
    [job->view evaluateJavaScript:lookScript(waitFor, job->request.challenge).toNSString() inFrame:nil inContentWorld:world
                completionHandler:^(id value, NSError *error) {
        auto job = weak.lock();
        if (!self || !job || job->finished)
            return;
        job->polling = false;
        if (error || ![value isKindOfClass:NSDictionary.class])
            return;
        NSDictionary *o = value;
        if ([o[@"bad"] boolValue]) {
            self->finish(job.get(), {}, QStringLiteral("waitFor is not a CSS selector: %1").arg(waitFor.left(120)));
            return;
        }
        bool ready = [o[@"ready"] boolValue];
        if (waitFor == u"idle")
            ready = ready && job->clock.elapsed() - job->lastRequest > 800;
        // a check: a moment to pass by itself, then the person's
        if ([o[@"check"] boolValue]) {
            if (job->challengedAt < 0)
                job->challengedAt = job->clock.elapsed();
            if (!job->shown && job->clock.elapsed() - job->challengedAt > kCheckAfterMs)
                self->showCheck(job.get());
            return;
        }
        job->challengedAt = -1;
        // (done: the sheet away, the page goes on out of sight)
        if (job->shown)
            self->hideCheck(job.get());
        if (!ready || job->shown)
            return;
        job->ready = true;
        // the add-on's own script, in the page (as the page's own would be)
        if (!job->request.script.isEmpty() && !job->scriptSent) {
            job->scriptSent = true;
            const QString run = QStringLiteral("var f=(%1);var v=await (typeof f==='function'?f():f);"
                                               "return JSON.stringify(v===undefined?null:v)").arg(job->request.script);
            [job->view callAsyncJavaScript:run.toNSString() arguments:nil inFrame:nil inContentWorld:WKContentWorld.pageWorld
                         completionHandler:^(id answer, NSError *failed) {
                auto job = weak.lock();
                if (!self || !job || job->finished)
                    return;
                job->scriptDone = true;
                if (failed) {
                    NSString *said = failed.userInfo[@"WKJavaScriptExceptionMessage"];
                    job->scriptError = QString::fromNSString(said ? said : failed.localizedDescription).left(500);
                } else if ([answer isKindOfClass:NSString.class]) {
                    const QJsonDocument doc = QJsonDocument::fromJson("[" + QString::fromNSString(answer).toUtf8() + "]");
                    job->result = doc.isArray() && !doc.array().isEmpty() ? doc.array().first() : QJsonValue();
                }
            }];
            return;
        }
        if (job->scriptSent && !job->scriptDone)
            return;
        // its videos: until one comes (and a moment for the others)
        if (job->request.captureMedia && (job->mediaAt < 0 || job->clock.elapsed() - job->mediaAt < 700))
            return;
        self->collect(job.get());
    }];
}

// what it gives back: the page as it is now, and what its videos are asked with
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
    WKContentWorld *world = [WKContentWorld worldWithName:kWorld];
    [job->view evaluateJavaScript:@"[document.documentElement?document.documentElement.outerHTML:'',navigator.userAgent]" inFrame:nil
                   inContentWorld:world completionHandler:^(id value, NSError *error) {
        auto job = weak.lock();
        if (!self || !job || job->finished)
            return;
        if (![value isKindOfClass:NSArray.class]) {
            self->finish(job.get(), {}, tr("the page could not be read"));
            return;
        }
        QString html = QString::fromNSString([value objectAtIndex:0]);
        if (html.size() > kHtmlLimit)
            html.truncate(int(kHtmlLimit));
        const QString agent = QString::fromNSString([value objectAtIndex:1]);
        [job->view.configuration.websiteDataStore.httpCookieStore getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
            auto job = weak.lock();
            if (!self || !job || job->finished)
                return;
            QJsonArray media;
            for (const Job::Media &m : job->media) {
                const QUrl url(m.url), from(m.page);
                QJsonObject headers{{QStringLiteral("User-Agent"), agent}};
                // (what the page's own request says: where it comes from)
                if (from.scheme() == u"https" || from.scheme() == u"http") {
                    const QString origin = from.scheme() + QStringLiteral("://") + from.authority(QUrl::FullyEncoded);
                    const bool same = from.host() == url.host() && from.scheme() == url.scheme() && from.port() == url.port();
                    headers.insert(QStringLiteral("Referer"), same ? from.toString(QUrl::FullyEncoded | QUrl::RemoveFragment) : origin + QLatin1Char('/'));
                    if (!same)
                        headers.insert(QStringLiteral("Origin"), origin);
                }
                QStringList sent;
                const QString host = url.host().toLower(), path = url.path().isEmpty() ? QStringLiteral("/") : url.path();
                for (NSHTTPCookie *c in cookies) {
                    QString domain = QString::fromNSString(c.domain).toLower();
                    const bool below = domain.startsWith(QLatin1Char('.'));
                    if (below)
                        domain.remove(0, 1);
                    if (host != domain && !(below && host.endsWith(QLatin1Char('.') + domain)))
                        continue;
                    if ((c.secure && url.scheme() != u"https") || !path.startsWith(QString::fromNSString(c.path)))
                        continue;
                    sent << QString::fromNSString(c.name) + QLatin1Char('=') + QString::fromNSString(c.value);
                }
                if (!sent.isEmpty())
                    headers.insert(QStringLiteral("Cookie"), sent.join(QStringLiteral("; ")));
                media.append(QJsonObject{{QStringLiteral("url"), m.url}, {QStringLiteral("type"), m.type},
                                         {QStringLiteral("mime"), m.mime}, {QStringLiteral("headers"), headers}});
            }
            QJsonObject result{{QStringLiteral("url"), fromNs(job->view.URL).toString(QUrl::FullyEncoded)},
                               {QStringLiteral("status"), job->status}, {QStringLiteral("html"), html},
                               {QStringLiteral("result"), job->result}, {QStringLiteral("media"), media}};
            if (!job->scriptError.isEmpty())
                result.insert(QStringLiteral("error"), job->scriptError);
            self->finish(job.get(), result, {});
        }];
    }];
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
    if (job->view) {
        [job->view stopLoading];
        job->view.navigationDelegate = nil;
        job->view.UIDelegate = nil;
        // (the controller holds its handler: let go, or neither ever leaves)
        [job->view.configuration.userContentController removeAllScriptMessageHandlers];
        [job->view.configuration.userContentController removeAllUserScripts];
        [job->view removeFromSuperview];
        job->view = nil;
        job->page = nil;
    }
    std::shared_ptr<Job> keep;
    for (auto it = m_running.begin(); it != m_running.end(); ++it) {
        if (it->get() == job) {
            keep = *it;
            m_running.erase(it);
            break;
        }
    }
    if (m_running.empty() && m_engine)
        [m_engine->hidden orderOut:nil];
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
    if (job->view && m_engine && m_engine->hidden) {
        [job->view removeFromSuperview];
        job->view.autoresizingMask = NSViewNotSizable;
        job->view.frame = NSMakeRect(0, 0, 1280, 800);
        [m_engine->hidden.contentView addSubview:job->view];
    }
    if (m_engine && m_engine->check) {
        NSWindow *owner = m_engine->check.parentWindow;
        [owner removeChildWindow:m_engine->check];
        [m_engine->check orderOut:nil];
        [owner makeKeyWindow];
    }
    if (m_check == job)
        m_check = nullptr;
    if (job->request.waiting)
        job->request.waiting(false);
    emit checkingChanged();
}

void PageRenderer::placeCheck(QWindow *window, qreal x, qreal y, qreal width, qreal height)
{
    if (!m_check || !m_check->view || !window || !m_engine)
        return;
    NSView *content = (__bridge NSView *)reinterpret_cast<void *>(window->winId());
    NSWindow *main = content.window;
    if (!main)
        return;
    // (from the window's top left, as the scene counts, to the screen)
    const NSRect in = [content convertRect:NSMakeRect(x, content.isFlipped ? y : content.bounds.size.height - y - height, width, height) toView:nil];
    const NSRect at = [main convertRectToScreen:in];
    if (!m_engine->check) {
        m_engine->check = [[ArisCheckWindow alloc] initWithContentRect:at styleMask:NSWindowStyleMaskBorderless
                                                               backing:NSBackingStoreBuffered defer:NO];
        m_engine->check.releasedWhenClosed = NO;
        m_engine->check.hidesOnDeactivate = NO;
        m_engine->check.hasShadow = NO;
        m_engine->check.animationBehavior = NSWindowAnimationBehaviorNone;
        m_engine->check.backgroundColor = NSColor.whiteColor;
    }
    ArisCheckWindow *check = m_engine->check;
    [check setFrame:at display:YES];
    if (m_check->view.superview != check.contentView) {
        [m_check->view removeFromSuperview];
        m_check->view.frame = check.contentView.bounds;
        m_check->view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [check.contentView addSubview:m_check->view];
    }
    if (check.parentWindow != main) {
        [main addChildWindow:check ordered:NSWindowAbove];
        [check makeKeyAndOrderFront:nil];
        [check makeFirstResponder:m_check->view];
    }
}

void PageRenderer::cancelCheck()
{
    if (m_check)
        finish(m_check, {}, tr("the website’s check was not done"));
}
