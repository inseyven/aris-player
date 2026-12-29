// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - the video in the Qt Quick scene on macOS (Metal)
//
// mpv draws through the libmpv OpenGL render API in an OpenGL context of its
// own into IOSurfaces, which Metal reads as they are (no copy). With Super
// Resolution on, mpv draws at the video's own size and MetalFX upscales it to
// the size shown, in the frame's own command buffer, before Qt Quick draws.
// With ArtCNN chosen (SDR) the network doubles it first (ArtCnn, in Metal),
// and MetalFX does the rest of the way, or Lanczos the way back.
//
// HDR on a screen with EDR (the XDR displays, an HDR monitor): mpv draws in
// half floats, linear light with 1.0 as SDR white and above it as far as the
// screen's headroom goes, into a CAMetalLayer of its own below the scene (EDR,
// Display P3). macOS shows the brighter part brighter.
#define GL_SILENCE_DEPRECATION 1

#include "mpvvideoitem.h"
#include "mpvplayer.h"
#include "vtchain_mac.h"
#include "artcnn_mac.h"

#include <QPointer>
#include <QQuickWindow>
#include <QRunnable>
#include <QSGRendererInterface>
#include <QSGSimpleTextureNode>
#include <QElapsedTimer>
#include <QTimer>
#include <QtQuick/qsgtexture_platform.h>

#include <algorithm>
#include <cmath>
#include <dlfcn.h>
#include <vector>

#include <IOSurface/IOSurface.h>
#include <OpenGL/CGLIOSurface.h>
#include <OpenGL/OpenGL.h>
#include <OpenGL/gl3.h>
#import <AVFoundation/AVFoundation.h>
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#import <MetalPerformanceShaders/MetalPerformanceShaders.h>
#import <QuartzCore/CAMetalLayer.h>

#include <mpv/render_gl.h>

static MpvPlayer *s_player = nullptr;

// one clock for when mpv gives a picture and when it is shown (ms)
static const QElapsedTimer &videoClock()
{
    static const QElapsedTimer clock = [] { QElapsedTimer c; c.start(); return c; }();
    return clock;
}

void MpvVideoItem::setPlayer(MpvPlayer *player) { s_player = player; }
MpvPlayer *MpvVideoItem::player() { return s_player; }

static void *glProcAddress(void *, const char *name)
{
    static void *lib = dlopen("/System/Library/Frameworks/OpenGL.framework/OpenGL", RTLD_LAZY | RTLD_LOCAL);
    return lib ? dlsym(lib, name) : nullptr;
}

namespace {
// one picture: mpv draws into `surface` (GL `tex` / `fbo`), Metal reads it as
// `in`; `out` is MetalFX's upscaled one (none when shown at its own size)
struct Slot
{
    IOSurfaceRef surface = nullptr;
    GLuint tex = 0;
    GLuint fbo = 0;
    id<MTLTexture> in = nil;
    id<MTLTexture> out = nil;
    QSGTexture *qIn = nullptr;
    QSGTexture *qOut = nullptr;
    // Apple's effects (VtChain): the picture after them, the frame made
    // before it, and that one upscaled by MetalFX
    id<MTLTexture> cur = nil;
    id<MTLTexture> mid = nil;
    id<MTLTexture> outMid = nil;
    QSGTexture *qCur = nullptr;
    QSGTexture *qMid = nullptr;
    QSGTexture *qOutMid = nullptr;
    // ArtCNN: the picture (and the frame made before it) doubled by it
    id<MTLTexture> art = nil;
    id<MTLTexture> artMid = nil;
    QSGTexture *qArt = nullptr;
    QSGTexture *qArtMid = nullptr;
    int framesLeft = 0; // retired: frames until nothing in flight uses it
};

// pictures in flight: Qt Quick has up to two frames on the GPU while it draws
// the next into a third; Apple's effects show one a frame later still
constexpr int kSlots = 4;

// `from` to `out`: doubled by ArtCNN into `art` first (with `artcnn`), then
// MetalFX up the rest of the way, or Lanczos down to it (`out` nil: the
// doubled picture is shown as it is)
void upscale(id<MTLCommandBuffer> cb, ArtCnn *artcnn, MPSImageLanczosScale *lanczos, id<MTLFXSpatialScaler> scaler,
             id<MTLTexture> from, id<MTLTexture> art, id<MTLTexture> out)
{
    id<MTLTexture> src = from;
    if (artcnn && art && artcnn->encode(cb, from, art))
        src = art;
    if (!out || (src.width == out.width && src.height == out.height))
        return;
    if (src.width > out.width || src.height > out.height) {
        if (lanczos)
            [lanczos encodeToCommandBuffer:cb sourceTexture:src destinationTexture:out];
        return;
    }
    if (!scaler)
        return;
    scaler.colorTexture = src;
    scaler.outputTexture = out;
    scaler.inputContentWidth = src.width;
    scaler.inputContentHeight = src.height;
    [scaler encodeToCommandBuffer:cb];
}
}

class MacVideo
{
public:
    explicit MacVideo(QQuickWindow *window)
        : m_window(window)
    {
        m_work = dispatch_queue_create("aris.video.effects", DISPATCH_QUEUE_SERIAL);
    }

    // a picture through Apple's effects is ready (their thread): its slot,
    // whether the frame before it was made, when mpv gave it (ms)
    std::function<void(int, bool, qint64)> onProcessed;

    ~MacVideo()
    {
        dispatch_sync(m_work, ^{}); // (what is being made, finished)
        if (m_gl)
            CGLSetCurrentContext(m_gl);
        if (m_ctx) {
            mpv_render_context_set_update_callback(m_ctx, nullptr, nullptr);
            mpv_render_context_free(m_ctx);
        }
        for (Slot &s : m_slots)
            freeSlot(s);
        for (Slot &s : m_retired)
            freeSlot(s);
        delete m_chain;
        if (m_gl) {
            CGLSetCurrentContext(nullptr);
            CGLReleaseContext(m_gl);
        }
    }

    bool ready() const { return m_ctx != nullptr; }

    // the OpenGL context and mpv's render context (render thread)
    bool start(MpvVideoItem *item)
    {
        if (m_ctx)
            return true;
        if (!m_device) {
            QSGRendererInterface *rif = m_window->rendererInterface();
            if (!rif || rif->graphicsApi() != QSGRendererInterface::Metal)
                return false;
            m_device = (__bridge id<MTLDevice>)rif->getResource(m_window, QSGRendererInterface::DeviceResource);
            if (!m_device)
                return false;
            m_metalFx = [MTLFXSpatialScalerDescriptor supportsDevice:m_device];
        }
        if (!m_gl && !createGl())
            return false;
        mpv_handle *mpv = s_player ? s_player->handle() : nullptr;
        if (!mpv)
            return false;
        CGLSetCurrentContext(m_gl);
        mpv_opengl_init_params glParams{glProcAddress, nullptr};
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_API_TYPE, const_cast<char *>(MPV_RENDER_API_TYPE_OPENGL)},
            {MPV_RENDER_PARAM_OPENGL_INIT_PARAMS, &glParams},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        if (mpv_render_context_create(&m_ctx, mpv, params) < 0) {
            qWarning("could not create the mpv render context");
            m_ctx = nullptr;
            CGLSetCurrentContext(nullptr);
            return false;
        }
        mpv_render_context_set_update_callback(m_ctx, [](void *p) {
            QMetaObject::invokeMethod(static_cast<MpvVideoItem *>(p), "update", Qt::QueuedConnection);
        }, item);
        CGLSetCurrentContext(nullptr);
        QMetaObject::invokeMethod(s_player, &MpvPlayer::setRenderReady, Qt::QueuedConnection);
        return true;
    }

    bool metalFx() const { return m_metalFx; }

    // ArtCNN doubling mpv's picture (SDR, sync): false when it cannot here
    bool setArtCnn(bool on)
    {
        if (on && !m_artTried) {
            m_artTried = true;
            m_artcnn = ArtCnn::create(m_device);
            if (m_artcnn)
                qInfo("video: ArtCNN in Metal");
            else
                qWarning("video: no ArtCNN here (Metal Performance Shaders)");
        }
        const bool use = on && m_artcnn;
        if (use != m_useArt) {
            m_useArt = use;
            m_in = m_out = QSize(); // (the pictures made again, with it or without)
        }
        return use;
    }

    // the EDR layer to draw into (nil: the scene's texture, SDR). Sync.
    void setLayer(CAMetalLayer *layer)
    {
        if (layer == m_layer)
            return;
        m_layer = layer;
        m_in = m_out = QSize(); // (the pictures made again, in their format)
    }
    bool hdr() const { return m_layer != nil; }

    // Apple's effects on mpv's pictures of `in` (sync): super resolution by
    // `scale` (1: none), smooth motion. Empty `in`: none. Returns the size of
    // the pictures they give once they are ready (empty until then).
    QSize setEffects(const QSize &in, float scale, bool interpolate, std::function<void()> wake)
    {
        if (in.isEmpty() || (scale <= 1 && !interpolate) || !m_device) {
            if (m_chain)
                m_chain->configure(QSize(), 1, false);
            return QSize();
        }
        if (!m_chain)
            m_chain = new VtChain(m_device, kSlots, std::move(wake));
        if (!m_chain->configuredFor(in, scale, interpolate)) {
            VtChain *chain = m_chain;
            dispatch_sync(m_work, ^{ chain->configure(in, scale, interpolate); });
        }
        return m_chain->ready() ? m_chain->outSize() : QSize();
    }
    void discontinuity()
    {
        if (VtChain *chain = m_chain)
            dispatch_async(m_work, ^{ chain->discontinuity(); });
    }
    // what is shown of Apple's effects' pictures: a slot, the frame made
    // before its picture (0) or the picture (1)
    void setDisplay(int slot, int phase)
    {
        m_dispSlot = slot;
        m_phase = phase;
    }

    // sizes for the next picture (sync, render thread); true: draw a new one
    // `in`: mpv's picture, `out`: shown (equal: no upscaling), `vt`: after
    // Apple's effects (empty: none)
    bool prepare(const QSize &in, const QSize &out, bool newFrame, const QSize &vt = QSize())
    {
        const bool resized = in != m_in || out != m_out || vt != m_vt;
        if (resized) {
            CGLSetCurrentContext(m_gl);
            for (Slot &s : m_slots) {
                if (s.surface) {
                    s.framesLeft = kSlots + 1;
                    m_retired.push_back(s);
                }
                s = Slot();
            }
            m_in = in;
            m_out = out;
            m_vt = vt;
            m_scaler = nil;
            bool ok = true;
            for (Slot &s : m_slots)
                ok = ok && makeSlot(s);
            CGLSetCurrentContext(nullptr);
            if (!ok) {
                qWarning() << "video: no picture of" << in << "for" << out;
                m_in = m_out = QSize();
                return false;
            }
            if (scalerInput() != out)
                makeScaler();
        }
        if (!resized && !newFrame && m_shown >= 0)
            return false;
        m_next = (m_shown + 1) % kSlots;
        m_shown = m_next;
        return true;
    }

    QSGTexture *shownTexture() const
    {
        if (m_shown < 0 || m_in.isEmpty() || hdr())
            return nullptr;
        // (scaled to the size shown when something does it; else ArtCNN's
        // picture, else mpv's or Apple's, Qt Quick scaling it)
        const bool outMade = m_scaler || downscale();
        auto pick = [&](QSGTexture *out, QSGTexture *art, QSGTexture *plain) {
            if (out && outMade)
                return out;
            return m_useArt && art ? art : plain;
        };
        if (!m_vt.isEmpty()) {
            if (m_dispSlot < 0)
                return nullptr;
            const Slot &s = m_slots[m_dispSlot];
            if (m_phase == 0)
                return pick(s.qOutMid, s.qArtMid, s.qMid);
            return pick(s.qOut, s.qArt, s.qCur);
        }
        const Slot &s = m_slots[m_shown];
        return pick(m_in != m_out ? s.qOut : nullptr, s.qArt, s.qIn);
    }

    // before Qt Quick draws the frame (render thread)
    void render()
    {
        for (auto it = m_retired.begin(); it != m_retired.end();) {
            if (--it->framesLeft <= 0) {
                CGLSetCurrentContext(m_gl);
                freeSlot(*it);
                it = m_retired.erase(it);
            } else {
                ++it;
            }
        }
        if (m_next < 0 || !m_ctx)
            return;
        Slot &s = m_slots[m_next];
        m_next = -1;

        static const bool timing = qEnvironmentVariableIsSet("ARIS_VIDEO_TIMING");
        QElapsedTimer clock;
        if (timing)
            clock.start();
        CGLSetCurrentContext(m_gl);
        mpv_opengl_fbo fbo{int(s.fbo), m_in.width(), m_in.height(), hdr() ? GL_RGBA16F : GL_RGBA8};
        int flipY = 0;
        // (not waiting here for the picture's moment: that held Qt Quick's
        // render thread, and every animation with it, ~35 ms a picture.
        // mpv asks for each picture at its moment through the update callback)
        int block = 0;
        mpv_render_param params[] = {
            {MPV_RENDER_PARAM_OPENGL_FBO, &fbo},
            {MPV_RENDER_PARAM_FLIP_Y, &flipY},
            {MPV_RENDER_PARAM_BLOCK_FOR_TARGET_TIME, &block},
            {MPV_RENDER_PARAM_INVALID, nullptr},
        };
        mpv_render_context_render(m_ctx, params);
        const double renderMs = timing ? clock.nsecsElapsed() / 1e6 : 0;
        // (Metal reads it next, on its own queue: done before it does)
        glFinish();
        if (timing)
            m_renderSum += renderMs;
        CGLSetCurrentContext(nullptr);
        if (timing) {
            m_timeSum += clock.nsecsElapsed() / 1e6;
            if (++m_timeCount == 120) {
                qInfo("video: mpv %dx%d -> %dx%d, %.2f ms a picture (%.2f ms in mpv's render call)", m_in.width(), m_in.height(),
                      m_out.width(), m_out.height(), m_timeSum / m_timeCount, m_renderSum / m_timeCount);
                m_timeSum = 0;
                m_renderSum = 0;
                m_timeCount = 0;
            }
        }

        if (timing && hdr() && m_timeCount == 60) {
            // (diagnostics: the brightest value mpv wrote, 1.0 being white)
            IOSurfaceLock(s.surface, kIOSurfaceLockReadOnly, nullptr);
            const auto *base = static_cast<const uint8_t *>(IOSurfaceGetBaseAddress(s.surface));
            const size_t stride = IOSurfaceGetBytesPerRow(s.surface);
            float brightest = 0;
            for (int y = 0; y < m_in.height(); y += 16)
                for (int x = 0; x < m_in.width(); x += 16) {
                    const auto *px = reinterpret_cast<const _Float16 *>(base + y * stride) + x * 4;
                    brightest = std::max({brightest, float(px[0]), float(px[1]), float(px[2])});
                }
            IOSurfaceUnlock(s.surface, kIOSurfaceLockReadOnly, nullptr);
            qInfo("video: HDR picture, brightest %.2f× white", brightest);
        }
        if (m_chain)
            m_chain->tick();
        if (hdr()) {
            present(s);
        } else if (!m_vt.isEmpty() && s.cur) {
            // Apple's effects, then MetalFX the rest of the way: on their own
            // thread (they take longer than a frame of the interface may)
            VtChain *chain = m_chain;
            id<MTLTexture> in = s.in, cur = s.cur, mid = s.mid, out = s.out, outMid = s.outMid;
            id<MTLTexture> art = s.art, artMid = s.artMid;
            id<MTLFXSpatialScaler> scaler = m_scaler;
            MPSImageLanczosScale *lanczos = m_lanczos;
            ArtCnn *artcnn = m_useArt ? m_artcnn.get() : nullptr;
            const int slot = int(&s - m_slots);
            const qint64 at = videoClock().elapsed();
            auto done = onProcessed;
            dispatch_async(m_work, ^{
                const bool made = chain->process(in, cur, mid, slot, [&](id<MTLCommandBuffer> cb, bool between) {
                    upscale(cb, artcnn, lanczos, scaler, cur, art, out);
                    if (between)
                        upscale(cb, artcnn, lanczos, scaler, mid, artMid, outMid);
                });
                if (done)
                    done(slot, made, at);
            });
        } else if ((m_scaler && s.out) || (m_useArt && s.art)) {
            QSGRendererInterface *rif = m_window->rendererInterface();
            id<MTLCommandBuffer> cb = (__bridge id<MTLCommandBuffer>)rif->getResource(m_window, QSGRendererInterface::CommandListResource);
            if (cb)
                upscale(cb, m_useArt ? m_artcnn.get() : nullptr, m_lanczos, m_scaler, s.in, s.art, s.out);
        }
        mpv_render_context_report_swap(m_ctx);
    }

    uint64_t pending() { return m_ctx ? mpv_render_context_update(m_ctx) : 0; }

private:
    // HDR: the picture (upscaled by MetalFX, or as it is) into the EDR layer
    void present(Slot &s)
    {
        if (!m_queue)
            m_queue = [m_device newCommandQueue];
        const CGSize size = CGSizeMake(m_out.width(), m_out.height());
        if (!CGSizeEqualToSize(m_layer.drawableSize, size))
            m_layer.drawableSize = size;
        id<CAMetalDrawable> drawable = [m_layer nextDrawable];
        if (!drawable)
            return;
        id<MTLCommandBuffer> cb = [m_queue commandBuffer];
        id<MTLTexture> from = s.in;
        if (m_scaler && s.out) {
            m_scaler.colorTexture = s.in;
            m_scaler.outputTexture = s.out;
            m_scaler.inputContentWidth = NSUInteger(m_in.width());
            m_scaler.inputContentHeight = NSUInteger(m_in.height());
            [m_scaler encodeToCommandBuffer:cb];
            from = s.out;
        }
        if (from.width == drawable.texture.width && from.height == drawable.texture.height) {
            id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
            [blit copyFromTexture:from toTexture:drawable.texture];
            [blit endEncoding];
        }
        [cb presentDrawable:drawable];
        [cb commit];
    }

    bool createGl()
    {
        const CGLOpenGLProfile profiles[] = {kCGLOGLPVersion_GL4_Core, kCGLOGLPVersion_3_2_Core};
        for (CGLOpenGLProfile profile : profiles) {
            CGLPixelFormatAttribute attrs[] = {
                kCGLPFAOpenGLProfile, CGLPixelFormatAttribute(profile),
                kCGLPFAAccelerated, kCGLPFAAllowOfflineRenderers,
                CGLPixelFormatAttribute(0),
            };
            CGLPixelFormatObj pix = nullptr;
            GLint count = 0;
            if (CGLChoosePixelFormat(attrs, &pix, &count) != kCGLNoError || !pix)
                continue;
            const CGLError err = CGLCreateContext(pix, nullptr, &m_gl);
            CGLDestroyPixelFormat(pix);
            if (err == kCGLNoError && m_gl)
                return true;
            m_gl = nullptr;
        }
        qWarning("video: no OpenGL context for mpv");
        return false;
    }

    bool makeSlot(Slot &s)
    {
        const int w = m_in.width(), h = m_in.height();
        const bool half = hdr();
        NSDictionary *props = @{
            (id)kIOSurfaceWidth: @(w),
            (id)kIOSurfaceHeight: @(h),
            (id)kIOSurfaceBytesPerElement: @(half ? 8 : 4),
            (id)kIOSurfacePixelFormat: @(uint32_t(half ? 'RGhA' : 'BGRA')),
        };
        s.surface = IOSurfaceCreate((__bridge CFDictionaryRef)props);
        if (!s.surface)
            return false;

        glGenTextures(1, &s.tex);
        glBindTexture(GL_TEXTURE_RECTANGLE, s.tex);
        const CGLError bound = half
            ? CGLTexImageIOSurface2D(m_gl, GL_TEXTURE_RECTANGLE, GL_RGBA16F, w, h, GL_RGBA, GL_HALF_FLOAT, s.surface, 0)
            : CGLTexImageIOSurface2D(m_gl, GL_TEXTURE_RECTANGLE, GL_RGBA, w, h, GL_BGRA,
                                     GL_UNSIGNED_INT_8_8_8_8_REV, s.surface, 0);
        if (bound != kCGLNoError) {
            qWarning("video: IOSurface not usable by OpenGL (%d)", int(bound));
            return false;
        }
        glTexParameteri(GL_TEXTURE_RECTANGLE, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_RECTANGLE, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glBindTexture(GL_TEXTURE_RECTANGLE, 0);
        glGenFramebuffers(1, &s.fbo);
        glBindFramebuffer(GL_FRAMEBUFFER, s.fbo);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_RECTANGLE, s.tex, 0);
        const bool complete = glCheckFramebufferStatus(GL_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        if (!complete)
            return false;

        const MTLPixelFormat format = half ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;
        MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                                                                     width:NSUInteger(w)
                                                                                    height:NSUInteger(h)
                                                                                 mipmapped:NO];
        d.usage = MTLTextureUsageShaderRead;
        d.storageMode = m_device.hasUnifiedMemory ? MTLStorageModeShared : MTLStorageModeManaged;
        s.in = [m_device newTextureWithDescriptor:d iosurface:s.surface plane:0];
        if (!s.in)
            return false;
        if (!half)
            s.qIn = QNativeInterface::QSGMetalTexture::fromNative(s.in, m_window, m_in);

        if (!m_vt.isEmpty() && !half) {
            MTLTextureDescriptor *v = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                         width:NSUInteger(m_vt.width())
                                                                                        height:NSUInteger(m_vt.height())
                                                                                     mipmapped:NO];
            v.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
            v.storageMode = MTLStorageModePrivate;
            s.cur = [m_device newTextureWithDescriptor:v];
            s.mid = [m_device newTextureWithDescriptor:v];
            if (!s.cur || !s.mid)
                return false;
            s.qCur = QNativeInterface::QSGMetalTexture::fromNative(s.cur, m_window, m_vt);
            s.qMid = QNativeInterface::QSGMetalTexture::fromNative(s.mid, m_window, m_vt);
        }
        if (m_useArt && !half) {
            const QSize art = artSize();
            MTLTextureDescriptor *a = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                         width:NSUInteger(art.width())
                                                                                        height:NSUInteger(art.height())
                                                                                     mipmapped:NO];
            a.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
            a.storageMode = MTLStorageModePrivate;
            s.art = [m_device newTextureWithDescriptor:a];
            if (!s.art)
                return false;
            s.qArt = QNativeInterface::QSGMetalTexture::fromNative(s.art, m_window, art);
            if (!m_vt.isEmpty()) {
                s.artMid = [m_device newTextureWithDescriptor:a];
                if (!s.artMid)
                    return false;
                s.qArtMid = QNativeInterface::QSGMetalTexture::fromNative(s.artMid, m_window, art);
            }
        }
        if (scalerInput() != m_out) {
            MTLTextureDescriptor *o = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                                                                         width:NSUInteger(m_out.width())
                                                                                        height:NSUInteger(m_out.height())
                                                                                     mipmapped:NO];
            o.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite | MTLTextureUsageRenderTarget;
            o.storageMode = MTLStorageModePrivate;
            s.out = [m_device newTextureWithDescriptor:o];
            if (s.out && !half)
                s.qOut = QNativeInterface::QSGMetalTexture::fromNative(s.out, m_window, m_out);
            if (!m_vt.isEmpty() && !half) {
                s.outMid = [m_device newTextureWithDescriptor:o];
                if (s.outMid)
                    s.qOutMid = QNativeInterface::QSGMetalTexture::fromNative(s.outMid, m_window, m_out);
            }
        }
        return true;
    }

    void makeScaler()
    {
        // (ArtCNN's picture bigger than shown: Lanczos down, MetalFX only goes up)
        if (downscale()) {
            if (!m_lanczos)
                m_lanczos = [[MPSImageLanczosScale alloc] initWithDevice:m_device];
            return;
        }
        if (!m_metalFx)
            return;
        MTLFXSpatialScalerDescriptor *d = [MTLFXSpatialScalerDescriptor new];
        const QSize input = scalerInput();
        d.inputWidth = NSUInteger(input.width());
        d.inputHeight = NSUInteger(input.height());
        d.outputWidth = NSUInteger(m_out.width());
        d.outputHeight = NSUInteger(m_out.height());
        const MTLPixelFormat format = hdr() ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;
        d.colorTextureFormat = format;
        d.outputTextureFormat = format;
        // (HDR: linear light, beyond 1.0)
        d.colorProcessingMode = hdr() ? MTLFXSpatialScalerColorProcessingModeHDR
                                      : MTLFXSpatialScalerColorProcessingModePerceptual;
        m_scaler = [d newSpatialScalerWithDevice:m_device];
        if (!m_scaler)
            qWarning() << "video: MetalFX has no scaler for" << input << "to" << m_out;
        else
            qInfo() << "video: MetalFX" << input << "to" << m_out;
    }

    // what ArtCNN takes: mpv's picture, or the one after Apple's effects;
    // its picture, twice that; what MetalFX takes: ArtCNN's, or that one
    QSize baseSize() const { return m_vt.isEmpty() ? m_in : m_vt; }
    QSize artSize() const { return m_useArt ? baseSize() * 2 : QSize(); }
    QSize scalerInput() const { return m_useArt ? artSize() : baseSize(); }
    bool downscale() const
    {
        return m_useArt && (m_out.width() < artSize().width() || m_out.height() < artSize().height());
    }

    void freeSlot(Slot &s)
    {
        delete s.qIn;
        delete s.qOut;
        delete s.qCur;
        delete s.qMid;
        delete s.qOutMid;
        delete s.qArt;
        delete s.qArtMid;
        s.cur = s.mid = s.outMid = nil;
        s.art = s.artMid = nil;
        if (s.fbo)
            glDeleteFramebuffers(1, &s.fbo);
        if (s.tex)
            glDeleteTextures(1, &s.tex);
        s.in = nil;
        s.out = nil;
        if (s.surface)
            CFRelease(s.surface);
        s = Slot();
    }

    QQuickWindow *m_window;
    id<MTLDevice> m_device = nil;
    bool m_metalFx = false;
    CGLContextObj m_gl = nullptr;
    mpv_render_context *m_ctx = nullptr;
    Slot m_slots[kSlots];
    std::vector<Slot> m_retired;
    id<MTLFXSpatialScaler> m_scaler = nil;
    MPSImageLanczosScale *m_lanczos = nil;
    std::unique_ptr<ArtCnn> m_artcnn;
    bool m_artTried = false;
    bool m_useArt = false;
    CAMetalLayer *m_layer = nil;
    id<MTLCommandQueue> m_queue = nil;
    QSize m_in, m_out, m_vt;
    VtChain *m_chain = nullptr;
    int m_phase = 1; // 0: the frame made between is shown, 1: the picture
    int m_dispSlot = -1;
    dispatch_queue_t m_work = nullptr;
    int m_shown = -1; // the slot shown (and drawn into this frame, m_next)
    int m_next = -1;
    double m_timeSum = 0;
    double m_renderSum = 0;
    int m_timeCount = 0;
};

MpvVideoItem::MpvVideoItem(QQuickItem *parent)
    : QQuickItem(parent)
{
    setFlag(ItemHasContents, true);
    connect(this, &QQuickItem::windowChanged, this, &MpvVideoItem::attach);
    if (s_player) {
        connect(s_player, &MpvPlayer::videoScalingChanged, this, &QQuickItem::update);
        // (no frame made between the last picture of one file and the first of the next)
        connect(s_player, &MpvPlayer::fileLoaded, this, [this] { m_discontinuity = true; });
        connect(s_player, &MpvPlayer::hdrChanged, this, &MpvVideoItem::updateHdr);
        connect(s_player, &MpvPlayer::protectedVideoChanged, this, &MpvVideoItem::updateHdr);
    }
    // (the screen's headroom changes with its brightness, and the window may
    // move to another screen)
    m_hdrTimer = new QTimer(this);
    m_hdrTimer->setInterval(500);
    connect(m_hdrTimer, &QTimer::timeout, this, &MpvVideoItem::updateHdr);
    m_hdrTimer->start();
}

MpvVideoItem::~MpvVideoItem()
{
    // (the scene graph is gone with its window, or takes it in releaseResources)
    if (m_hdrView) {
        NSView *view = (__bridge_transfer NSView *)m_hdrView;
        [view removeFromSuperview];
        m_hdrView = nullptr;
    }
    if (m_drmView) {
        NSView *view = (__bridge_transfer NSView *)m_drmView;
        [view removeFromSuperview];
        m_drmView = nullptr;
    }
}

// protected video: the system's own layer, below the scene, where this item
// is (the scene is see-through there)
void MpvVideoItem::updateProtected()
{
    auto *layer = (__bridge CALayer *)(s_player ? s_player->protectedLayer() : nullptr);
    QQuickWindow *w = window();
    NSWindow *nswin = w && w->handle() ? ((__bridge NSView *)reinterpret_cast<void *>(w->winId())).window : nil;
    const bool wanted = layer && nswin && isVisible() && width() >= w->width() - 1 && height() >= w->height() - 1;
    if (m_drmView && (!wanted || ((__bridge NSView *)m_drmView).layer.sublayers.firstObject != layer)) {
        NSView *view = (__bridge_transfer NSView *)m_drmView;
        m_drmView = nullptr;
        [view removeFromSuperview];
        emit nativeLayerChanged();
        update();
    }
    if (!wanted)
        return;
    if (!m_drmView) {
        NSView *content = nswin.contentView;
        NSView *view = [[NSView alloc] initWithFrame:content.frame];
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        view.wantsLayer = YES;
        view.layer.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
        layer.autoresizingMask = kCALayerWidthSizable | kCALayerHeightSizable;
        layer.frame = view.layer.bounds;
        [view.layer addSublayer:layer];
        [content.superview addSubview:view positioned:NSWindowBelow relativeTo:content];
        m_drmView = (__bridge_retained void *)view;
        emit nativeLayerChanged();
        update();
    }
}

void MpvVideoItem::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    updateHdr();
}

void MpvVideoItem::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    if (change == ItemVisibleHasChanged)
        updateHdr();
}

// HDR: the EDR layer (or not), and how bright mpv may go (GUI thread)
void MpvVideoItem::updateHdr()
{
    updateProtected();
    QQuickWindow *w = window();
    NSWindow *nswin = nil;
    if (w && w->handle())
        nswin = ((__bridge NSView *)reinterpret_cast<void *>(w->winId())).window;
    NSScreen *screen = nswin.screen;
    const double potential = screen ? screen.maximumPotentialExtendedDynamicRangeColorComponentValue : 1.0;
    // the whole window (not the mini player, with its corners), HDR, a screen
    // that can show brighter than white
    const bool wanted = s_player && nswin && isVisible() && !s_player->protectedVideo() && !s_player->hdrFormat().isEmpty() && potential > 1.05
                        && width() >= w->width() - 1 && height() >= w->height() - 1;

    if (wanted && !m_hdrView) {
        NSView *content = nswin.contentView;
        NSView *frame = content.superview;
        NSView *view = [[NSView alloc] initWithFrame:content.frame];
        view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        CAMetalLayer *layer = [CAMetalLayer layer];
        layer.device = MTLCreateSystemDefaultDevice();
        layer.pixelFormat = MTLPixelFormatRGBA16Float;
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearDisplayP3);
        layer.colorspace = space;
        CGColorSpaceRelease(space);
        layer.wantsExtendedDynamicRangeContent = YES;
        layer.framebufferOnly = NO;
        layer.opaque = YES;
        layer.backgroundColor = CGColorGetConstantColor(kCGColorBlack);
        layer.contentsScale = nswin.backingScaleFactor;
        view.layer = layer;
        view.wantsLayer = YES;
        // below the scene, above the window's glass
        [frame addSubview:view positioned:NSWindowBelow relativeTo:content];
        m_hdrView = (__bridge_retained void *)view;
        qInfo("video: HDR through an EDR layer (headroom up to %.1f×)", potential);
        emit nativeLayerChanged();
        update();
    } else if (!wanted && m_hdrView) {
        NSView *view = (__bridge_transfer NSView *)m_hdrView;
        m_hdrView = nullptr;
        [view removeFromSuperview];
        emit nativeLayerChanged();
        update();
    }
    if (m_hdrView) {
        NSView *view = (__bridge NSView *)m_hdrView;
        if (view.layer.contentsScale != nswin.backingScaleFactor)
            view.layer.contentsScale = nswin.backingScaleFactor;
    }

    // how much brighter than white the screen shows right now (it grows once
    // an EDR layer is up, and with the screen's brightness)
    double headroom = 0;
    if (m_hdrView)
        headroom = std::max(1.0, double(screen.maximumExtendedDynamicRangeColorComponentValue));
    if (std::abs(headroom - m_headroom) > 0.05 * std::max(1.0, m_headroom)) {
        m_headroom = headroom;
        if (s_player)
            s_player->setEdrHeadroom(headroom);
    }
}

void MpvVideoItem::attach(QQuickWindow *window)
{
    if (m_window)
        disconnect(m_window, nullptr, this, nullptr);
    m_window = window;
    if (!window)
        return;
    connect(window, &QQuickWindow::beforeRendering, this, &MpvVideoItem::renderFrame, Qt::DirectConnection);
    connect(window, &QQuickWindow::sceneGraphInvalidated, this, &MpvVideoItem::invalidate, Qt::DirectConnection);
}

void MpvVideoItem::renderFrame()
{
    if (m_video)
        m_video->render();
}

void MpvVideoItem::invalidate()
{
    delete m_video;
    m_video = nullptr;
}

namespace {
class Cleanup : public QRunnable
{
public:
    explicit Cleanup(MacVideo *video) : m_video(video) {}
    void run() override { delete m_video; }
private:
    MacVideo *m_video;
};
}

void MpvVideoItem::releaseResources()
{
    if (m_video && window())
        window()->scheduleRenderJob(new Cleanup(m_video), QQuickWindow::BeforeSynchronizingStage);
    m_video = nullptr;
}

// a picture through Apple's effects is ready: shown at its moment. With
// smooth motion every picture comes a frame late (the audio waits as long,
// MpvPlayer::applyMotionDelay), the frame made before it half a frame earlier
void MpvVideoItem::showProcessed(int slot, bool between, qint64 at)
{
    const double fps = s_player ? s_player->motionSourceFps() : 0;
    const qint64 now = videoClock().elapsed();
    auto showAt = [this, now](qint64 when, int s, int phase) {
        QPointer<MpvVideoItem> self(this);
        const int wait = int(std::max<qint64>(0, when - now));
        if (wait == 0) {
            m_dispSlot = s;
            m_dispPhase = phase;
            update();
            return;
        }
        QTimer::singleShot(wait, Qt::PreciseTimer, this, [self, s, phase] {
            if (!self)
                return;
            self->m_dispSlot = s;
            self->m_dispPhase = phase;
            self->update();
        });
    };
    if (fps > 0) {
        const qint64 frame = qint64(std::lround(1000.0 / fps));
        if (between)
            showAt(at + frame / 2, slot, 0);
        showAt(at + frame, slot, 1);
    } else {
        showAt(now, slot, 1);
    }
}

QSGNode *MpvVideoItem::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<QSGSimpleTextureNode *>(old);
    if (m_drmView) { // (its own layer shows it)
        delete node;
        return nullptr;
    }
    if (!m_video)
        m_video = new MacVideo(window());
    if (!m_video->start(this)) {
        // (mpv not started yet: look again in a moment)
        QMetaObject::invokeMethod(this, [this] { QTimer::singleShot(100, this, &QQuickItem::update); }, Qt::QueuedConnection);
        delete node;
        return nullptr;
    }

    const qreal dpr = window()->effectiveDevicePixelRatio();
    const QSize out = (size() * dpr).toSize().expandedTo(QSize(1, 1));
    QSize in = out;
    double scale = 1.0;
    // ArtCNN chosen (SDR): it doubles mpv's picture, from 1.3 times bigger
    // shown (as mpv's shader on Windows), MetalFX or Lanczos the rest
    const bool artWanted = s_player && s_player->nativeArtCnn() && !m_hdrView;
    if ((m_video->metalFx() || artWanted) && s_player) {
        const QSize video = s_player->nativeUpscaleSource();
        if (video.width() > 0 && video.height() > 0) {
            const double f = std::min(double(out.width()) / video.width(), double(out.height()) / video.height());
            // (a little bigger: mpv's own scaling is as good)
            if (f > (artWanted ? 1.3 : 1.1)) {
                scale = std::min(f, 3.0);
                in = QSize(std::max(1, int(std::lround(out.width() / scale))),
                           std::max(1, int(std::lround(out.height() / scale))));
            }
        }
    }

    // Apple's effects (SDR only): super resolution on mpv's picture where the
    // network takes its size (up to 720p), smooth motion (films and series)
    const double fps = s_player->motionSourceFps();
    const bool interpolate = !m_hdrView && fps > 0 && VtChain::interpolationSupported();
    QSize base = in;
    // (smooth motion takes up to 1920×1080 pixels: mpv draws no bigger than
    // the video, nor than that, and MetalFX does the rest)
    constexpr double kMotionPixels = 1920.0 * 1080.0;
    if (interpolate) {
        const QSize video = s_player->shownVideoSize();
        if (base == out && video.width() > 0 && video.height() > 0) {
            const double f = std::min(1.0, std::min(double(out.width()) / video.width(), double(out.height()) / video.height()));
            const double fit = std::min(double(out.width()) / video.width(), double(out.height()) / video.height());
            // the window's shape, at the video's own size (its bars drawn by mpv)
            const double k = std::min(f, 1.0) / fit;
            base = QSize(std::max(2, int(out.width() * k)), std::max(2, int(out.height() * k)));
        }
        const double area = double(base.width()) * base.height();
        if (area > kMotionPixels) {
            const double k = std::sqrt(kMotionPixels / area);
            base = QSize(int(base.width() * k), int(base.height() * k));
        }
    }
    // (ArtCNN instead of Apple's super resolution)
    const bool art = m_video->setArtCnn(artWanted && in != out);
    float appleScale = !m_hdrView && in != out && !art ? VtChain::superResolutionFor(base, out) : 1.0f;
    if (interpolate && double(base.width()) * appleScale * base.height() * appleScale > kMotionPixels)
        appleScale = 1.0f;
    QPointer<MpvVideoItem> self(this);
    QSize vt = m_video->setEffects(m_hdrView ? QSize() : base, appleScale, interpolate, [self] {
        QMetaObject::invokeMethod(self.data(), "update", Qt::QueuedConnection);
    });
    if (!vt.isEmpty()) {
        in = QSize(base.width() & ~1, base.height() & ~1);
        // (MetalFX the rest of the way, or nothing left to do)
        scale = double(out.width()) / vt.width();
    }
    s_player->reportNativeUpscale((vt.isEmpty() ? in : vt) != out ? scale : 1.0, art);
    s_player->reportVideoEffects(!vt.isEmpty() ? double(vt.width()) / in.width() : 1.0, !vt.isEmpty() && interpolate);

    m_video->setLayer(m_hdrView ? (CAMetalLayer *)((__bridge NSView *)m_hdrView).layer : nil);
    const bool frame = m_video->pending() & MPV_RENDER_UPDATE_FRAME;
    if (m_discontinuity) {
        m_video->discontinuity();
        m_discontinuity = false;
    }
    if (!m_video->onProcessed)
        m_video->onProcessed = [self](int slot, bool between, qint64 at) {
            QMetaObject::invokeMethod(self.data(), [self, slot, between, at] {
                if (self)
                    self->showProcessed(slot, between, at);
            }, Qt::QueuedConnection);
        };
    m_video->setDisplay(m_dispSlot, m_dispPhase);
    m_video->prepare(in, out, frame, vt);
    QSGTexture *texture = m_video->shownTexture();
    if (!texture) {
        delete node;
        return nullptr;
    }
    if (!node) {
        node = new QSGSimpleTextureNode;
        node->setOwnsTexture(false);
        node->setFiltering(QSGTexture::Linear);
    }
    if (node->texture() != texture)
        node->setTexture(texture);
    node->setRect(boundingRect());
    node->markDirty(QSGNode::DirtyMaterial);
    return node;
}
