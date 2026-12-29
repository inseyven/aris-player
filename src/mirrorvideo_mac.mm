// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: VS mode's picture on macOS (see mirrorvideo_mac.h). As the main
// video's (mpvvideoitem_mac.mm): mpv draws with OpenGL into an IOSurface in
// half floats, Metal takes it to a CAMetalLayer. All of it on a thread of its
// own, so neither the interface nor the main picture waits for it.
#define GL_SILENCE_DEPRECATION 1

#include "mirrorvideo_mac.h"

#include <QGuiApplication>
#include <QLoggingCategory>
#include <QScreen>
#include <QSize>
#include <QWindow>

#include <algorithm>
#include <atomic>
#include <cmath>
#include <dlfcn.h>

#include <IOKit/IOKitLib.h>
#include <IOSurface/IOSurface.h>
#include <OpenGL/CGLIOSurface.h>
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>

#include <mpv/client.h>
#include <mpv/render_gl.h>

Q_DECLARE_LOGGING_CATEGORY(lcMirror)

// (its clicks go to the window under it: a double click there is ARIS's)
@interface ArisMirrorView : NSView
@end
@implementation ArisMirrorView
- (NSView *)hitTest:(NSPoint)point { return nil; }
@end

namespace {
constexpr int kPictures = 3; // in flight

void *glAddress(void *, const char *name)
{
    static void *lib = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_LAZY | RTLD_LOCAL);
    return lib ? dlsym(lib, name) : nullptr;
}

NSScreen *nativeScreen(QScreen *screen)
{
    if (!screen)
        return nil;
    if (auto *cocoa = screen->nativeInterface<QNativeInterface::QCocoaScreen>())
        return cocoa->nativeScreen();
    return nil;
}

struct Frame
{
    IOSurfaceRef surface = nullptr;
    GLuint tex = 0, fbo = 0;
    id<MTLTexture> in = nil;
    std::shared_ptr<std::atomic<bool>> busy = std::make_shared<std::atomic<bool>>(false);
};
}

struct MirrorVideo::Impl
{
    NSView *view = nil;
    CAMetalLayer *layer = nil;
    id<MTLDevice> device = nil;
    id<MTLCommandQueue> queue = nil;
    dispatch_queue_t work = nullptr; // where everything is drawn
    CGLContextObj gl = nullptr;
    mpv_handle *mpv = nullptr;
    mpv_render_context *ctx = nullptr;
    Frame pictures[kPictures];
    int next = 0;
    CGSize made = CGSizeZero;
    std::atomic<bool> asked{false};
    std::atomic<bool> gone{false};
    std::atomic<bool> again{false}; // (its size or its colors changed: the picture once more)
    std::atomic<int> width{1}, height{1};
    int hdr = -1;
    double headroom = 0;

    void ask()
    {
        if (gone || asked.exchange(true))
            return;
        dispatch_async(work, ^{
            asked = false;
            draw();
        });
    }

    void drop()
    {
        for (Frame &p : pictures) {
            if (p.fbo)
                glDeleteFramebuffers(1, &p.fbo);
            if (p.tex)
                glDeleteTextures(1, &p.tex);
            p.in = nil;
            if (p.surface)
                CFRelease(p.surface);
            p = Frame();
        }
    }

    bool make(int w, int h)
    {
        drop();
        for (Frame &p : pictures) {
            NSDictionary *props = @{(id)kIOSurfaceWidth: @(w), (id)kIOSurfaceHeight: @(h), (id)kIOSurfaceBytesPerElement: @8,
                                    (id)kIOSurfacePixelFormat: @(uint32_t('RGhA'))};
            p.surface = IOSurfaceCreate((__bridge CFDictionaryRef)props);
            if (!p.surface)
                return false;
            glGenTextures(1, &p.tex);
            glBindTexture(GL_TEXTURE_RECTANGLE, p.tex);
            if (CGLTexImageIOSurface2D(gl, GL_TEXTURE_RECTANGLE, GL_RGBA16F, w, h, GL_RGBA, GL_HALF_FLOAT, p.surface, 0) != kCGLNoError)
                return false;
            glBindTexture(GL_TEXTURE_RECTANGLE, 0);
            glGenFramebuffers(1, &p.fbo);
            glBindFramebuffer(GL_FRAMEBUFFER, p.fbo);
            glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_RECTANGLE, p.tex, 0);
            const bool complete = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
            glBindFramebuffer(GL_FRAMEBUFFER, 0);
            if (!complete)
                return false;
            MTLTextureDescriptor *t = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
                                                                                         width:NSUInteger(w) height:NSUInteger(h) mipmapped:NO];
            t.usage = MTLTextureUsageShaderRead;
            t.storageMode = device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
            p.in = [device newTextureWithDescriptor:t iosurface:p.surface plane:0];
            if (!p.in)
                return false;
        }
        made = CGSizeMake(w, h);
        next = 0;
        return true;
    }

    void draw()
    {
        if (gone || !ctx)
            return;
        @autoreleasepool {
            CGLSetCurrentContext(gl);
            const bool frame = mpv_render_context_update(ctx) & MPV_RENDER_UPDATE_FRAME;
            const int w = width, h = height;
            const bool resized = made.width != w || made.height != h;
            const bool redo = again.exchange(false);
            if (!frame && !resized && !redo) {
                CGLSetCurrentContext(nullptr);
                return;
            }
            if (resized && !make(w, h)) {
                qCWarning(lcMirror) << "VS: no picture of" << w << h;
                made = CGSizeZero;
                CGLSetCurrentContext(nullptr);
                return;
            }
            Frame &p = pictures[next];
            next = (next + 1) % kPictures;
            mpv_opengl_fbo fbo{int(p.fbo), w, h, GL_RGBA16F};
            int flip = 0, block = 0;
            mpv_render_param params[] = {
                {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
                {MPV_RENDER_PARAM_FLIP_Y, &flip},
                {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
                {MPV_RENDER_PARAM_INVALID, nullptr},
            };
            mpv_render_context_render(ctx, params);
            // (Metal reads it next: done before it does)
            glFinish();
            CGLSetCurrentContext(nullptr);
            layer.drawableSize = made;
            if (id<CAMetalDrawable> drawable = [layer nextDrawable]) {
                id<MTLCommandBuffer> cb = [queue commandBuffer];
                if (p.in.width == drawable.texture.width && p.in.height == drawable.texture.height) {
                    id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
                    [blit copyFromTexture:p.in toTexture:drawable.texture];
                    [blit endEncoding];
                }
                [cb presentDrawable:drawable];
                [cb commit];
            }
            mpv_render_context_report_swap(ctx);
        }
    }
};

MirrorVideo *MirrorVideo::create(QWindow *surface, mpv_handle *mpv)
{
    auto *d = new Impl;
    auto *self = new MirrorVideo;
    self->d = d;
    d->mpv = mpv;
    d->device = MTLCreateSystemDefaultDevice();
    d->queue = [d->device newCommandQueue];
    d->work = dispatch_queue_create("aris.vs", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));

    NSView *content = (__bridge NSView *)reinterpret_cast<void *>(surface->winId());
    d->view = [[ArisMirrorView alloc] initWithFrame:content.bounds];
    d->view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    d->layer = [CAMetalLayer layer];
    d->layer.device = d->device;
    d->layer.pixelFormat = MTLPixelFormatRGBA16Float;
    d->layer.framebufferOnly = NO;
    d->layer.opaque = YES;
    d->layer.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
    d->view.layer = d->layer;
    d->view.wantsLayer = YES;
    [content addSubview:d->view];

    __block bool ok = false;
    dispatch_sync(d->work, ^{
        for (CGLOpenGLProfile profile : {kCGLOGLPVersion_GL4_Core, kCGLOGLPVersion_3_2_Core}) {
            CGLPixelFormatAttribute attrs[] = {kCGLPFAOpenGLProfile, CGLPixelFormatAttribute(profile), kCGLPFAAccelerated,
                                               kCGLPFAAllowOfflineRenderers, CGLPixelFormatAttribute(0)};
            CGLPixelFormatObj pix = nullptr;
            GLint count = 0;
            if (CGLChoosePixelFormat(attrs, &pix, &count) != kCGLNoError || !pix)
                continue;
            const CGLError err = CGLCreateContext(pix, nullptr, &d->gl);
            CGLDestroyPixelFormat(pix);
            if (err == kCGLNoError && d->gl)
                break;
            d->gl = nullptr;
        }
        if (!d->gl)
            return;
        CGLSetCurrentContext(d->gl);
        mpv_opengl_init_params gl{glAddress, nullptr};
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
            {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &gl},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        ok = mpv_render_context_create(&d->ctx, mpv, params) >= 0;
        CGLSetCurrentContext(nullptr);
    });
    if (!ok) {
        qCWarning(lcMirror) << "VS: no picture on the other monitor (OpenGL)";
        delete self;
        return nullptr;
    }
    mpv_render_context_set_update_callback(d->ctx, [](void *p) { static_cast<Impl *>(p)->ask(); }, d);
    self->look(false);
    return self;
}

MirrorVideo::~MirrorVideo()
{
    Impl *i = d;
    if (i->ctx)
        mpv_render_context_set_update_callback(i->ctx, nullptr, nullptr);
    i->gone = true;
    // (what is being drawn, finished; then all of it gone, where it was made)
    dispatch_sync(i->work, ^{
        if (i->gl)
            CGLSetCurrentContext(i->gl);
        if (i->ctx)
            mpv_render_context_free(i->ctx);
        i->ctx = nullptr;
        if (i->gl) {
            i->drop();
            CGLSetCurrentContext(nullptr);
            CGLReleaseContext(i->gl);
        }
    });
    [i->view removeFromSuperview];
    delete i;
}

void MirrorVideo::look(bool hdr)
{
    NSWindow *window = d->view.window;
    NSScreen *screen = window.screen;
    const CGFloat scale = window.backingScaleFactor > 0 ? window.backingScaleFactor : 1;
    if (d->layer.contentsScale != scale)
        d->layer.contentsScale = scale;
    const int w = std::max(1, int(std::lround(d->view.bounds.size.width * scale)));
    const int h = std::max(1, int(std::lround(d->view.bounds.size.height * scale)));
    bool changed = w != d->width || h != d->height;
    d->width = w;
    d->height = h;

    // its colors: HDR as the main one's (linear light, 1.0 its white, above
    // it as far as this monitor goes now); SDR as the file says, in sRGB
    const bool bright = hdr && screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1.05;
    if (int(bright) != d->hdr) {
        d->hdr = bright;
        d->headroom = 0;
        CGColorSpaceRef space = CGColorSpaceCreateWithName(bright ? kCGColorSpaceExtendedLinearDisplayP3 : kCGColorSpaceSRGB);
        d->layer.wantsExtendedDynamicRangeContent = bright;
        d->layer.colorspace = space;
        CGColorSpaceRelease(space);
        mpv_set_property_string(d->mpv, "target-trc", bright ? "linear" : "auto");
        mpv_set_property_string(d->mpv, "target-prim", bright ? "display-p3" : "auto");
        if (!bright)
            mpv_set_property_string(d->mpv, "target-peak", "auto");
        changed = true;
    }
    if (bright) {
        const double now = std::max(1.0, double(screen.maximumExtendedDynamicRangeColorComponentValue));
        if (std::abs(now - d->headroom) > 0.05 * std::max(1.0, d->headroom)) {
            d->headroom = now;
            const QByteArray peak = QByteArray::number(int(std::lround(203.0 * now)));
            mpv_set_property_string(d->mpv, "target-peak", peak.constData());
            qCInfo(lcMirror) << "VS: that monitor shows" << now << "times white";
            changed = true;
        }
    }
    if (changed) {
        d->again = true;
        d->ask();
    }
}

void MirrorVideo::place(QWindow *surface, QScreen *screen, bool full)
{
    surface->setGeometry(full ? screen->geometry() : screen->availableGeometry());
    surface->show();
    NSWindow *window = ((__bridge NSView *)reinterpret_cast<void *>(surface->winId())).window;
    window.level = full ? NSMainMenuWindowLevel + 1 : NSNormalWindowLevel;
    window.hasShadow = NO;
    window.animationBehavior = NSWindowAnimationBehaviorNone;
    // (there whichever space that monitor is on, the main window in full screen too)
    window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary
                                | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    // (Qt keeps a window below the menu bar: over all of it, asked of the system)
    if (NSScreen *native = full ? nativeScreen(screen) : nil)
        [window setFrame:native.frame display:YES];
}

void MirrorVideo::addLight(QVariantMap *info, QScreen *screen)
{
    NSScreen *s = nativeScreen(screen);
    if (!s)
        return;
    const double boost = s.maximumPotentialExtendedDynamicRangeColorComponentValue;
    info->insert(QStringLiteral("hdr"), boost > 1.05);
    info->insert(QStringLiteral("boost"), boost);
    info->insert(QStringLiteral("bits"), int(NSBitsPerSampleFromDepth(s.depth)));
    const NSRect px = [s convertRectToBacking:s.frame];
    info->insert(QStringLiteral("width"), int(std::lround(px.size.width)));
    info->insert(QStringLiteral("height"), int(std::lround(px.size.height)));

    // the light it declares (its EDID), as macOS keeps it for each one plugged in
    const CGDirectDisplayID id = [s.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
    const uint32_t vendor = CGDisplayVendorNumber(id), model = CGDisplayModelNumber(id), serial = CGDisplaySerialNumber(id);
    io_iterator_t it = IO_OBJECT_NULL;
    if (IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMobileFramebuffer"), &it) != KERN_SUCCESS)
        return;
    while (io_service_t service = IOIteratorNext(it)) {
        NSDictionary *a = CFBridgingRelease(IORegistryEntryCreateCFProperty(service, CFSTR("DisplayAttributes"), kCFAllocatorDefault, 0));
        IOObjectRelease(service);
        if (![a isKindOfClass:NSDictionary.class])
            continue;
        NSDictionary *product = a[@"ProductAttributes"], *light = a[@"Luminance"];
        if (![product isKindOfClass:NSDictionary.class] || ![light isKindOfClass:NSDictionary.class]
            || [product[@"LegacyManufacturerID"] unsignedIntValue] != vendor || [product[@"ProductID"] unsignedIntValue] != model
            || (serial != 0 && product[@"SerialNumber"] && [product[@"SerialNumber"] unsignedIntValue] != serial))
            continue;
        // (16.16 fixed point, cd/m²)
        info->insert(QStringLiteral("peak"), [light[@"Max"] doubleValue] / 65536.0);
        info->insert(QStringLiteral("black"), [light[@"Min"] doubleValue] / 65536.0);
        break;
    }
    IOObjectRelease(it);
}
