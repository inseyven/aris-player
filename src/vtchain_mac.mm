// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - macOS: Apple's own video effects on mpv's pictures (VideoToolbox)
//
// The processors take YUV (4:2:0, 8 bit): mpv's picture (BGRA) is turned into
// it and back by two small compute kernels, everything in the frame's own
// Metal command buffer, after mpv's picture and before Qt Quick draws it.
#include "vtchain_mac.h"

#include <QDebug>
#include <QElapsedTimer>
#include <QString>

namespace {
// BT.709, video range: what the processors read; the way back the same
const char *kKernels = R"(
#include <metal_stdlib>
using namespace metal;

kernel void toYuv(texture2d<float, access::read> rgb [[texture(0)]],
                  texture2d<float, access::write> y [[texture(1)]],
                  texture2d<float, access::write> uv [[texture(2)]],
                  uint2 gid [[thread_position_in_grid]])
{
    const uint2 size = uint2(y.get_width(), y.get_height());
    const uint2 base = gid * 2;
    if (base.x >= size.x || base.y >= size.y)
        return;
    const uint2 last = uint2(rgb.get_width() - 1, rgb.get_height() - 1);
    float3 sum = 0;
    for (uint dy = 0; dy < 2; ++dy)
        for (uint dx = 0; dx < 2; ++dx) {
            const uint2 p = base + uint2(dx, dy);
            const float3 c = rgb.read(min(p, last)).rgb;
            if (p.x < size.x && p.y < size.y)
                y.write(float4((16.0 + 219.0 * dot(c, float3(0.2126, 0.7152, 0.0722))) / 255.0, 0, 0, 1), p);
            sum += c;
        }
    const float3 c = sum * 0.25;
    const float luma = dot(c, float3(0.2126, 0.7152, 0.0722));
    const float cb = (c.b - luma) / 1.8556, cr = (c.r - luma) / 1.5748;
    uv.write(float4((128.0 + 224.0 * cb) / 255.0, (128.0 + 224.0 * cr) / 255.0, 0, 1), gid);
}

kernel void toRgb(texture2d<float, access::read> y [[texture(0)]],
                  texture2d<float, access::sample> uv [[texture(1)]],
                  texture2d<float, access::write> rgb [[texture(2)]],
                  uint2 gid [[thread_position_in_grid]])
{
    if (gid.x >= rgb.get_width() || gid.y >= rgb.get_height())
        return;
    constexpr sampler bilinear(coord::normalized, filter::linear, address::clamp_to_edge);
    const float2 at = (float2(gid) + 0.5) / float2(rgb.get_width(), rgb.get_height());
    const float luma = (y.read(gid).r * 255.0 - 16.0) / 219.0;
    const float2 c = (uv.sample(bilinear, at).rg * 255.0 - 128.0) / 224.0;
    const float3 out = float3(luma + 1.5748 * c.y, luma - 0.1873 * c.x - 0.4681 * c.y, luma + 1.8556 * c.x);
    rgb.write(float4(saturate(out), 1), gid);
}
)";

QSize evenSize(const QSize &s) { return QSize(s.width() & ~1, s.height() & ~1); }
}

VtChain::VtChain(id<MTLDevice> device, int slotCount, std::function<void()> ready)
    : m_device(device), m_slots(std::min(slotCount, int(kMaxSlots))), m_onReady(std::move(ready))
{
    NSError *error = nil;
    id<MTLLibrary> lib = [device newLibraryWithSource:@(kKernels) options:nil error:&error];
    if (!lib) {
        qWarning() << "video: the YUV kernels did not build:" << QString::fromNSString(error.localizedDescription);
        return;
    }
    m_toYuv = [device newComputePipelineStateWithFunction:[lib newFunctionWithName:@"toYuv"] error:&error];
    m_toRgb = [device newComputePipelineStateWithFunction:[lib newFunctionWithName:@"toRgb"] error:&error];
    CVMetalTextureCacheCreate(kCFAllocatorDefault, nullptr, device, nullptr, &m_cache);
}

VtChain::~VtChain()
{
    m_generation->fetch_add(1);
    {
        std::lock_guard<std::mutex> lock(m_lock);
        VTFrameProcessor *sr = m_sr, *fi = m_fi;
        m_sr = m_fi = nil;
        // (after what is in flight)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [sr endSession];
            [fi endSession];
        });
    }
    freeBuffers();
    for (Retired &r : m_retired)
        for (Buffer &b : r.buffers) {
            if (b.y) CFRelease(b.y);
            if (b.uv) CFRelease(b.uv);
            if (b.pb) CVPixelBufferRelease(b.pb);
        }
    if (m_cache)
        CFRelease(m_cache);
}

float VtChain::superResolutionFor(const QSize &in, const QSize &out)
{
    // (Apple's low-latency processors came with macOS 26: before it, nothing
    // else of this class is ever reached)
    if (@available(macOS 26.0, *)) {
        if (!VTLowLatencySuperResolutionScalerConfiguration.isSupported)
            return 1;
    } else {
        return 1;
    }
    const QSize s = evenSize(in);
    NSArray<NSNumber *> *factors = [VTLowLatencySuperResolutionScalerConfiguration supportedScaleFactorsForFrameWidth:s.width()
                                                                                                         frameHeight:s.height()];
    float best = 1;
    for (NSNumber *n in factors) {
        const float f = n.floatValue;
        // (no bigger than shown: what is beyond it would only be thrown away)
        if (f > best && s.width() * f <= out.width() * 1.02 && s.height() * f <= out.height() * 1.02)
            best = f;
    }
    return best;
}

bool VtChain::interpolationSupported()
{
    if (@available(macOS 26.0, *))
        return VTLowLatencyFrameInterpolationConfiguration.isSupported;
    return false;
}

bool VtChain::makeBuffers(NSDictionary *attributes, Buffer *ring)
{
    NSMutableDictionary *attrs = [attributes mutableCopy];
    attrs[(id)kCVPixelBufferMetalCompatibilityKey] = @YES;
    if (!attrs[(id)kCVPixelBufferIOSurfacePropertiesKey])
        attrs[(id)kCVPixelBufferIOSurfacePropertiesKey] = @{};
    CVPixelBufferPoolRef pool = nullptr;
    if (CVPixelBufferPoolCreate(kCFAllocatorDefault, nullptr, (__bridge CFDictionaryRef)attrs, &pool) != kCVReturnSuccess)
        return false;
    bool ok = true;
    for (int i = 0; i < m_slots && ok; ++i) {
        Buffer &b = ring[i];
        ok = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &b.pb) == kCVReturnSuccess;
        if (!ok)
            break;
        // (BT.709 said, so the processors read it as what it is)
        CVBufferSetAttachment(b.pb, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, kCVAttachmentMode_ShouldPropagate);
        CVBufferSetAttachment(b.pb, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2, kCVAttachmentMode_ShouldPropagate);
        CVBufferSetAttachment(b.pb, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, kCVAttachmentMode_ShouldPropagate);
        const size_t w = CVPixelBufferGetWidthOfPlane(b.pb, 0), h = CVPixelBufferGetHeightOfPlane(b.pb, 0);
        const size_t cw = CVPixelBufferGetWidthOfPlane(b.pb, 1), ch = CVPixelBufferGetHeightOfPlane(b.pb, 1);
        NSDictionary *usage = @{(id)kCVMetalTextureUsage: @(MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite)};
        ok = CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, m_cache, b.pb, (__bridge CFDictionaryRef)usage,
                                                       MTLPixelFormatR8Unorm, w, h, 0, &b.y) == kCVReturnSuccess
             && CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, m_cache, b.pb, (__bridge CFDictionaryRef)usage,
                                                          MTLPixelFormatRG8Unorm, cw, ch, 1, &b.uv) == kCVReturnSuccess;
    }
    CVPixelBufferPoolRelease(pool);
    return ok;
}

void VtChain::freeBuffers()
{
    Retired r;
    int n = 0;
    for (Buffer *ring : {m_source, m_scaled, m_between})
        for (int i = 0; i < kMaxSlots; ++i) {
            if (ring[i].pb && n < int(std::size(r.buffers)))
                r.buffers[n++] = ring[i];
            ring[i] = Buffer();
        }
    m_prev = nullptr;
    if (n) {
        r.framesLeft = m_slots + 2;
        m_retired.push_back(r);
    }
}

void VtChain::tick()
{
    for (auto it = m_retired.begin(); it != m_retired.end();) {
        if (--it->framesLeft > 0) {
            ++it;
            continue;
        }
        for (Buffer &b : it->buffers) {
            if (b.y) CFRelease(b.y);
            if (b.uv) CFRelease(b.uv);
            if (b.pb) CVPixelBufferRelease(b.pb);
        }
        it = m_retired.erase(it);
    }
}

void VtChain::configure(const QSize &in, float scale, bool interpolate)
{
    if (configuredFor(in, scale, interpolate))
        return;
    const int generation = m_generation->fetch_add(1) + 1;
    m_started = false;
    {
        std::lock_guard<std::mutex> lock(m_lock);
        VTFrameProcessor *sr = m_sr, *fi = m_fi;
        m_sr = m_fi = nil;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            [sr endSession];
            [fi endSession];
        });
    }
    freeBuffers();
    m_in = evenSize(in);
    m_scale = scale;
    m_interpolate = interpolate;
    m_outSize = m_in;
    if (!m_toYuv || !m_toRgb || !m_cache || m_in.isEmpty())
        return;

    VTLowLatencySuperResolutionScalerConfiguration *srConfig = nil;
    if (scale > 1) {
        srConfig = [[VTLowLatencySuperResolutionScalerConfiguration alloc] initWithFrameWidth:m_in.width()
                                                                                  frameHeight:m_in.height()
                                                                                  scaleFactor:scale];
        if (!srConfig || !makeBuffers(srConfig.sourcePixelBufferAttributes, m_source)
            || !makeBuffers(srConfig.destinationPixelBufferAttributes, m_scaled)) {
            qWarning() << "video: no super resolution for" << m_in << "×" << scale;
            m_scale = 1;
            srConfig = nil;
            freeBuffers();
        } else {
            m_outSize = QSize(int(CVPixelBufferGetWidth(m_scaled[0].pb)), int(CVPixelBufferGetHeight(m_scaled[0].pb)));
        }
    }
    VTLowLatencyFrameInterpolationConfiguration *fiConfig = nil;
    if (interpolate) {
        fiConfig = [[VTLowLatencyFrameInterpolationConfiguration alloc] initWithFrameWidth:m_outSize.width()
                                                                                frameHeight:m_outSize.height()
                                                                 numberOfInterpolatedFrames:1];
        const bool ok = fiConfig && makeBuffers(fiConfig.destinationPixelBufferAttributes, m_between)
                        && (srConfig || makeBuffers(fiConfig.sourcePixelBufferAttributes, m_source));
        if (!ok) {
            qWarning() << "video: no smooth motion for" << m_outSize;
            fiConfig = nil;
            m_interpolate = false;
        }
    }
    if (!srConfig && !fiConfig)
        return;

    // (starting them loads their models: longer than a frame, so elsewhere)
    auto generations = m_generation;
    VtChain *self = this;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        VTFrameProcessor *sr = nil, *fi = nil;
        NSError *error = nil;
        if (srConfig) {
            sr = [[VTFrameProcessor alloc] init];
            if (![sr startSessionWithConfiguration:srConfig error:&error] || error) {
                qWarning() << "video: super resolution did not start:" << QString::fromNSString(error.localizedDescription);
                sr = nil;
            }
        }
        if (fiConfig) {
            fi = [[VTFrameProcessor alloc] init];
            error = nil;
            if (![fi startSessionWithConfiguration:fiConfig error:&error] || error) {
                qWarning() << "video: smooth motion did not start:" << QString::fromNSString(error.localizedDescription);
                fi = nil;
            }
        }
        if (generations->load() != generation) {
            [sr endSession];
            [fi endSession];
            return;
        }
        {
            std::lock_guard<std::mutex> lock(self->m_lock);
            self->m_sr = sr;
            self->m_fi = fi;
        }
        // (one that failed: the chain as if without it would give other sizes;
        // left off until the setup changes)
        if ((srConfig && !sr) || (fiConfig && !fi))
            return;
        self->m_started = true;
        qInfo("video: Apple's processors ready (%s%s)", sr ? "super resolution " : "", fi ? "smooth motion" : "");
        if (self->m_onReady)
            self->m_onReady();
    });
}

// a processor's work, waited for (its completion handler; some of them have
// no synchronous call that works)
static bool runAndWait(VTFrameProcessor *processor, id<VTFrameProcessorParameters> params, NSError **error)
{
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block NSError *failed = nil;
    __block bool ok = false;
    [processor processWithParameters:params completionHandler:^(id<VTFrameProcessorParameters>, NSError *e) {
        failed = e;
        ok = e == nil;
        dispatch_semaphore_signal(done);
    }];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC)) != 0) {
        if (error)
            *error = [NSError errorWithDomain:@"ARIS" code:1 userInfo:@{NSLocalizedDescriptionKey: @"took longer than 100 ms"}];
        return false;
    }
    if (error)
        *error = failed;
    return ok;
}

VTFrameProcessorFrame *VtChain::frame(const Buffer &b, int64_t pts) const
{
    return [[VTFrameProcessorFrame alloc] initWithBuffer:b.pb presentationTimeStamp:CMTimeMake(pts, 1000)];
}

void VtChain::toYuv(id<MTLCommandBuffer> cb, id<MTLTexture> rgb, const Buffer &yuv)
{
    id<MTLTexture> y = CVMetalTextureGetTexture(yuv.y), uv = CVMetalTextureGetTexture(yuv.uv);
    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setComputePipelineState:m_toYuv];
    [enc setTexture:rgb atIndex:0];
    [enc setTexture:y atIndex:1];
    [enc setTexture:uv atIndex:2];
    [enc dispatchThreads:MTLSizeMake(uv.width, uv.height, 1) threadsPerThreadgroup:MTLSizeMake(16, 16, 1)];
    [enc endEncoding];
}

void VtChain::toRgb(id<MTLCommandBuffer> cb, const Buffer &yuv, id<MTLTexture> rgb)
{
    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setComputePipelineState:m_toRgb];
    [enc setTexture:CVMetalTextureGetTexture(yuv.y) atIndex:0];
    [enc setTexture:CVMetalTextureGetTexture(yuv.uv) atIndex:1];
    [enc setTexture:rgb atIndex:2];
    [enc dispatchThreads:MTLSizeMake(rgb.width, rgb.height, 1) threadsPerThreadgroup:MTLSizeMake(16, 16, 1)];
    [enc endEncoding];
}

bool VtChain::process(id<MTLTexture> rgb, id<MTLTexture> current, id<MTLTexture> between, int slot,
                      const std::function<void(id<MTLCommandBuffer>, bool)> &finish)
{
    tick();
    if (!m_started.load() || slot < 0 || slot >= m_slots)
        return false;
    VTFrameProcessor *sr, *fi;
    {
        std::lock_guard<std::mutex> lock(m_lock);
        sr = m_sr;
        fi = m_fi;
    }
    if (!m_queue)
        m_queue = [m_device newCommandQueue];
    const int64_t pts = ++m_pts * 40; // (as if 25 a second: only their order matters)
    QElapsedTimer clock;
    clock.start();
    const Buffer &source = m_source[slot];
    const Buffer *now = &source;
    // the processors read what is in memory when they run: the YUV picture
    // finished first, then they run (waited for), then the way back
    id<MTLCommandBuffer> first = [m_queue commandBuffer];
    toYuv(first, rgb, source);
    [first commit];
    [first waitUntilCompleted];
    NSError *error = nil;
    if (sr) {
        VTLowLatencySuperResolutionScalerParameters *p =
            [[VTLowLatencySuperResolutionScalerParameters alloc] initWithSourceFrame:frame(source, pts)
                                                                    destinationFrame:frame(m_scaled[slot], pts)];
        if (runAndWait(sr, p, &error))
            now = &m_scaled[slot];
        else if (m_errors++ < 3)
            qWarning() << "video: super resolution:" << QString::fromNSString(error.localizedDescription);
    }
    bool made = false;
    id<MTLCommandBuffer> last = [m_queue commandBuffer];
    if (fi && m_prev && between) {
        VTLowLatencyFrameInterpolationParameters *p =
            [[VTLowLatencyFrameInterpolationParameters alloc] initWithSourceFrame:frame(*now, pts)
                                                                    previousFrame:frame(*m_prev, pts - 40)
                                                               interpolationPhase:@[@0.5f]
                                                                destinationFrames:@[frame(m_between[slot], pts - 20)]];
        error = nil;
        if (p && runAndWait(fi, p, &error)) {
            toRgb(last, m_between[slot], between);
            made = true;
        } else if (m_errors++ < 3) {
            qWarning() << "video: smooth motion:" << (error ? QString::fromNSString(error.localizedDescription) : QStringLiteral("no parameters"));
        }
    }
    toRgb(last, *now, current);
    if (finish)
        finish(last, made);
    [last commit];
    [last waitUntilCompleted];
    m_prev = fi ? now : nullptr;

    // (diagnostics, ARIS_VIDEO_TIMING)
    static const bool timing = qEnvironmentVariableIsSet("ARIS_VIDEO_TIMING");
    m_spent += clock.nsecsElapsed() / 1e6;
    if (timing && m_pts % 120 == 0) {
        qInfo("video: Apple's effects take %.2f ms a picture (their own thread)%s", m_spent / 120,
              made ? ", a frame made between" : "");
        m_spent = 0;
    }
    return made;
}
