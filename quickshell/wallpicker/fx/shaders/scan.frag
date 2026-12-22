#version 440
// CyberArch FX // SCAN — Barrido láser Kiroshi
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float aspect;
    float seed;
    vec2 res;
    vec2 oldScale;
    vec2 newScale;
    vec4 accent;
    vec4 accent2;
    vec4 barCol;
};
layout(binding = 1) uniform sampler2D oldTex;
layout(binding = 2) uniform sampler2D newTex;

vec3 sOld(vec2 uv) { return texture(oldTex, (clamp(uv, 0.0, 1.0) - 0.5) * oldScale + 0.5).rgb; }
vec3 sNew(vec2 uv) { return texture(newTex, (clamp(uv, 0.0, 1.0) - 0.5) * newScale + 0.5).rgb; }
float easeInOut(float x) { return x < 0.5 ? 4.0 * x * x * x : 1.0 - pow(-2.0 * x + 2.0, 3.0) / 2.0; }

void main() {
    vec2 uv = qt_TexCoord0;
    float t = clamp(progress, 0.0, 1.0);
    float env = smoothstep(0.0, 0.05, t) * smoothstep(1.0, 0.92, t);
    float beam = mix(-0.04, 1.04, easeInOut(t));
    float d = (uv.x - beam) * aspect;

    // Distorsión de calor junto al haz
    float wob = exp(-abs(d) * 25.0) * 0.010 * sin(uv.y * 140.0 + t * 45.0) * env;
    vec2 suv = uv + vec2(wob, 0.0);
    vec3 col = uv.x < beam ? sNew(suv) : sOld(suv);

    // Rejilla de telemetría por delante del haz
    float ahead = step(0.0, d) * exp(-d * 9.0);
    vec2 g = abs(fract(uv * res / 28.0) - 0.5);
    float gridLine = step(0.46, max(g.x, g.y));
    col = mix(col, accent.rgb, ahead * (0.16 + 0.42 * gridLine) * env);

    // Estela detrás del haz
    col += accent.rgb * step(d, 0.0) * exp(d * 14.0) * 0.25 * env;

    // Scanlines en la zona del haz
    col *= 1.0 - 0.25 * exp(-abs(d) * 8.0) * (0.5 + 0.5 * sin(uv.y * res.y * 3.14159265)) * env;

    // Núcleo del láser
    col += accent2.rgb * exp(-abs(d) * 240.0) * 1.4 * env;
    col += vec3(1.0) * exp(-abs(d) * 900.0) * env;

    // Marcas de mira que viajan con el haz
    float pip = 0.0;
    for (int i = 0; i < 5; i++) {
        float py = 0.14 + float(i) * 0.18 + sin(t * 12.0 + float(i)) * 0.015;
        pip += step(abs(uv.y - py), 1.5 / res.y) * step(abs(d), 0.018);
    }
    col = mix(col, accent2.rgb, clamp(pip, 0.0, 1.0) * env);

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
