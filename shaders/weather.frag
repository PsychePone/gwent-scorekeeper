// Weather over a board row. uKind: 0 frost, 1 fog, 2 rain.
#version 460 core
#include <flutter/runtime_effect.glsl>

// Phones default to mediump, which turns the hash noise blocky.
precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uKind;
uniform sampler2D uNoise;

out vec4 fragColor;

// Randomness comes from a 256×256 texture of random values instead of
// arithmetic hashing: phone GPUs computed the hash with too little
// precision, which showed as square blocks in the fog.
float hash(vec2 p) {
  vec2 c = mod(floor(p), 256.0);
  return texture(uNoise, (c + 0.5) / 256.0).r;
}

float noise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
  float v = 0.0;
  float a = 0.5;
  for (int i = 0; i < 4; i++) {
    v += a * noise(p);
    p = p * 2.03 + vec2(17.1, 9.2);
    a *= 0.5;
  }
  return v;
}

// Distance to the nearest Voronoi cell edge, for ice crystal facets.
float voronoiEdge(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  float d1 = 8.0;
  float d2 = 8.0;
  for (int y = -1; y <= 1; y++) {
    for (int x = -1; x <= 1; x++) {
      vec2 g = vec2(float(x), float(y));
      vec2 o = vec2(hash(i + g), hash(i + g + 7.7));
      float d = length(g + o - f);
      if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
    }
  }
  return d2 - d1;
}

vec4 frost(vec2 q, float aspect) {
  // q: x in row heights, y in 0..1. Frost creeps in from the edges and
  // slowly breathes; the inside stays a cold haze.
  float t = uTime;
  float edge = min(min(q.y, 1.0 - q.y), min(q.x, aspect - q.x) * 0.6);
  vec2 warp = vec2(fbm(q * 1.7 + vec2(t * 0.02, 0.0)), fbm(q * 1.7 + vec2(3.1, t * 0.015))) - 0.5;
  float grow = fbm(q * 2.2 + warp * 1.5);
  float creep = 0.04 * sin(t * 0.35 + q.x * 0.8);
  float cover = smoothstep(0.22, 0.0, edge - grow * 0.24 + creep + 0.02);
  // Ice structure: domain-warped ridged noise gives branching, fern-like veins.
  vec2 w = q * 6.0 + warp * 4.0;
  float ridge = 1.0 - abs(fbm(w) * 2.0 - 1.0);
  ridge = pow(ridge, 6.0);
  float fine = 1.0 - abs(fbm(q * 18.0 + warp * 6.0) * 2.0 - 1.0);
  fine = pow(fine, 8.0);
  float ice = clamp(cover * (0.25 + ridge * 0.8 + fine * 0.45), 0.0, 1.0);
  // Cold haze drifting over the whole row.
  float haze = fbm(q * vec2(1.3, 2.0) + vec2(t * 0.05, t * 0.02)) * 0.22;
  // Soft twinkles.
  vec2 g = q * 20.0 + warp * 2.0;
  vec2 gi = floor(g);
  float tw = hash(gi);
  float gd = length(fract(g) - vec2(0.5));
  float glint = step(0.94, tw) * smoothstep(0.18, 0.0, gd) * cover * pow(0.5 + 0.5 * sin(t * 1.7 + tw * 60.0), 4.0);
  float a = clamp(0.12 + haze + ice * 0.72 + glint, 0.0, 1.0);
  vec3 col = mix(vec3(0.34, 0.54, 0.72), vec3(0.90, 0.96, 1.0), clamp(ice * 1.2 + glint + haze, 0.0, 1.0));
  return vec4(col * a, a);
}

vec4 fog(vec2 q, float aspect) {
  // Banks of fog rolling slowly along the row: a large, slowly churning
  // body (domain-warped noise evolving in time), finer wisps drifting a bit
  // faster, and more fog low in the row than at the top.
  float t = uTime;
  vec2 drift = vec2(t * 0.045, 0.0);
  vec2 w1 = vec2(fbm(q * 0.9 + vec2(0.0, t * 0.03)), fbm(q * 0.9 + vec2(5.2, -t * 0.025)));
  float body = fbm(q * vec2(0.7, 1.3) + w1 * 1.6 - drift);
  vec2 w2 = vec2(fbm(q * 2.2 - vec2(t * 0.05, 0.0)), fbm(q * 2.2 + vec2(1.7, t * 0.04)));
  float wisps = fbm(q * vec2(2.4, 3.6) + w2 * 1.2 - drift * 1.8);
  float d = smoothstep(0.30, 0.85, body * 0.75 + wisps * 0.4);
  d *= 0.65 + 0.35 * smoothstep(0.0, 1.0, q.y);
  float a = 0.12 + d * 0.62;
  vec3 col = mix(vec3(0.52, 0.55, 0.58), vec3(0.86, 0.88, 0.90), d);
  return vec4(col * a, a);
}

vec4 rain(vec2 q, float aspect) {
  float t = uTime;
  // Gusts: the slant sways slowly and differs along the row.
  float gust = 0.22 + 0.12 * sin(t * 0.4) + 0.08 * (fbm(vec2(q.x * 0.3, t * 0.2)) - 0.5);
  // Sheets of heavier rain sweeping through.
  float sheet = smoothstep(0.35, 0.75, fbm(vec2(q.x * 0.6 - t * 0.35, q.y * 0.8 - t * 0.5)));
  float streaks = 0.0;
  for (int l = 0; l < 4; l++) {
    float fl = float(l);
    float cols = 6.0 + fl * 5.0;
    vec2 p = vec2((q.x + q.y * gust) * cols, q.y);
    float colId = floor(p.x);
    // Every column falls at its own speed.
    float sp = 1.3 + fl * 0.45 + hash(vec2(colId, fl)) * 0.8;
    // Minus: the pattern moves towards larger y, i.e. down the screen.
    p.y = p.y * (1.2 + fl * 0.3) - t * sp + hash(vec2(colId, fl + 4.0)) * 10.0;
    vec2 id = vec2(colId, floor(p.y));
    // fy runs up from the bottom of the cell: the bright head leads, the
    // tail trails above it.
    vec2 f = vec2(fract(p.x), 1.0 - fract(p.y));
    float on = step(0.45 - sheet * 0.3, hash(id + fl * 13.0));
    float x = 0.2 + 0.6 * hash(id + 3.1 + fl);
    float len = 0.3 + 0.45 * hash(id + 9.4);
    float w = 0.05 + fl * 0.025;
    // Soft head, long fading tail: reads as motion blur.
    float d = smoothstep(w, 0.0, abs(f.x - x)) * smoothstep(0.0, 0.05, f.y) * pow(smoothstep(len, 0.0, f.y), 1.5);
    streaks += d * on * (0.8 - fl * 0.16);
  }
  // Splashes: small bright bursts scattered over the row.
  vec2 sc = q * vec2(3.0, 2.0);
  vec2 si = floor(sc);
  float ph = fract(t * (0.8 + hash(si) * 0.6) + hash(si + 2.0));
  vec2 sp2 = vec2(0.2 + 0.6 * hash(si + 5.0), 0.3 + 0.6 * hash(si + 7.0));
  float r = length((fract(sc) - sp2) * vec2(1.0, 2.2));
  float splash = smoothstep(0.03, 0.0, abs(r - ph * 0.22)) * (1.0 - ph) * 0.7;
  float mist = fbm(q * vec2(2.0, 3.0) + vec2(-t * 0.3, t * 0.6)) * 0.25 * (0.5 + sheet);
  float wet = smoothstep(0.7, 1.0, q.y) * 0.16;
  float s = clamp(streaks * (0.7 + sheet * 0.6) + splash, 0.0, 1.0);
  float alpha = clamp(0.26 + wet + mist * 0.6 + s * 0.5, 0.0, 1.0);
  vec3 base = vec3(0.10, 0.15, 0.22);
  vec3 outCol = mix(base, vec3(0.80, 0.88, 0.96), clamp(s * 1.3 + mist + wet, 0.0, 1.0));
  return vec4(outCol * alpha, alpha);
}

void main() {
  vec2 px = FlutterFragCoord().xy;
  float aspect = uSize.x / uSize.y;
  vec2 q = vec2(px.x / uSize.y, px.y / uSize.y);
  vec4 c;
  if (uKind < 0.5) {
    c = frost(q, aspect);
  } else if (uKind < 1.5) {
    c = fog(q, aspect);
  } else {
    c = rain(q, aspect);
  }
  fragColor = c;
}
