// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS on a Mac: ArtCNN (C4F16), the network mpv runs as a compute shader on
// Windows and Linux, in Metal (mpv draws through OpenGL on a Mac, which has no
// compute shaders). It doubles mpv's picture: the network makes the luma at
// twice the size, the colour comes from the picture scaled smoothly.
#pragma once

#import <Metal/Metal.h>

#include <memory>

class ArtCnn
{
public:
    // nullptr: no Metal Performance Shaders here, or no weights
    static std::unique_ptr<ArtCnn> create(id<MTLDevice> device);
    ~ArtCnn();

    // `src` (BGRA8, SDR) into `dst`, twice its size (BGRA8, shader write).
    // Any thread, one at a time.
    bool encode(id<MTLCommandBuffer> cb, id<MTLTexture> src, id<MTLTexture> dst);

private:
    ArtCnn() = default;
    struct Impl;
    std::unique_ptr<Impl> d;
};
