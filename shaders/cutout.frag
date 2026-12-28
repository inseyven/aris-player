#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// a card (an item rendered as a layer) cut to its round corners, with a hole
// of round corners cut out of it (Home's tile sits in it: what is behind the
// card shows around the tile), anti-aliased
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;         // item size in pixels
    float radius;      // the card's corners
    vec4 hole;         // the hole: x, y, width, height in pixels (0 wide: none)
    float holeRadius;  // its corners
};
layout(binding = 1) uniform sampler2D source;

// distance to a rectangle of round corners (negative inside)
float boxDistance(vec2 p, vec2 origin, vec2 extent, float r)
{
    vec2 half_ = extent * 0.5;
    vec2 q = abs(p - origin - half_) - half_ + vec2(r);
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main()
{
    vec2 p = qt_TexCoord0 * size;
    float card = clamp(0.5 - boxDistance(p, vec2(0.0), size, min(radius, min(size.x, size.y) * 0.5)), 0.0, 1.0);
    float cut = 0.0;
    if (hole.z > 0.0)
        cut = clamp(0.5 - boxDistance(p, hole.xy, hole.zw, min(holeRadius, min(hole.z, hole.w) * 0.5)), 0.0, 1.0);
    fragColor = texture(source, qt_TexCoord0) * card * (1.0 - cut) * qt_Opacity;
}
