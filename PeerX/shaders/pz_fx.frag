#version 460 core
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uMode;
uniform float uMirror;
uniform sampler2D uImage;

out vec4 fragColor;

const float PI = 3.14159265;

vec4 pick(vec2 uv) {
  uv = clamp(uv, vec2(0.0), vec2(1.0));
  if (uMirror > 0.5) uv.x = 1.0 - uv.x;
  return texture(uImage, uv);
}

float luma(vec3 s) { return dot(s, vec3(0.299, 0.587, 0.114)); }

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

// How strong the edges are around uv (Sobel on brightness).
float edges(vec2 uv, vec2 px) {
  float tl = luma(pick(uv + px * vec2(-1.0, -1.0)).rgb);
  float t  = luma(pick(uv + px * vec2( 0.0, -1.0)).rgb);
  float tr = luma(pick(uv + px * vec2( 1.0, -1.0)).rgb);
  float l  = luma(pick(uv + px * vec2(-1.0,  0.0)).rgb);
  float rr = luma(pick(uv + px * vec2( 1.0,  0.0)).rgb);
  float bl = luma(pick(uv + px * vec2(-1.0,  1.0)).rgb);
  float b  = luma(pick(uv + px * vec2( 0.0,  1.0)).rgb);
  float br = luma(pick(uv + px * vec2( 1.0,  1.0)).rgb);
  float gx = -tl - 2.0 * l - bl + tr + 2.0 * rr + br;
  float gy = -tl - 2.0 * t - tr + bl + 2.0 * b + br;
  return length(vec2(gx, gy));
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 c = vec2(0.5);
  vec2 d = uv - c;
  float aspect = uSize.x / uSize.y;
  vec2 da = vec2(d.x * aspect, d.y);
  float r = length(da);
  vec4 col = vec4(0.0);
  int m = int(uMode + 0.5);
  // Flat ifs, not a chain of else-ifs: a long chain is too deep for SkSL.
  if (m == 1) {                       // pixels
    float n = 60.0;
    vec2 g = vec2(n * aspect, n);
    col = pick((floor(uv * g) + 0.5) / g);
  }
  if (m == 2) {                // kaleidoscope
    float a = atan(da.y, da.x);
    float seg = PI / 3.0;
    a = abs(mod(a, seg * 2.0) - seg);
    vec2 p = vec2(cos(a), sin(a)) * r;
    col = pick(c + vec2(p.x / aspect, p.y) * 1.1);
  }
  if (m == 3) {                // mirror
    vec2 p = uv;
    if (p.x > 0.5) p.x = 1.0 - p.x;
    col = pick(p);
  }
  if (m == 4) {                // big head
    float k = smoothstep(0.0, 0.55, r);
    col = pick(c + d * mix(0.55, 1.0, k));
  }
  if (m == 5) {                // swirl
    float ang = (0.6 - r) * 4.0;
    ang = max(ang, 0.0);
    float s = sin(ang), co = cos(ang);
    vec2 p = vec2(da.x * co - da.y * s, da.x * s + da.y * co);
    col = pick(c + vec2(p.x / aspect, p.y));
  }
  if (m == 6) {                // glitch
    float off = 0.012 + 0.01 * step(0.5, fract(uv.y * 14.0));
    col = vec4(pick(uv + vec2(off, 0.0)).r, pick(uv).g, pick(uv - vec2(off, 0.0)).b, 1.0);
  }
  if (m == 7) {                // heat
    vec3 s = pick(uv).rgb;
    float l = dot(s, vec3(0.299, 0.587, 0.114));
    vec3 a0 = vec3(0.05, 0.05, 0.45);
    vec3 a1 = vec3(0.6, 0.1, 0.7);
    vec3 a2 = vec3(0.95, 0.25, 0.2);
    vec3 a3 = vec3(1.0, 0.9, 0.3);
    vec3 t = l < 0.33 ? mix(a0, a1, l / 0.33) : (l < 0.66 ? mix(a1, a2, (l - 0.33) / 0.33) : mix(a2, a3, (l - 0.66) / 0.34));
    col = vec4(t, 1.0);
  }
  if (m == 8) {                // poster
    vec3 s = pick(uv).rgb;
    col = vec4(floor(s * 4.0 + 0.5) / 4.0, 1.0);
  }
  if (m == 9) {                // tiles
    col = pick(fract(uv * 2.0));
  }
  if (m == 10) {               // zoom in
    col = pick(c + d * 0.7);
  }
  if (m == 11) {               // wavy
    col = pick(uv + vec2(sin(uv.y * 24.0) * 0.012, 0.0));
  }
  if (m == 12) {               // fisheye
    float k = 1.0 + 0.9 * r * r;
    col = pick(c + d / k * 0.85);
  }
  if (m == 13) {               // bulge
    float k = smoothstep(0.0, 0.35, r);
    col = pick(c + d * mix(0.35, 1.0, k));
  }
  if (m == 14) {               // pinch
    float k = smoothstep(0.0, 0.45, r);
    col = pick(c + d * mix(1.9, 1.0, k));
  }
  if (m == 15) {               // stretch (tall)
    col = pick(vec2(uv.x, c.y + d.y * 0.6));
  }
  if (m == 16) {               // squeeze (wide)
    col = pick(vec2(c.x + d.x * 0.55, uv.y));
  }
  if (m == 17) {               // comic
    vec2 px = 1.5 / uSize;
    vec3 s = floor(pick(uv).rgb * 5.0 + 0.5) / 5.0;
    float e = smoothstep(0.25, 0.5, edges(uv, px));
    col = vec4(mix(s * 1.1, vec3(0.05), e), 1.0);
  }
  if (m == 18) {               // sketch
    vec2 px = 1.2 / uSize;
    float e = edges(uv, px);
    float v = 1.0 - smoothstep(0.08, 0.45, e);
    col = vec4(vec3(v * 0.95 + 0.04), 1.0);
  }
  if (m == 19) {               // neon edges
    vec2 px = 1.5 / uSize;
    float e = smoothstep(0.1, 0.5, edges(uv, px));
    vec3 hue = 0.5 + 0.5 * cos(6.2831 * (uv.y + uv.x * 0.5) + vec3(0.0, 2.1, 4.2));
    col = vec4(hue * e * 1.6, 1.0);
  }
  if (m == 20) {               // colour split
    vec2 off = d * 0.04 + vec2(0.006, 0.0);
    col = vec4(pick(uv + off).r, pick(uv).g, pick(uv - off).b, 1.0);
  }
  if (m == 21) {               // VHS
    float line = floor(uv.y * uSize.y / 3.0);
    float jitter = (hash(vec2(line, 1.0)) - 0.5) * 0.004;
    vec2 p = uv + vec2(jitter, 0.0);
    vec3 s = vec3(pick(p + vec2(0.004, 0.0)).r, pick(p).g, pick(p - vec2(0.004, 0.0)).b);
    s *= 0.88 + 0.12 * step(0.5, fract(uv.y * uSize.y / 4.0));
    s = mix(s, vec3(luma(s)), 0.2) + (hash(uv * uSize) - 0.5) * 0.06;
    col = vec4(s, 1.0);
  }
  if (m == 22) {               // halftone
    float n = 90.0;
    vec2 g = vec2(n * aspect, n);
    vec2 cell = floor(uv * g);
    vec2 centre = (cell + 0.5) / g;
    vec3 s = pick(centre).rgb;
    float rad = (1.0 - luma(s)) * 0.62;
    vec2 q = fract(uv * g) - 0.5;
    float dotIn = 1.0 - smoothstep(rad - 0.08, rad, length(q));
    col = vec4(mix(vec3(0.98, 0.97, 0.94), s * 0.75, dotIn), 1.0);
  }
  if (m == 23) {               // frosted glass
    vec2 j = vec2(hash(floor(uv * uSize / 3.0)), hash(floor(uv * uSize / 3.0) + 7.0)) - 0.5;
    col = pick(uv + j * 0.018);
    col.rgb = mix(col.rgb, vec3(0.92, 0.96, 1.0), 0.12);
  }
  if (m == 24) {               // infrared
    float l = luma(pick(uv).rgb);
    vec3 t = l < 0.5 ? mix(vec3(0.15, 0.0, 0.3), vec3(0.95, 0.2, 0.55), l * 2.0) : mix(vec3(0.95, 0.2, 0.55), vec3(1.0, 0.95, 0.85), (l - 0.5) * 2.0);
    col = vec4(t, 1.0);
  }
  if (m == 25) {               // prism
    vec3 a = pick(uv + vec2(0.03, 0.0)).rgb * vec3(1.0, 0.3, 0.3);
    vec3 b = pick(uv).rgb * vec3(0.3, 1.0, 0.3);
    vec3 e = pick(uv - vec2(0.03, 0.0)).rgb * vec3(0.3, 0.3, 1.0);
    col = vec4(min(a + b + e, vec3(1.0)), 1.0);
  }
  if (m <= 0 || m > 25) {
    col = pick(uv);
  }
  fragColor = col;
}
