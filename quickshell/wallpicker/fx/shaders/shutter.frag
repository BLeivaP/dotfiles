#version 440
// CyberArch FX // SHUTTER — Persianas blindadas que cierran y vuelven a abrir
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

float hash(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}
vec3 sOld(vec2 uv) { return texture(oldTex, (clamp(uv, 0.0, 1.0) - 0.5) * oldScale + 0.5).rgb; }
vec3 sNew(vec2 uv) { return texture(newTex, (clamp(uv, 0.0, 1.0) - 0.5) * newScale + 0.5).rgb; }
float easeInOut(float x) { return x < 0.5 ? 4.0 * x * x * x : 1.0 - pow(-2.0 * x + 2.0, 3.0) / 2.0; }

void main() {
    vec2 uv = qt_TexCoord0;
    float t = clamp(progress, 0.0, 1.0);
    const float N = 12.0;

    bool closing = t < 0.5;
    float lt = closing ? t * 2.0 : (t - 0.5) * 2.0;

    float slat = floor(uv.y * N);
    float ly = fract(uv.y * N);
    float order = closing ? slat / (N - 1.0) : 1.0 - slat / (N - 1.0);
    float k = clamp((lt - order * 0.28) / 0.62, 0.0, 1.0);
    float c = closing ? easeInOut(k) : 1.0 - easeInOut(k);

    bool fromLeft = mod(slat, 2.0) < 0.5;
    float edgeX = fromLeft ? c : 1.0 - c;
    float covered = fromLeft ? step(uv.x, c) : step(1.0 - c, uv.x);
    covered *= step(0.0005, c);

    vec3 bg = closing ? sOld(uv) : sNew(uv);

    // Material de la lámina
    float bevel = smoothstep(0.0, 0.14, ly) * smoothstep(1.0, 0.86, ly);
    vec3 metal = barCol.rgb * 0.85 + vec3(0.03);
    metal *= 0.50 + 0.50 * bevel;
    metal += (hash(vec2(floor(uv.x * res.x / 3.0), slat)) - 0.5) * 0.035;
    metal += accent2.rgb * 0.20 * smoothstep(0.10, 0.0, ly);               // brillo superior
    metal = mix(metal, accent.rgb * 0.55, 0.55 * smoothstep(0.035, 0.0, abs(ly - 0.5))); // franja central

    // Marcas tácticas cerca del filo
    float dx = (fromLeft ? (c - uv.x) : (uv.x - (1.0 - c))) * aspect;
    float hazard = step(0.0, dx) * step(dx, 0.06) * step(0.5, fract((uv.x * aspect + ly / N) * 28.0));
    metal = mix(metal, accent.rgb * 0.8, 0.45 * hazard * step(0.22, ly) * step(ly, 0.78));

    // Pulso de bloqueo cuando todo queda cerrado
    float lock = exp(-pow((t - 0.5) / 0.06, 2.0));
    metal += accent2.rgb * lock * 0.45 * smoothstep(0.05, 0.0, abs(ly - 0.5));

    // Filo de corte en neón
    float dist = abs(uv.x - edgeX) * aspect;
    float moving = step(0.001, c) * step(c, 0.999);
    float glow = exp(-dist * 110.0) * moving;

    // Sombra proyectada sobre el fondo junto al filo
    bg *= 1.0 - 0.45 * exp(-dist * 35.0) * moving;

    vec3 col = mix(bg, metal, covered);
    col += accent2.rgb * glow * 1.3;
    col += vec3(1.0) * exp(-dist * 600.0) * moving * 0.6;

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
