#version 440
// SPDX-License-Identifier: LicenseRef-AGPL-3.0-only-OpenSSL
// qsb --qt6 -b -o Aurora.vert.qsb Aurora.vert
layout(location = 0) in vec4 qt_Vertex;
layout(location = 1) in vec2 qt_MultiTexCoord0;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float phase;
    float aspect;
    float pixel;
    float textEdge;
};

layout(location = 0) out vec2 uv;
layout(location = 1) out vec4 folds;
layout(location = 2) out vec4 lights;
layout(location = 3) out vec4 drift;

const float tau = 6.28318530718;

void main()
{
    uv = qt_MultiTexCoord0;
    gl_Position = qt_Matrix * qt_Vertex;
    float x = uv.x;
    float t = tau * phase;

    // Evaluate the travelling curves on columns of the mesh. All temporal
    // frequencies are integer harmonics so both position and slope loop.
    float slope = 0.96 - 0.67 * x;
    float crest = slope + 0.074 * sin(9.8*x + 0.52*sin(2.0*t))
                + 0.055 * sin(7.5*x - 2.0*t + 1.1)
                + 0.029 * sin(13.0*x - 3.0*t);
    float fan = 0.7 + 0.3 * cos(4.0*x + t);
    folds.x = crest;
    folds.y = crest + 0.042 + fan * (0.149 * sin(8.7*x - t + 0.11) - 0.034*cos(4.0*t-8.0*x));
    folds.z = slope + 0.163 * sin(6.6*x + 1.72 + 0.85*sin(t)) + 0.064 * cos(10.0*x-2.0*t);
    folds.w = slope + 0.065 - 0.129*cos(8.1*x - 0.7*cos(2.0*t)) + 0.062*sin(6.2*x-3.0*t);

    float caustic = 0.5 + 0.5 * cos(14.0*x - 3.0*t + 2.2*sin(4.4*x + t));
    lights.x = 0.65 + 0.35*caustic;
    lights.y = 0.59 + 0.41*cos(18.5*x - 4.0*t + 2.3);
    lights.z = 0.72 + 0.085*sin(t);
    lights.w = 0.44 + 0.082*cos(2.0*t + 0.5);
    drift = vec4(sin(t),cos(t),sin(2.0*t),cos(3.0*t));
}
