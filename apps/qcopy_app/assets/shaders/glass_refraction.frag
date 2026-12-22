// QCopy liquid-glass edge refraction (core.js makeMap rim mode, ported to a
// fragment shader that displaces AURORA sampling only — real content is
// never bent; 03-设计规范 §1 layer 3).
//
// The aurora is a static cached image, so warping = displaced lookups. The
// displacement math mirrors core.js: rounded-rect SDF, rim band [0, band],
// pow falloff, inside-taper, inward normal offset * depth.
#version 460 core

#include <flutter/runtime_effect.glsl>

uniform sampler2D aurora;
uniform vec2 elementSize;   // glass rect size in px (element-local space)
uniform vec2 elementOrigin; // glass rect origin within the aurora image (px)
uniform vec2 auroraSize;    // aurora image size in px
uniform float cornerRadius; // glass corner radius
uniform float depth;        // max bend (px)
uniform float band;         // rim band width (px)
uniform float fallPow;      // falloff exponent

out vec4 fragColor;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  vec2 q = abs(p) - b + vec2(r);
  return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - r;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 b = elementSize * 0.5;
  vec2 pc = p - b;
  float sdf = sdRoundedBox(pc, b, cornerRadius);

  float fx = 0.0;
  float fy = 0.0;
  if (sdf < 0.5) {
    float inside = clamp(0.5 - sdf, 0.0, 1.0);
    vec2 q = abs(pc) - (b - vec2(cornerRadius));
    vec2 n;
    if (q.x > 0.0 && q.y > 0.0) {
      vec2 cq = sign(pc) * max(q, vec2(0.0001));
      n = cq / max(length(cq), 0.0001);
    } else if (q.x > q.y) {
      n = vec2(sign(pc.x), 0.0);
    } else {
      n = vec2(0.0, sign(pc.y));
    }
    float amp = pow(clamp(1.0 + sdf / max(band, 1.0), 0.0, 1.0), fallPow);
    fx = -n.x * amp * inside;
    fy = -n.y * amp * inside;
  }

  vec2 src = elementOrigin + p + vec2(fx, fy) * depth;
  vec2 uv = clamp(src, vec2(0.5), auroraSize - vec2(0.5)) / auroraSize;
  fragColor = texture(aurora, uv);
}
