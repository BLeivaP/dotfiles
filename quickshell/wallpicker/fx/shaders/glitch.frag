#version 440
// CyberArch FX // GLITCH — Netrunner signal corruption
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
vec3 pick(vec2 uv, float n) { return mix(sOld(uv), sNew(uv), n); }

void main() {
    vec2 uv = qt_TexCoord0;
    float t = clamp(progress, 0.0, 1.0);
    float burst = pow(sin(3.14159265 * t), 1.5);
    float tick = floor(t * 24.0);

    // Bandas horizontales cuyo tamaño cambia en cada "frame" digital
    float bands = mix(9.0, 44.0, hash(vec2(tick, seed)));
    float band = floor(uv.y * bands);
    float r1 = hash(vec2(band, tick + seed * 7.0));
    float r2 = hash(vec2(band + 31.0, tick * 1.7 + 3.0));
    float activeBand = step(1.0 - 0.72 * burst, r1);
    float shift = (r2 - 0.5) * 0.20 * burst * activeBand;

    // Bloques corruptos
    vec2 grid = vec2(28.0, 28.0 / max(aspect, 0.1));
    vec2 blk = floor(uv * grid);
    float rb = hash(blk + vec2(tick * 3.1, seed));
    float blockHit = step(1.0 - 0.09 * burst, rb);

    vec2 guv = uv + vec2(shift + blockHit * (hash(blk + 9.0) - 0.5) * 0.07, 0.0);

    // Disolución por bandas: viejo -> nuevo entre 0.30 y 0.72
    float newBand = step(hash(vec2(band, 77.0 + floor(tick * 0.5))), smoothstep(0.30, 0.72, t));

    // Separación cromática
    float split = 0.006 * burst + 0.018 * burst * activeBand * r2;
    vec3 col;
    col.r = pick(guv + vec2(split, 0.0), newBand).r;
    col.g = pick(guv, newBand).g;
    col.b = pick(guv - vec2(split, 0.0), newBand).b;

    // Tinte de acento en bandas desplazadas
    col = mix(col, accent.rgb, 0.22 * burst * activeBand * step(0.6, r2));

    // Bordes de neón en el filo de las bandas
    float edge = activeBand * step(fract(uv.y * bands), 0.07) * step(0.5, r1);
    col = mix(col, accent2.rgb, 0.75 * burst * edge);

    // Bloques de datos corruptos
    col = mix(col, accent2.rgb * (0.35 + 0.65 * hash(blk + tick)), 0.7 * blockHit);

    // Scanlines CRT + grano
    float sl = 0.5 + 0.5 * sin(uv.y * res.y * 3.14159265);
    col *= 1.0 - 0.24 * burst * sl;
    col += (hash(uv * res + tick) - 0.5) * 0.10 * burst;

    // Viñeta del color de barra
    col = mix(col, barCol.rgb, 0.22 * burst * smoothstep(0.25, 0.8, length(uv - 0.5)));

    // Destello de sincronización en el cambio
    col += accent2.rgb * 0.32 * exp(-pow((t - 0.5) / 0.045, 2.0));

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
