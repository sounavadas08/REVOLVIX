#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec3 uTint;
uniform float uPhase;
uniform vec3 uSecondary;
uniform float uImmersive;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 p = (uv - 0.5) * vec2(uSize.x / uSize.y, 1.0);
  vec2 ripple = vec2(sin(p.y * 3.4 + uPhase), cos(p.x * 3.0 - uPhase));
  vec2 q = p + ripple * mix(0.068, 0.05, uImmersive);

  float upper = exp(-dot(q - vec2(-0.24, -0.35), q - vec2(-0.24, -0.35)) * mix(4.6, 2.1, uImmersive));
  float centerBloom = exp(-dot(q - vec2(0.0, -0.06), q - vec2(0.0, -0.06)) * 2.35);
  float lower = exp(-dot(q - vec2(0.55, 0.34), q - vec2(0.55, 0.34)) * mix(5.0, 2.8, uImmersive));

  float shear = q.y + 0.22 * sin(q.x * 3.8 - uPhase) + 0.12;
  float highlight = exp(-shear * shear * 94.0) * exp(-q.x * q.x * 1.7);
  float edgeVignette = clamp(1.0 - dot(p, p) * mix(0.18, 0.44, uImmersive), 0.25, 1.0);
  float grain = fract(sin(dot(FlutterFragCoord().xy, vec2(12.9898, 78.233))) * 43758.5453);

  vec3 base = mix(vec3(0.022, 0.027, 0.044), vec3(0.032, 0.030, 0.040), uImmersive);
  vec3 tintWash = uTint * (mix(0.15, 0.52, uImmersive) * upper + 0.26 * uImmersive * centerBloom + 0.022 * highlight);
  vec3 secondaryWash = uSecondary * mix(0.16, 0.34, uImmersive) * lower;
  vec3 color = (base + tintWash + secondaryWash) * edgeVignette + (grain - 0.5) * 0.008;
  fragColor = vec4(clamp(color, 0.0, 1.0), 1.0);
}
