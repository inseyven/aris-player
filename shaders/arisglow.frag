#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the room the music plays in — a dark ground with the colors of the
// cover glowing in it as soft lights (three, where the cover has them: its
// left, its top, its lower right), and the edges sinking into the ground
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // item size, px
    vec4 ground;      // the dark of the room
    vec4 c0;          // the lights without a cover
    vec4 c1;
    vec4 c2;
    float fromCover;  // 1: the lights take the cover's colors
};
layout(binding = 1) uniform sampler2D source;

vec3 light(vec2 p, vec2 at, float r, vec3 color, float amount)
{
    vec2 d = (p - at) / r;
    return color * amount * exp(-2.2 * dot(d, d));
}

void main()
{
    vec2 uv = qt_TexCoord0;
    // in units of the height, so the lights stay round
    float aspect = size.x / max(size.y, 1.0);
    vec2 p = vec2(uv.x * aspect, uv.y);

    vec3 k0 = mix(c0.rgb, texture(source, vec2(0.25, 0.55)).rgb, fromCover);
    vec3 k1 = mix(c1.rgb, texture(source, vec2(0.55, 0.22)).rgb, fromCover);
    vec3 k2 = mix(c2.rgb, texture(source, vec2(0.75, 0.80)).rgb, fromCover);
    // a cover's brightest colors would light the room too much
    k0 *= 0.62; k1 *= 0.55; k2 *= 0.58;

    vec3 g = ground.rgb;
    vec3 lit = g;
    lit += light(p, vec2(0.12 * aspect, 0.62), 0.62, k0 - g * 0.6, 0.95);
    lit += light(p, vec2(0.58 * aspect, 0.02), 0.46, k1 - g * 0.6, 0.85);
    lit += light(p, vec2(0.92 * aspect, 0.88), 0.55, k2 - g * 0.6, 0.9);

    // the edges sink
    vec2 e = uv - 0.5;
    lit *= 1.0 - 0.35 * smoothstep(0.25, 0.75, dot(e, e) * 2.0);

    fragColor = vec4(clamp(lit, 0.0, 1.0), 1.0) * qt_Opacity;
}
