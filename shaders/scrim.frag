#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A scrim over the video: a vertical fade, eased between its stops so it has
// no edge, and dithered so it has no bands. (An 8-bit fade over a bright
// picture shows every step of it — over HDR most of all.)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 shade;     // its color (alpha unused)
    vec4 stops;     // alpha at the top, at `stops.w`, and at the bottom
};

float hash(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

void main()
{
    float t = qt_TexCoord0.y;
    float mid = clamp(stops.w, 0.001, 1.0);
    float a;
    if (t <= mid)
        a = mix(stops.x, stops.y, smoothstep(0.0, 1.0, t / mid));
    else
        a = mix(stops.y, stops.z, smoothstep(0.0, 1.0, (t - mid) / max(1.0 - mid, 0.001)));
    a *= qt_Opacity;
    // a step of the 8 bits, at random (triangular), where there is any shade
    float n = (hash(gl_FragCoord.xy) + hash(gl_FragCoord.yx + vec2(17.17, 41.3)) - 1.0) / 255.0;
    a = clamp(a + n * smoothstep(0.0, 2.0 / 255.0, a), 0.0, 1.0);
    fragColor = vec4(shade.rgb * a, a);
}
