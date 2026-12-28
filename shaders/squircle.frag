#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// rectangle with continuous (superellipse) corners, anti-aliased, with border,
// and the "liquid glass" light: a lit rim that gives the glass thickness (light
// from above) and that also catches the pointer as it comes near
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 color;        // premultiplied by the item below
    vec4 borderColor;
    vec2 size;         // item size in pixels
    float radius;      // corner size in pixels
    float exponent;    // 2 = circle, ~5 = Apple-like squircle
    float borderWidth; // pixels
    // glass (all zero: a flat shape)
    vec2 light;        // the pointer, in item pixels
    float lightRadius; // how far the pointer light reaches, pixels
    float glow;        // 0..1 strength of the pointer light
    float sheen;       // 0..1 strength of the fixed light on the rim
    float bevel;       // width of the lit rim, pixels
    vec4 rimColor;     // premultiplied color of the light
    float bloom;       // soft light of the pointer inside the shape
    float pad;         // clear pixels around the shape (a tilted one: its edge stays smooth)
};

// signed distance (in pixels, approximate) to the squircle-cornered rectangle
float shapeDistance(vec2 p)
{
    vec2 half_ = size * 0.5 - vec2(pad);
    vec2 q = abs(p - size * 0.5);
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
    vec2 p = qt_TexCoord0 * size;
    float d = shapeDistance(p);
    float inside = clamp(0.5 - d, 0.0, 1.0);
    if (inside <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }
    float innerEdge = clamp(0.5 - (d + borderWidth), 0.0, 1.0);
    vec4 col = mix(borderColor, color, borderWidth > 0.0 ? innerEdge : 1.0);

    if (sheen > 0.0 || glow > 0.0) {
        vec2 toLight = light - p;
        float dist = length(toLight);
        // the pointer's light ends at lightRadius (smooth, no long tail)
        float reach = clamp(1.0 - dist / max(lightRadius, 1.0), 0.0, 1.0);
        float near = glow * reach * reach * (3.0 - 2.0 * reach);
        // 1 on the outline, 0 at `bevel` pixels inside; where the pointer is
        // near, the lit band widens (the edge "bulges" toward it)
        float rim = clamp(1.0 + d / max(bevel, 0.5), 0.0, 1.0);
        float wide = clamp(1.0 + d / max(bevel * (1.0 + 1.5 * near), 0.5), 0.0, 1.0);
        float lit = 0.0;
        if (wide > 0.0) {
            rim *= rim;
            wide *= wide;
            // outward normal of the outline (the shape's gradient)
            vec2 n = vec2(shapeDistance(p + vec2(1.0, 0.0)) - shapeDistance(p - vec2(1.0, 0.0)),
                          shapeDistance(p + vec2(0.0, 1.0)) - shapeDistance(p - vec2(0.0, 1.0)));
            n = length(n) > 0.0001 ? normalize(n) : vec2(0.0, -1.0);
            // light from above: a bright top edge; the light passing through
            // the glass lights the opposite edge a little
            float key = max(dot(n, vec2(-0.41, -0.91)), 0.0);
            float through = max(dot(n, vec2(0.41, 0.91)), 0.0) * 0.4;
            lit += sheen * rim * (key + through);
            // the edge facing the pointer catches its light
            float facing = max(dot(n, toLight / max(dist, 0.001)), 0.0);
            lit += near * wide * (0.2 + 0.8 * facing) * 0.85;
        }
        // and the glass glows softly around it
        lit += near * bloom;
        col += rimColor * lit;
        col = min(col, vec4(1.0));
        col.rgb = min(col.rgb, vec3(col.a));
    }
    fragColor = col * inside * qt_Opacity;
}
