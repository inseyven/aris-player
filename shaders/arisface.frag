#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a printed face (a card, a tab, a tile, a note), like a polymer bank
// note: its color with a fine guilloche print, rounded corners, and windows
// cut through it (where whatever lies below shows), each framed by printed
// rings. Everything anti-aliased, in pixels.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // item size, px
    vec4 face;        // the face's color
    vec4 ink;         // the print's color (frames, guilloche)
    float radius;     // corner radius, px
    float shape;      // windows: 0 none, 1 ellipse, 2 lens, 3 circles
    vec4 a;           // ellipse: center, radii | lens: both centers | circles: first two centers
    vec4 b;           // lens: x = radius | circles: third center, radius, count
    vec4 guil;        // guilloche rings: center (px), spacing (px), strength
    vec4 guil2;       // a second set (for the moiré)
    vec2 fade;        // the guilloche fades in from x = fade.x to fade.y (fractions)
    float frame;      // printed rings around the windows: 0, 1 or 2
    float unit;       // 1 dp in px (line widths)
    vec4 grain;       // the paper: x how much, y 1 cotton, 2 washi; z inset (px)
};

// (a negative radius: a continuous corner, ARIS 2.0's; see squircle.frag)
float roundedBox(vec2 p, vec2 halfSize, float r)
{
    float s = min(abs(r), min(halfSize.x, halfSize.y));
    vec2 q = abs(p) - (halfSize - vec2(s));
    if (r < 0.0) {
        if (q.x <= 0.0 || q.y <= 0.0)
            return max(q.x, q.y) - s;
        vec2 n = q / max(s, 0.0001);
        return (pow(pow(max(n.x, 1e-5), 4.6) + pow(max(n.y, 1e-5), 4.6), 1.0 / 4.6) - 1.0) * s;
    }
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - s;
}

// signed distance to the windows (negative inside one)
float windows(vec2 p)
{
    if (shape < 0.5)
        return 1e5;
    if (shape < 1.5) {
        vec2 q = p - a.xy;
        vec2 r = max(a.zw, vec2(0.5));
        float k0 = length(q / r);
        float k1 = length(q / (r * r));
        return k0 * (k0 - 1.0) / max(k1, 1e-4);
    }
    if (shape < 2.5)
        return max(length(p - a.xy) - b.x, length(p - a.zw) - b.x);
    float d = length(p - a.xy) - b.z;
    if (b.w > 1.5)
        d = min(d, length(p - a.zw) - b.z);
    if (b.w > 2.5)
        d = min(d, length(p - b.xy) - b.z);
    return d;
}

float hash(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float valueNoise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = p - i;
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
               mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// the paper's texture, around 0: cotton (a fine tooth) or washi (fibers
// running along the sheet)
float paper(vec2 p, float k)
{
    if (grain.y < 1.5) {
        float tooth = hash(floor(p * k)) - 0.5;
        float cloud = valueNoise(p * 0.6) - 0.5;
        return tooth * 0.8 + cloud * 0.3;
    }
    float fibers = valueNoise(vec2(p.x * 0.015, p.y * 0.6)) * 0.6 + valueNoise(vec2(p.x * 0.04, p.y * 1.4)) * 0.4 - 0.5;
    float tooth = hash(floor(p * k)) - 0.5;
    return fibers * 1.3 + tooth * 0.35;
}

float line(float d, float at, float width)
{
    return clamp(width * 0.5 + 0.5 - abs(d - at), 0.0, 1.0);
}

float rings(vec2 p, vec4 g)
{
    if (g.w <= 0.0 || g.z <= 0.0)
        return 0.0;
    // (mod() written out: HLSL gets overloads of it that some compilers
    // cannot choose between)
    float l = length(p - g.xy);
    float m = l - g.z * floor(l / g.z);
    float d = min(m, g.z - m);
    return clamp(0.5 * unit + 0.5 - d, 0.0, 1.0) * g.w;
}

void main()
{
    vec2 p = qt_TexCoord0 * size;
    vec2 fw = max(fwidth(p), vec2(1e-4));
    float k = 1.0 / max(fw.x, fw.y);
    // (a tilted face is drawn a pixel inside its quad: its edges anti-aliased)
    float outside = roundedBox(p - size * 0.5, size * 0.5 - vec2(grain.z), radius < 0.0 ? min(-0.001, radius + grain.z) : max(0.0, radius - grain.z));
    float cover = clamp(0.5 - outside, 0.0, 1.0);
    float w = windows(p);
    float solid = cover * clamp(w + 0.5, 0.0, 1.0);

    // the print
    float fadeIn = smoothstep(fade.x, fade.y, p.x / size.x);
    float printAmount = max(rings(p, guil), rings(p, guil2)) * fadeIn;
    if (frame > 0.5)
        printAmount = max(printAmount, line(w, 7.0 * unit, 1.4 * unit) * 0.5);
    if (frame > 1.5)
        printAmount = max(printAmount, line(w, 16.0 * unit, 1.0 * unit) * 0.22);
    printAmount *= ink.a;

    vec3 color = mix(face.rgb, ink.rgb, printAmount);
    if (grain.x > 0.0)
        color *= 1.0 + grain.x * paper(p, k) * 2.0;
    float alpha = solid * face.a;
    fragColor = vec4(color * alpha, alpha) * qt_Opacity;
}
