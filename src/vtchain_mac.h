// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - macOS: Apple's own video effects on mpv's pictures (VideoToolbox):
// super resolution (a neural network, for videos up to 720p) and smooth
// motion (a frame made between each two). Objective-C++ only.
#pragma once

#import <CoreVideo/CoreVideo.h>
#import <Metal/Metal.h>
#import <VideoToolbox/VideoToolbox.h>

#include <QSize>

#include <atomic>
#include <functional>
#include <memory>
#include <mutex>
#include <vector>

class VtChain
{
public:
    // `ready`: called (any thread) once the processors have started
    VtChain(id<MTLDevice> device, int slotCount, std::function<void()> ready);
    ~VtChain();

    // the factor Apple's super resolution can take a picture of `in` up by,
    // no further than `out` (1: none fits)
    static float superResolutionFor(const QSize &in, const QSize &out);
    static bool interpolationSupported();

    // what it is set up for (render thread): mpv's pictures of `in`, scaled
    // up by `scale` (1: not), with frames made between them or not
    void configure(const QSize &in, float scale, bool interpolate);
    bool configuredFor(const QSize &in, float scale, bool interpolate) const
    {
        return QSize(in.width() & ~1, in.height() & ~1) == m_in && scale == m_scale && interpolate == m_interpolate;
    }
    // the processors have started (their models loaded)
    bool ready() const { return m_started.load(); }
    // the size of the pictures it gives
    QSize outSize() const { return m_outSize; }
    // a jump (a seek, another file): no frame made across it
    void discontinuity() { m_prev = nullptr; }

    // (its own thread, waited for) mpv's picture `rgb` (BGRA, of `in`) into
    // `current` and, when interpolating, the frame between it and the last
    // into `between` (both BGRA, of outSize); `finish` adds to the last
    // command buffer (MetalFX). Returns whether `between` was made.
    bool process(id<MTLTexture> rgb, id<MTLTexture> current, id<MTLTexture> between, int slot,
                 const std::function<void(id<MTLCommandBuffer>, bool)> &finish);
    // once a frame (render thread): what an older setup left is let go once
    // no frame in flight uses it
    void tick();

private:
    struct Buffer
    {
        CVPixelBufferRef pb = nullptr;
        CVMetalTextureRef y = nullptr;
        CVMetalTextureRef uv = nullptr;
    };
    bool makeBuffers(NSDictionary *attributes, Buffer *ring);
    void freeBuffers();
    void toYuv(id<MTLCommandBuffer> cb, id<MTLTexture> rgb, const Buffer &yuv);
    void toRgb(id<MTLCommandBuffer> cb, const Buffer &yuv, id<MTLTexture> rgb);
    VTFrameProcessorFrame *frame(const Buffer &b, int64_t pts) const;

    id<MTLDevice> m_device;
    int m_slots;
    std::function<void()> m_onReady;
    id<MTLComputePipelineState> m_toYuv = nil;
    id<MTLComputePipelineState> m_toRgb = nil;
    CVMetalTextureCacheRef m_cache = nullptr;

    QSize m_in, m_outSize;
    float m_scale = 1;
    bool m_interpolate = false;
    std::mutex m_lock; // m_sr, m_fi: set by the thread that starts them
    VTFrameProcessor *m_sr = nil;
    VTFrameProcessor *m_fi = nil;
    struct Retired { Buffer buffers[3 * 4]; int framesLeft = 0; };
    std::vector<Retired> m_retired;
    std::atomic<bool> m_started{false};
    // (the processors start on another thread: a newer setup makes an older
    // one's start moot)
    std::shared_ptr<std::atomic<int>> m_generation = std::make_shared<std::atomic<int>>(0);

    static constexpr int kMaxSlots = 4;
    Buffer m_source[kMaxSlots];  // mpv's picture, as YUV
    Buffer m_scaled[kMaxSlots];  // after super resolution
    Buffer m_between[kMaxSlots]; // the frame made between
    const Buffer *m_prev = nullptr;
    id<MTLCommandQueue> m_queue = nil;
    int m_errors = 0;
    double m_spent = 0;
    int64_t m_pts = 0;
};
