// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - macOS: the windows and the GPU, the system's way
#include "platform_mac.h"

#include <QOperatingSystemVersion>
#include <QWindow>

#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#import <objc/runtime.h>

#include <algorithm>

namespace {
char kBackdropKey;

NSWindow *nativeWindow(QWindow *window)
{
    if (!window)
        return nil;
    NSView *view = (__bridge NSView *)reinterpret_cast<void *>(window->winId());
    return view.window;
}
}

QString MacPlatform::gpuName()
{
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    return device ? QString::fromNSString(device.name) : QString();
}

bool MacPlatform::metalFxSupported()
{
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    return device && [MTLFXSpatialScalerDescriptor supportsDevice:device];
}

void MacPlatform::prepareWindow(QWindow *window)
{
    NSWindow *w = nativeWindow(window);
    if (!w)
        return;
    w.titleVisibility = NSWindowTitleHidden;
    w.ignoresMouseEvents = NO;
    // the interface's colors and the SDR video are sRGB / BT.709: said, so a
    // P3 screen shows them as they are (not stretched to its wider colors)
    w.colorSpace = [NSColorSpace sRGBColorSpace];
    w.titlebarAppearsTransparent = YES;
    w.tabbingMode = NSWindowTabbingModeDisallowed;
}

// the main window's traffic lights, our own copies on the app's top row: the
// system's sit in a title bar that takes every click over it (a button of
// the scene there could not be pressed), so it is hidden and these, made by
// the system, do the same where they are wanted
@interface ArisLightsView : NSView
@property(nonatomic) BOOL pointerInside;
@end

@implementation ArisLightsView
{
    NSTrackingArea *_area;
}
- (void)updateTrackingAreas
{
    if (_area)
        [self removeTrackingArea:_area];
    _area = [[NSTrackingArea alloc] initWithRect:self.bounds
                                         options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
                                           owner:self userInfo:nil];
    [self addTrackingArea:_area];
    [super updateTrackingAreas];
}
- (void)setPointerInside:(BOOL)inside
{
    _pointerInside = inside;
    for (NSView *v in self.subviews)
        [v setNeedsDisplay:YES];
}
- (void)mouseEntered:(NSEvent *)event { self.pointerInside = YES; }
- (void)mouseExited:(NSEvent *)event { self.pointerInside = NO; }
// (what the system's title bar answers its buttons: the ×, − and + shown on hover)
- (BOOL)_mouseInGroup:(NSButton *)button { return self.pointerInside; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
@end

namespace {
char kLightsViewKey;
constexpr CGFloat kLightsMiddle = 26; // from the window's top: the app's top row
constexpr CGFloat kLightsLeft = 20;

char kSystemBarKey;
char kSystemButtonsKey;

// the system's title bar (its container) and buttons, as found before our
// copies were added: in full screen the window's own buttons move to another
// window, and asked for then the window answers with ours
NSView *systemTitleBar(NSWindow *w)
{
    return objc_getAssociatedObject(w, &kSystemBarKey);
}

void rememberSystemLights(NSWindow *w)
{
    NSButton *close = [w standardWindowButton:NSWindowCloseButton];
    for (NSView *v = close.superview; v && v != w.contentView.superview; v = v.superview) {
        if ([NSStringFromClass([v class]) containsString:@"TitlebarContainer"]) {
            objc_setAssociatedObject(w, &kSystemBarKey, v, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            break;
        }
    }
    NSMutableArray *all = [NSMutableArray array];
    for (NSWindowButton b : {NSWindowCloseButton, NSWindowMiniaturizeButton, NSWindowZoomButton})
        if (NSButton *button = [w standardWindowButton:b])
            [all addObject:button];
    objc_setAssociatedObject(w, &kSystemButtonsKey, all, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

char kLightsMovingKey; // between full screen's will- and did- notifications

// (again after what the system lays out anew: leaving full screen)
void placeLights(NSWindow *w)
{
    ArisLightsView *view = objc_getAssociatedObject(w, &kLightsViewKey);
    if (!view || [objc_getAssociatedObject(w, &kLightsMovingKey) boolValue])
        return;
    const bool full = w.styleMask & NSWindowStyleMaskFullScreen;
    systemTitleBar(w).hidden = !full;
    view.hidden = full;
    const NSRect bounds = view.superview.bounds;
    NSRect f = view.frame;
    f.origin.x = kLightsLeft;
    f.origin.y = bounds.size.height - kLightsMiddle - f.size.height / 2;
    view.frame = f;
}

// going in or out of full screen: the system's title bar left alone while
// it moves the window (hidden then, it leaves the window blank on the way out)
void lightsMoving(NSWindow *w, bool moving)
{
    objc_setAssociatedObject(w, &kLightsMovingKey, @(moving), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (moving) {
        systemTitleBar(w).hidden = NO;
        ((NSView *)objc_getAssociatedObject(w, &kLightsViewKey)).hidden = YES;
        return;
    }
    __weak NSWindow *weak = w;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (NSWindow *strong = weak)
            placeLights(strong);
    });
}
}

void MacPlatform::setTallTitleBar(QWindow *window)
{
    NSWindow *w = nativeWindow(window);
    if (!w || objc_getAssociatedObject(w, &kLightsViewKey) || !w.contentView.superview
        || qEnvironmentVariableIsSet("ARIS_SYSTEM_LIGHTS"))
        return;
    rememberSystemLights(w);
    ArisLightsView *view = [[ArisLightsView alloc] initWithFrame:NSZeroRect];
    CGFloat x = 0, height = 0;
    for (NSWindowButton type : {NSWindowCloseButton, NSWindowMiniaturizeButton, NSWindowZoomButton}) {
        NSButton *b = [NSWindow standardWindowButton:type forStyleMask:w.styleMask];
        if (!b)
            continue;
        [b setFrameOrigin:NSMakePoint(x, 0)];
        x += b.frame.size.width + 6;
        height = std::max(height, b.frame.size.height);
        [view addSubview:b];
    }
    view.frame = NSMakeRect(0, 0, x - 6, height);
    view.autoresizingMask = NSViewMaxXMargin | NSViewMinYMargin;
    [w.contentView.superview addSubview:view positioned:NSWindowAbove relativeTo:nil];
    objc_setAssociatedObject(w, &kLightsViewKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak NSWindow *weak = w;
    [[NSNotificationCenter defaultCenter] addObserverForName:NSWindowDidResizeNotification object:w queue:nil
                                                  usingBlock:^(NSNotification *) {
        if (NSWindow *strong = weak)
            placeLights(strong);
    }];
    for (NSNotificationName name : @[NSWindowWillEnterFullScreenNotification, NSWindowWillExitFullScreenNotification]) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:w queue:nil usingBlock:^(NSNotification *) {
            if (NSWindow *strong = weak)
                lightsMoving(strong, true);
        }];
    }
    for (NSNotificationName name : @[NSWindowDidEnterFullScreenNotification, NSWindowDidExitFullScreenNotification]) {
        [[NSNotificationCenter defaultCenter] addObserverForName:name object:w queue:nil usingBlock:^(NSNotification *) {
            if (NSWindow *strong = weak)
                lightsMoving(strong, false);
        }];
    }
    placeLights(w);
}

// the three buttons shown for the window: our copies, or the system's
static NSArray<NSButton *> *lightButtons(NSWindow *w)
{
    NSView *view = objc_getAssociatedObject(w, &kLightsViewKey);
    if (view && !view.hidden)
        return (NSArray<NSButton *> *)view.subviews;
    if (NSArray *system = objc_getAssociatedObject(w, &kSystemButtonsKey))
        return system;
    NSMutableArray *all = [NSMutableArray array];
    for (NSWindowButton b : {NSWindowCloseButton, NSWindowMiniaturizeButton, NSWindowZoomButton})
        if (NSButton *button = [w standardWindowButton:b])
            [all addObject:button];
    return all;
}

QRectF MacPlatform::trafficLights(QWindow *window)
{
    NSWindow *w = nativeWindow(window);
    if (!w)
        return {};
    NSRect all = NSZeroRect;
    for (NSButton *button in lightButtons(w)) {
        if (button.hidden || !button.superview)
            continue;
        const NSRect r = [button convertRect:button.bounds toView:nil]; // window coordinates, from the bottom
        all = NSIsEmptyRect(all) ? r : NSUnionRect(all, r);
    }
    if (NSIsEmptyRect(all))
        return {};
    const double height = w.frame.size.height;
    return QRectF(all.origin.x, height - all.origin.y - all.size.height, all.size.width, all.size.height);
}

void MacPlatform::setAppearance(QWindow *window, bool dark)
{
    NSWindow *w = nativeWindow(window);
    if (w)
        w.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
}

void MacPlatform::setBackdrop(QWindow *window, bool blur, bool dark, int style)
{
    NSWindow *w = nativeWindow(window);
    if (!w || !w.contentView)
        return;
    setAppearance(window, dark);
    NSView *frame = w.contentView.superview;
    NSView *old = objc_getAssociatedObject(w, &kBackdropKey);

    // Light: Liquid Glass (clear, the desktop recognizable through it);
    // otherwise the deep blur of the system's windows, also while inactive
    bool glass = false;
    if (@available(macOS 26.0, *))
        glass = style == 0;

    NSView *view = nil;
    if (blur) {
        if (glass) {
            if (@available(macOS 26.0, *)) {
                NSGlassEffectView *g = [old isKindOfClass:[NSGlassEffectView class]] ? (NSGlassEffectView *)old : nil;
                if (!g)
                    g = [[NSGlassEffectView alloc] initWithFrame:frame.bounds];
                g.style = NSGlassEffectViewStyleClear;
                g.cornerRadius = 0; // (the window's own corners cut it)
                view = g;
            }
        } else {
            NSVisualEffectView *v = [old isKindOfClass:[NSVisualEffectView class]] ? (NSVisualEffectView *)old : nil;
            if (!v)
                v = [[NSVisualEffectView alloc] initWithFrame:frame.bounds];
            v.blendingMode = NSVisualEffectBlendingModeBehindWindow;
            v.material = NSVisualEffectMaterialUnderWindowBackground;
            v.state = style == 1 ? NSVisualEffectStateFollowsWindowActiveState : NSVisualEffectStateActive;
            view = v;
        }
    }
    if (old && old != view)
        [old removeFromSuperview];
    if (view && view.superview != frame) {
        view.frame = frame.bounds;
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [frame addSubview:view positioned:NSWindowBelow relativeTo:w.contentView];
    }
    objc_setAssociatedObject(w, &kBackdropKey, view, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    w.opaque = view == nil;
    w.backgroundColor = view ? NSColor.clearColor : NSColor.windowBackgroundColor;
    // (said outright: a see-through window otherwise lets clicks on its
    // clearest parts through to what is behind it, the desktop)
    w.ignoresMouseEvents = NO;
}

namespace {
char kLightsWantedKey;
char kLightsShownKey;

void applyLights(NSWindow *w, bool shown)
{
    NSNumber *now = objc_getAssociatedObject(w, &kLightsShownKey);
    if (now && now.boolValue == shown)
        return;
    objc_setAssociatedObject(w, &kLightsShownKey, @(shown), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    for (NSButton *button in lightButtons(w)) {
        // (faded, as the controls are)
        [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
            context.duration = 0.2;
            button.animator.alphaValue = shown ? 1.0 : 0.0;
        }];
    }
}

// the pointer over the traffic lights (or near them) shows them, whatever
// the player's controls do: a faded button cannot be clicked, and the
// pointer over them is not over the scene, which would show the controls
bool pointerNearLights(NSWindow *w, NSPoint p)
{
    NSRect all = NSZeroRect;
    for (NSButton *button in lightButtons(w)) {
        if (button.superview)
            all = NSIsEmptyRect(all) ? [button convertRect:button.bounds toView:nil]
                                     : NSUnionRect(all, [button convertRect:button.bounds toView:nil]);
    }
    return !NSIsEmptyRect(all) && NSPointInRect(p, NSInsetRect(all, -18, -14));
}

void watchPointer()
{
    static id monitor = nil;
    if (monitor)
        return;
    monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskMouseMoved | NSEventMaskMouseExited | NSEventMaskLeftMouseDragged
                                                    handler:^NSEvent *(NSEvent *e) {
        for (NSWindow *w in NSApp.windows) {
            NSNumber *wanted = objc_getAssociatedObject(w, &kLightsWantedKey);
            if (!wanted)
                continue;
            const bool near = e.window == w && pointerNearLights(w, e.locationInWindow);
            applyLights(w, wanted.boolValue || near);
        }
        return e;
    }];
}
}

void MacPlatform::setWindowButtonsShown(QWindow *window, bool shown)
{
    NSWindow *w = nativeWindow(window);
    if (!w)
        return;
    watchPointer();
    w.acceptsMouseMovedEvents = YES;
    objc_setAssociatedObject(w, &kLightsWantedKey, @(shown), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    const NSPoint p = [w mouseLocationOutsideOfEventStream];
    applyLights(w, shown || pointerNearLights(w, p));
}

void MacPlatform::titleBarDoubleClicked(QWindow *window)
{
    NSWindow *w = nativeWindow(window);
    if (!w)
        return;
    NSString *action = [[NSUserDefaults standardUserDefaults] stringForKey:@"AppleActionOnDoubleClick"];
    if ([action isEqualToString:@"Minimize"])
        [w performMiniaturize:nil];
    else if (![action isEqualToString:@"None"])
        [w performZoom:nil]; // (Maximize, Fill, or not set: zoom)
}

double MacPlatform::edrPotential(QWindow *window)
{
    NSWindow *w = nativeWindow(window);
    NSScreen *screen = w.screen ? w.screen : NSScreen.mainScreen;
    return screen ? screen.maximumPotentialExtendedDynamicRangeColorComponentValue : 1.0;
}

double MacPlatform::windowCornerRadius()
{
    // macOS 26 rounds windows more (with a toolbar more still)
    return QOperatingSystemVersion::current() >= QOperatingSystemVersion(QOperatingSystemVersion::MacOS, 26) ? 16.0 : 10.0;
}
