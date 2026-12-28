#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the equalizer's response: a smooth line through the ten bands, filled to
// the 0 dB line (the static Qt of Windows has no Canvas or Shapes)
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;        // pixels
    vec4 gainsA;      // dB, bands 0-3
    vec4 gainsB;      // bands 4-7
    vec2 gainsC;      // bands 8-9
    float knob;       // the knob's size: the line goes through its centers
    float lineWidth;  // pixels
    vec4 lineColor;   // premultiplied
    vec4 fillColor;   // premultiplied
    vec4 zeroColor;   // premultiplied, the 0 dB line
};

float gainAt(float i)
{
    float r = 0.0;
    r += gainsA.x * (1.0 - step(0.5, abs(i - 0.0)));
    r += gainsA.y * (1.0 - step(0.5, abs(i - 1.0)));
    r += gainsA.z * (1.0 - step(0.5, abs(i - 2.0)));
    r += gainsA.w * (1.0 - step(0.5, abs(i - 3.0)));
    r += gainsB.x * (1.0 - step(0.5, abs(i - 4.0)));
    r += gainsB.y * (1.0 - step(0.5, abs(i - 5.0)));
    r += gainsB.z * (1.0 - step(0.5, abs(i - 6.0)));
    r += gainsB.w * (1.0 - step(0.5, abs(i - 7.0)));
    r += gainsC.x * (1.0 - step(0.5, abs(i - 8.0)));
    r += gainsC.y * (1.0 - step(0.5, abs(i - 9.0)));
    return r;
}

float yOf(float gain)
{
    return knob * 0.5 + (1.0 - (gain + 12.0) / 24.0) * (size.y - knob);
}

void main()
{
    vec2 p = qt_TexCoord0 * size;
    float stepX = size.x / 10.0;
    // position in band units: band i is centered at i
    float u = p.x / stepX - 0.5;
    float k = clamp(floor(u), 0.0, 8.0);
    float t = clamp(u - k, 0.0, 1.0);
    float y0 = yOf(gainAt(max(k - 1.0, 0.0)));
    float y1 = yOf(gainAt(k));
    float y2 = yOf(gainAt(k + 1.0));
    float y3 = yOf(gainAt(min(k + 2.0, 9.0)));
    // Catmull-Rom through the four points (flat beyond the ends)
    float t2 = t * t, t3 = t2 * t;
    float y = 0.5 * (2.0 * y1 + (-y0 + y2) * t + (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * t2
                     + (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * t3);
    float dy = 0.5 * ((-y0 + y2) + 2.0 * (2.0 * y0 - 5.0 * y1 + 4.0 * y2 - y3) * t
                      + 3.0 * (-y0 + 3.0 * y1 - 3.0 * y2 + y3) * t2) / stepX;
    if (u < 0.0 || u > 9.0) {
        y = u < 0.0 ? yOf(gainAt(0.0)) : yOf(gainAt(9.0));
        dy = 0.0;
    }
    float zero = yOf(0.0);
    // distance to the line, corrected for its slope
    float d = abs(p.y - y) / sqrt(1.0 + dy * dy);
    float line = clamp(lineWidth * 0.5 + 0.5 - d, 0.0, 1.0);
    float under = step(min(y, zero), p.y) * step(p.y, max(y, zero));
    float zeroLine = clamp(1.0 - abs(p.y - zero), 0.0, 1.0);
    vec4 c = fillColor * under;
    c = zeroColor * zeroLine + c * (1.0 - zeroColor.a * zeroLine);
    c = lineColor * line + c * (1.0 - lineColor.a * line);
    fragColor = c * qt_Opacity;
}
