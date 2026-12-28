#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the corners around a rectangle with continuous ("squircle") corners, in one
// color, anti-aliased: laid over a native video window they round it
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;         // item size in pixels
    float radius;      // corner size in pixels
    float exponent;    // 2 = circle, ~4.6 = Apple-like squircle
    vec4 color;        // premultiplied
};

float shapeDistance(vec2 p)
{
    vec2 half_ = size * 0.5;
    vec2 q = abs(p - half_);
    float r = min(radius, min(half_.x, half_.y));
    vec2 c = q - (half_ - vec2(r));
    if (c.x <= 0.0 || c.y <= 0.0)
        return max(q.x - half_.x, q.y - half_.y);
    vec2 n = c / max(r, 0.0001);
    float f = pow(pow(max(n.x, 1e-5), exponent) + pow(max(n.y, 1e-5), exponent), 1.0 / exponent);
    return (f - 1.0) * r;
}

void main()
{
    float d = shapeDistance(qt_TexCoord0 * size);
    float inside = clamp(0.5 - d, 0.0, 1.0);
    fragColor = color * (1.0 - inside) * qt_Opacity;
}
