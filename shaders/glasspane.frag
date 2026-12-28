#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a pane of tinted glass (the window, the sheet, a small note) with a
// grid printed on it — a plain grid, a graph paper (a finer grid inside a
// bolder one) or dots — placed from the window's corner so the grids of the
// panes lying on each other line up. Rounded corners and a thin lit rim,
// everything anti-aliased; the lines are sharp on the screen's pixels.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // item size, px
    vec4 fill;        // the glass (not premultiplied)
    vec4 line;        // the grid's color; alpha: its bold lines
    vec2 origin;      // where this pane's corner lies in the window, px
    float pattern;    // 0 none, 1 grid, 2 graph, 3 dots, 4 notebook, 5 cross,
                      // 6 isometric dots, 7 honeycomb, 8 bias, 9 millimetre,
                      // 10.. the holidays' (sprites of the motif atlas
                      // scattered at random; 10: over cobwebs)
    float cell;       // the grid's step, px
    float radius;     // corner radius, px (0: square)
    vec4 rim;         // the lit rim inside the edge (alpha: its strength)
    float inset;      // the pane this far inside the item (a tilted one: its edges anti-aliased)
    vec4 margin;      // the notebook's margin line (not premultiplied)
};
// the holidays' grids: an atlas of 4x4 little drawings (white lines on
// transparency, some in colors of their own)
layout(binding = 1) uniform sampler2D motif;

float hash12(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

// the atlas' drawings scattered over a jittered grid of step s: in each
// step one (or none), at a place, a size, a turn and a side of its own —
// nothing repeats. Its color (premultiplied) in rgb, its coverage in a.
vec4 scatter(vec2 q, float s, float density, float seed)
{
    vec2 g = floor(q / s);
    vec4 acc = vec4(0.0);
    for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            vec2 id = g + vec2(float(i), float(j));
            float present = step(hash12(id + seed), density);
            vec2 center = (id + 0.2 + 0.6 * vec2(hash12(id * 1.7 + seed + 3.1), hash12(id * 2.3 + seed + 5.7))) * s;
            float size = s * mix(0.62, 1.08, hash12(id * 3.1 + seed + 1.3));
            float ang = (hash12(id * 4.7 + seed + 2.9) - 0.5) * 0.9;
            vec2 d = q - center;
            float cs = cos(ang), sn = sin(ang);
            vec2 r = vec2(cs * d.x + sn * d.y, -sn * d.x + cs * d.y) / size + 0.5;
            if (hash12(id * 5.3 + seed + 0.7) > 0.5)
                r.x = 1.0 - r.x;
            float inside = step(0.0, r.x) * step(r.x, 1.0) * step(0.0, r.y) * step(r.y, 1.0);
            float idx = floor(hash12(id * 6.1 + seed + 4.3) * 16.0);
            vec2 slot = vec2(((idx) - (4.0) * floor((idx) / (4.0))), floor(idx / 4.0));
            vec4 t = texture(motif, (slot + clamp(r, 0.02, 0.98)) / 4.0) * (present * inside);
            acc = t + acc * (1.0 - t.a);
        }
    }
    return acc;
}

float stroke(float d, float w);

// (mod() is written out below for the same reason as this one)
// the angle of d, -pi..pi (atan of two is not everywhere: Wine has none; off
// by less than 0.0003)
float angle(vec2 d)
{
    vec2 a = abs(d);
    float t = min(a.x, a.y) / max(max(a.x, a.y), 1e-6);
    float q = t * t;
    float r = ((-0.0464964749 * q + 0.15931422) * q - 0.327622764) * q * t + t;
    if (a.y > a.x)
        r = 1.57079637 - r;
    if (d.x < 0.0)
        r = 3.14159274 - r;
    return d.y < 0.0 ? -r : r;
}

// cobwebs spun all over: one (or none) in each big step s, its spokes and
// its sagging rings drawn here (w: the line, in screen pixels)
float webs(vec2 q, float s, float w)
{
    vec2 g = floor(q / s);
    float ink = 0.0;
    for (int j = -1; j <= 1; ++j) {
        for (int i = -1; i <= 1; ++i) {
            vec2 id = g + vec2(float(i), float(j));
            float present = step(hash12(id + 17.0), 0.72);
            vec2 center = (id + 0.15 + 0.7 * vec2(hash12(id * 1.9 + 21.0), hash12(id * 2.7 + 23.0))) * s;
            float R = s * mix(0.55, 0.95, hash12(id * 3.3 + 29.0));
            float n = floor(mix(7.0, 11.0, hash12(id * 4.1 + 31.0)));
            float rot = hash12(id * 5.9 + 37.0) * 6.2831853;
            float rings = floor(mix(4.0, 7.0, hash12(id * 6.7 + 41.0)));
            vec2 d = q - center;
            float r = length(d);
            float st = 6.2831853 / n;
            float th = angle(d) + rot;
            float delta = th - (floor(th / st) + 0.5) * st;           // from the middle between two spokes
            float spoke = stroke(r * sin(st * 0.5 - abs(delta)), w) * step(r, R);
            // a ring: straight between the spokes, sagging toward the middle
            float f = cos(delta) / cos(st * 0.5);
            float u = r * f * (1.0 + 0.14 * (1.0 - pow(2.0 * delta / st, 2.0)));
            float stepR = R / rings;
            float m = u - stepR * floor(u / stepR + 0.5);
            float ring = stroke(m / max(f, 0.2), w * 0.85) * step(stepR * 0.5, u) * step(u, R * 0.98);
            float fade = 1.0 - smoothstep(R * 0.8, R, r);
            ink = max(ink, max(spoke, ring) * fade * present);
        }
    }
    return ink;
}

// (a negative radius: a continuous corner: see squircle.frag)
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

// how much of this screen pixel (centered at m within a step c, in screen
// pixels) a line [0, w) at the start of each step covers
float cover(float m, float c, float w)
{
    float a = clamp(min(m + 0.5, w) - max(m - 0.5, 0.0), 0.0, 1.0);
    float b = clamp(min(m - c + 0.5, w) - max(m - c - 0.5, 0.0), 0.0, 1.0);
    return max(a, b);
}

float lines(vec2 q, float c, float w)
{
    vec2 m = q - c * floor(q / c);
    return max(cover(m.x, c, w), cover(m.y, c, w));
}

// a line w wide, anti-aliased, where d (screen pixels from its middle) is 0
float stroke(float d, float w)
{
    return clamp(w * 0.5 + 0.5 - abs(d), 0.0, 1.0);
}

// the distance (in cells) to the edges of a honeycomb of pointy hexagons
float honeycomb(vec2 q)
{
    const vec2 r = vec2(1.0, 1.7320508);
    vec2 h = r * 0.5;
    vec2 a = q - r * floor(q / r) - h;
    vec2 b = (q - h) - r * floor((q - h) / r) - h;
    vec2 g = dot(a, a) < dot(b, b) ? a : b;
    g = abs(g);
    float hex = max(dot(g, normalize(vec2(1.0, 1.7320508))), g.x);
    return 0.5 - hex;
}

void main()
{
    vec2 p = qt_TexCoord0 * size;
    // item px per screen pixel (the screen's scale)
    vec2 fw = max(fwidth(p), vec2(1e-4));
    float k = 1.0 / max(fw.x, fw.y);

    float outside = radius != 0.0 || inset > 0.0 ? roundedBox(p - size * 0.5, size * 0.5 - vec2(inset), radius < 0.0 ? min(-0.001, radius + inset) : max(0.0, radius - inset)) : -1e5;
    float inside = clamp(0.5 - outside * k, 0.0, 1.0);

    // the grid, in screen pixels from the window's corner
    vec2 q = (p + origin) * k;
    float c = max(2.0, cell * k);
    float w = max(1.0, floor(k + 0.25));
    float ink = 0.0;
    float marginInk = 0.0;
    float spriteInk = 0.0;
    vec3 spriteColor = vec3(1.0);
    float wrapAmount = 0.0;
    vec3 wrapColor = vec3(0.0);
    int kind = int(pattern + 0.5);
    if (kind == 1) {
        ink = lines(q, c, w) * line.a;
    } else if (kind == 2) {
        ink = max(lines(q, 4.0 * c, w) * line.a, lines(q, c, w) * line.a * 0.5);
    } else if (kind == 3) {
        float s = c * 0.75;
        vec2 m = q - s * floor(q / s) - vec2(s * 0.5);
        float r = 1.3 * k;
        ink = clamp(r + 0.5 - length(m), 0.0, 1.0) * line.a;
    } else if (kind == 4) {
        // ruled lines, and a double margin a little in from the left
        float rule = c * 0.92;
        float m = q.y - rule * floor(q.y / rule);
        ink = cover(m, rule, w) * line.a;
        float x = q.x - 1.5 * c;
        marginInk = max(stroke(x, w), stroke(x - 4.0 * k, w)) * margin.a;
    } else if (kind == 5) {
        // a small plus at every corner
        vec2 m = q - c * floor(q / c + 0.5);
        float arm = c * 0.2;
        float h = stroke(m.y, w * 1.3) * step(abs(m.x), arm);
        float v = stroke(m.x, w * 1.3) * step(abs(m.y), arm);
        ink = max(h, v) * line.a;
    } else if (kind == 6) {
        // dots on a triangle lattice
        float s = c * 1.1;
        vec2 cellSize = vec2(s, s * 1.7320508);
        vec2 a = q - cellSize * floor(q / cellSize) - cellSize * 0.5;
        vec2 o = q - cellSize * 0.5;
        vec2 b = o - cellSize * floor(o / cellSize) - cellSize * 0.5;
        float r = 1.3 * k;
        float d = min(length(a), length(b));
        ink = clamp(r + 0.5 - d, 0.0, 1.0) * line.a;
    } else if (kind == 7) {
        // a honeycomb
        float s = c * 0.85;
        float e = honeycomb(q / s) * s;
        ink = stroke(e, w) * line.a;
    } else if (kind == 8) {
        // a grid turned 45°
        float s = c * 0.92;
        float u = (q.x + q.y) * 0.70710678;
        float v = (q.x - q.y) * 0.70710678;
        float mu = u - s * floor(u / s + 0.5);
        float mv = v - s * floor(v / s + 0.5);
        ink = max(stroke(mu, w), stroke(mv, w)) * line.a;
    } else if (kind == 9) {
        // millimetre paper: fine lines, bolder every fifth
        float fine = c * 0.25;
        ink = max(lines(q, 5.0 * fine, w) * line.a, lines(q, fine, w) * line.a * 0.35);
    } else if (kind >= 10) {
        // the holiday's drawings, at random; Halloween's over cobwebs
        float web = 0.0;
        vec4 sp;
        if (kind == 10) {
            web = webs(q, c * 34.0, w);
            sp = scatter(q, c * 7.0, 0.3, 11.0);
        } else if (kind == 12 || kind == 13) {
            // Christmas: plenty of them, in gold
            sp = scatter(q, c * 4.0, 0.88, float(kind) * 7.0);
        } else {
            sp = scatter(q, c * 5.0, 0.62, float(kind) * 7.0);
        }
        if (kind == 13) {
            // a gift's wrapping: broad stripes of red and green, slanting,
            // a fine gold line between them
            float u = (q.x + q.y) * 0.70710678;
            float band = c * 3.2;
            float m = u - 2.0 * band * floor(u / (2.0 * band));
            vec3 stripe = m < band ? vec3(0.78, 0.22, 0.20) : vec3(0.16, 0.48, 0.30);
            float edge = max(stroke(m, w * 1.6), stroke(m - band, w * 1.6));
            stripe = mix(stripe, vec3(0.95, 0.77, 0.32), edge * 0.9);
            wrapAmount = clamp(0.3 + line.a * 0.15, 0.0, 0.42);
            wrapColor = stripe;
        }
        // a drawing in colors of its own keeps them (a little toned to the
        // grid's); a white one takes the grid's color
        vec3 own = sp.a > 0.0 ? sp.rgb / sp.a : vec3(1.0);
        float colored = clamp((max(own.r, max(own.g, own.b)) - min(own.r, min(own.g, own.b))) * 2.5, 0.0, 1.0);
        spriteColor = mix(line.rgb, mix(line.rgb, own, 0.85), colored);
        if (kind == 12 || kind == 13)
            spriteColor = mix(vec3(0.97, 0.80, 0.36), line.rgb, 0.15);   // gold
        // (drawings, not hairlines: they hold up more than a grid at night)
        spriteInk = clamp(sp.a * min(1.0, line.a * 2.4), 0.0, 1.0);
        ink = clamp(web * min(1.0, line.a * 2.0), 0.0, 1.0);
    }

    // the rim: a thin light line inside the edge, brighter along the top
    float rimAmount = 0.0;
    if (radius != 0.0 && rim.a > 0.0) {
        float band = clamp(1.0 - abs(outside * k + 1.0), 0.0, 1.0);
        float top = clamp(1.0 - p.y / max(1.0, 3.0 / k), 0.0, 1.0);
        rimAmount = band * rim.a + band * top * 0.35;
    }

    // the glass, the grid over it, the rim over both (premultiplied)
    vec4 color = vec4(mix(fill.rgb, wrapColor, wrapAmount) * fill.a, fill.a);
    color = vec4(line.rgb * ink, ink) + color * (1.0 - ink);
    color = vec4(spriteColor * spriteInk, spriteInk) + color * (1.0 - spriteInk);
    color = vec4(margin.rgb * marginInk, marginInk) + color * (1.0 - marginInk);
    float ra = clamp(rimAmount, 0.0, 1.0);
    color = vec4(rim.rgb * ra, ra) + color * (1.0 - ra);
    fragColor = color * inside * qt_Opacity;
}
