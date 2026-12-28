#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Leer: the light the pages are read under — a desk lamp, a candle, a
// window, blinds at sunset, leaves, the moon, rain on the glass. It falls on
// the page as light falls on paper (the page's colors multiplied by it), from
// the room: it stays where it is while the pages move under it. `level`: how
// much of it (0 none).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float mode;     // 0 none, 1 lamp, 2 candle, 3 window, 4 blinds, 5 leaves, 6 moon, 7 rain
    float time;     // seconds (0: still)
    float level;
    vec2 size;      // in pixels, for round shapes
};
layout(binding = 1) uniform sampler2D source;

float hash(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float noise(vec2 p)
{
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// how far from `c`, the long side counting as 1 (round, whatever the shape)
float away(vec2 uv, vec2 c)
{
    vec2 d = (uv - c) * size / max(size.x, size.y);
    return length(d);
}

vec3 light(vec2 uv)
{
    int m = int(mode + 0.5);
    if (m == 1) {          // a lamp at the top left: warm paper, corners in the dusk
        float d = away(uv, vec2(0.08, -0.05));
        return mix(vec3(1.0, 0.965, 0.89), vec3(0.72, 0.53, 0.34), smoothstep(0.15, 1.15, d));
    }
    if (m == 2) {          // a candle low at the right, its flame breathing
        // (slow and slight: a flame that breathes, not one that flickers)
        float f = 0.95 + 0.025 * sin(time * 1.3) + 0.012 * sin(time * 2.1 + 1.7) + 0.02 * (noise(vec2(time * 0.45, 0.0)) - 0.5);
        float d = away(uv, vec2(0.92, 1.02)) / f;
        return mix(vec3(1.0, 0.94, 0.82), vec3(0.6, 0.38, 0.22), smoothstep(0.1, 1.2, d)) * (0.96 + 0.04 * f);
    }
    if (m == 3) {          // morning through a window: its panes on the page, the bars' shadows across
        vec2 p = uv;
        p.x += 0.13 * (1.0 - p.y) + 0.004 * sin(time * 0.35);
        p.y += 0.08 * p.x;
        float inX = smoothstep(0.1, 0.16, p.x) * (1.0 - smoothstep(1.02, 1.1, p.x));
        float inY = smoothstep(0.05, 0.11, p.y) * (1.0 - smoothstep(0.72, 0.8, p.y));
        float barX = 1.0 - (smoothstep(0.53, 0.55, p.x) - smoothstep(0.59, 0.61, p.x));
        float barY = 1.0 - (smoothstep(0.39, 0.41, p.y) - smoothstep(0.445, 0.465, p.y));
        float pane = inX * inY * barX * barY;
        return mix(vec3(0.77, 0.81, 0.88), vec3(1.0, 0.985, 0.94), pane);
    }
    if (m == 4) {          // sunset between the blinds: warm bands, slanted
        float t = dot(uv * size / max(size.x, size.y), vec2(0.1, 0.995)) * 15.0;
        float band = smoothstep(0.2, 0.42, fract(t)) * (1.0 - smoothstep(0.78, 0.96, fract(t)));
        float sun = 1.0 - smoothstep(0.2, 1.3, away(uv, vec2(0.2, 0.3)));
        return mix(vec3(0.78, 0.56, 0.4), mix(vec3(1.0, 0.86, 0.68), vec3(1.0, 0.95, 0.86), sun), band);
    }
    if (m == 5) {          // under a tree: patches of sun drifting over a green shade
        vec2 p = uv * size / max(size.x, size.y) * 5.0;
        float n = noise(p + vec2(time * 0.07, time * 0.05)) * 0.6 + noise(p * 2.1 - vec2(time * 0.11, 0.0)) * 0.4;
        float sun = smoothstep(0.52, 0.66, n);
        return mix(vec3(0.76, 0.83, 0.7), vec3(1.0, 0.985, 0.9), sun);
    }
    if (m == 6) {          // the moon at the top right: cold, the room nearly dark
        float d = away(uv, vec2(0.95, -0.02));
        return mix(vec3(0.9, 0.93, 1.0), vec3(0.44, 0.5, 0.7), smoothstep(0.1, 1.2, d));
    }
    if (m == 7) {          // a grey day, drops running down the glass
        vec2 p = uv * size / 26.0;
        float col = floor(p.x);
        float speed = 0.6 + hash(vec2(col, 3.0)) * 0.9;
        float y = fract(p.y / 3.0 - time * speed * 0.35 + hash(vec2(col, 7.0)));
        float x = abs(fract(p.x) - 0.5);
        float drop = (1.0 - smoothstep(0.03, 0.09, x)) * smoothstep(0.0, 0.08, y) * (1.0 - smoothstep(0.08, 0.3, y))
                     * step(0.55, hash(vec2(col, floor(p.y / 3.0 - time * speed * 0.35))));
        return vec3(0.8, 0.83, 0.88) * (1.0 - 0.28 * drop);
    }
    return vec3(1.0);
}

void main()
{
    vec4 c = texture(source, qt_TexCoord0);
    vec3 lit = c.rgb * light(qt_TexCoord0);
    fragColor = vec4(mix(c.rgb, lit, clamp(level, 0.0, 1.0)), c.a) * qt_Opacity;
}
