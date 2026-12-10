// A round brilliant-cut ruby seen from above, for the life gems.
// uLit: 1 = gem still held, 0 = lost (dark, empty glass).
#version 460 core
#include <flutter/runtime_effect.glsl>

// Phones default to mediump, which turns the hash noise blocky.
precision highp float;

uniform vec2 uSize;
uniform float uTime;
uniform float uLit;

out vec4 fragColor;

const float PI = 3.14159265;

float hash(float n) { return fract(sin(n) * 43758.5453); }

void main() {
  vec2 p = (FlutterFragCoord().xy / uSize) * 2.0 - 1.0;
  p.y = -p.y;
  float px = 2.0 / uSize.x;
  float r = length(p);
  float a = atan(p.y, p.x);
  const float N = 8.0;
  // Octagonal girdle.
  float sector = PI / N;
  float local = mod(a + sector, 2.0 * sector) - sector;
  float girdle = 0.92 * cos(sector) / cos(local);
  float edge = girdle - r;
  float inside = smoothstep(0.0, px * 1.5, edge);
  if (inside <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  // Facets: table, star facets and crown facets.
  float idx = floor((a + PI) / (2.0 * sector));
  float table = 0.46 * cos(sector) / cos(local);
  vec3 n;
  float id;
  float rr = r / girdle;
  if (r < table) {
    n = vec3(0.0, 0.0, 1.0);
    id = 0.0;
  } else {
    float mid = (idx + 0.5) * 2.0 * sector - PI;
    float side = sign(local);
    // Star facets near the table, kite/crown facets near the girdle.
    float star = step(rr, 0.72 - abs(local) / sector * 0.22);
    float tilt = mix(0.75, 0.45, star);
    float off = star > 0.5 ? 0.0 : side * sector * 0.5;
    n = normalize(vec3(cos(mid + off) * tilt, sin(mid + off) * tilt, 1.0));
    id = 1.0 + idx * 3.0 + star + (side > 0.0 ? 1.0 : 0.0);
  }
  // Facet edge lines.
  float lineT = smoothstep(px * 1.6, 0.0, abs(r - table));
  float lineS = smoothstep(px * 1.6, 0.0, abs(local) * r) * step(table, r);
  float lines = max(lineT, lineS);

  float t = uTime;
  vec3 L = normalize(vec3(cos(t * 0.6) * 0.6, sin(t * 0.6) * 0.4 + 0.4, 0.8));
  vec3 V = vec3(0.0, 0.0, 1.0);
  float diff = max(dot(n, L), 0.0);
  vec3 H = normalize(L + V);
  float spec = pow(max(dot(n, H), 0.0), 40.0);
  // Light bouncing inside: each facet flickers with its own phase.
  float inner = 0.5 + 0.5 * sin(t * 1.3 + hash(id) * 6.28);

  vec3 deep = vec3(0.35, 0.0, 0.04);
  vec3 ruby = vec3(0.86, 0.05, 0.16);
  vec3 pink = vec3(1.0, 0.55, 0.62);
  vec3 col = mix(deep, ruby, diff * 0.8 + inner * 0.35 * (1.0 - rr * 0.5));
  col += pink * spec * 0.9;
  // Glow from the centre.
  col += ruby * smoothstep(0.6, 0.0, r) * 0.25;
  col = mix(col, deep * 0.6, lines * 0.6);
  // A twinkle that flares now and then on the upper left.
  float tw = pow(max(sin(t * 0.9), 0.0), 24.0);
  vec2 sp = p - vec2(-0.3, 0.35);
  float star = (smoothstep(0.035, 0.0, abs(sp.x)) * smoothstep(0.5, 0.0, abs(sp.y)) +
                smoothstep(0.035, 0.0, abs(sp.y)) * smoothstep(0.5, 0.0, abs(sp.x))) * tw;
  col += vec3(1.0, 0.9, 0.92) * star;

  if (uLit < 0.5) {
    // Lost: smoky, empty glass.
    float g = dot(col, vec3(0.3, 0.59, 0.11));
    col = mix(vec3(0.10, 0.08, 0.07), vec3(0.32, 0.28, 0.26), g * 0.9) * (1.0 - lines * 0.4);
    col += vec3(0.5) * spec * 0.25;
  }
  // Gold rim around the girdle.
  float rim = smoothstep(px * 2.5, 0.0, edge) ;
  col = mix(col, vec3(0.83, 0.67, 0.32), rim * 0.9);
  float alpha = inside;
  fragColor = vec4(col * alpha, alpha);
}
