#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the soft shadow of a rounded box (the box inset by `spread` inside
// the item; the shadow fades out over `spread` around it). With `cut`, the
// box itself is left clear, so the shadow can be drawn over anything below
// the box's edges (corner masks) without darkening the box.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;
    vec4 shade;       // color, alpha = strength
    float radius;
    float spread;
    float cut;        // 1: nothing under the box itself (drawn over what it holds)
    float lift;       // how far the shadow sits below the box, px
};

float box(vec2 p, vec2 halfSize, float r)
{
    vec2 q = abs(p) - (halfSize - vec2(r));
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main()
{
    vec2 p = qt_TexCoord0 * size - size * 0.5;
    vec2 halfSize = size * 0.5 - vec2(spread);
    float r = min(radius, min(halfSize.x, halfSize.y));
    float d = box(p, halfSize, r);
    float t = clamp(1.0 - (d + spread * 0.35) / (spread * 1.35), 0.0, 1.0);
    float a = shade.a * t * t * (3.0 - 2.0 * t);
    // the box casting it sits `lift` higher: cut it out
    if (cut > 0.5)
        a *= clamp(box(p + vec2(0.0, lift), halfSize, r) + 0.5, 0.0, 1.0);
    fragColor = vec4(shade.rgb * a, a) * qt_Opacity;
}
