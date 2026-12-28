#version 440
// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A strip's two ends, faded out: what goes on past the edge melts into the
// page instead of being cut. The widths are fractions of the strip's width
// (0 on a side: no fade, the strip begins or ends there).
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float leftFade;
    float rightFade;
};
layout(binding = 1) uniform sampler2D source;

void main()
{
    float x = qt_TexCoord0.x;
    float a = 1.0;
    if (leftFade > 0.0)
        a *= smoothstep(0.0, leftFade, x);
    if (rightFade > 0.0)
        a *= smoothstep(0.0, rightFade, 1.0 - x);
    fragColor = texture(source, qt_TexCoord0) * a * qt_Opacity;
}
