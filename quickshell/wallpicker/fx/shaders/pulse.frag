#version 440
// CyberArch FX // PULSE — Onda de choque EMP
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
    float env = smoothstep(0.0, 0.04, t) * smoothstep(1.0, 0.90, t);

    vec2 p = (uv - 0.5) * vec2(aspect, 1.0);
    float r = length(p);
    float maxR = length(vec2(aspect, 1.0)) * 0.5 + 0.10;
    float R = easeInOut(t) * maxR;
    float d = r - R;
    vec2 dir = r > 0.0001 ? p / r : vec2(0.0);

    // Refracción en el frente de onda
    float ring = exp(-d * d * 700.0);
    vec2 off = dir * ring * 0.028 * env / vec2(aspect, 1.0);
    float inside = step(r, R);

    vec3 col = mix(sOld(uv - off), sNew(uv + off), inside);
    // Aberración cromática sobre el anillo
    float rr = inside > 0.5 ? sNew(uv + off * 1.9).r : sOld(uv - off * 1.9).r;
    float bb = inside > 0.5 ? sNew(uv + off * 0.3).b : sOld(uv - off * 0.3).b;
    col.r = mix(col.r, rr, ring);
    col.b = mix(col.b, bb, ring);

    // Anillos de energía
    col += accent2.rgb * exp(-abs(d) * 160.0) * 1.2 * env;
    col += accent.rgb * exp(-abs(d) * 28.0) * 0.30 * env;
    col += vec3(1.0) * exp(-abs(d) * 700.0) * 0.7 * env;
    float d2 = r - R * 0.80;
    col += accent.rgb * exp(-abs(d2) * 220.0) * 0.55 * env * step(0.05, R);

    // Marcas radiales dentro del frente
    float ang = atan(p.y, p.x);
    float ticks = step(0.92, fract(ang * 36.0 / 6.2831853)) * step(-0.05, d) * step(d, 0.0) ;
    col = mix(col, accent2.rgb, ticks * 0.6 * env);

    // Destello inicial en el núcleo
    col += accent2.rgb * exp(-r * 10.0) * smoothstep(0.0, 0.03, t) * smoothstep(0.28, 0.0, t) * 0.9;

    fragColor = vec4(col, 1.0) * qt_Opacity;
}
