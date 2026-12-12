#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform vec3 uTint;
uniform float uPhase;

out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec2 p = (uv - 0.5) * vec2(uSize.x / uSize.y, 1.0);
  vec2 ripple = vec2(sin(p.y * 3.6 + uPhase), cos(p.x * 3.2 - uPhase));
  vec2 q = p + ripple * 0.072;
  float upper = exp(-dot(q - vec2(-0.27, -0.37), q - vec2(-0.27, -0.37)) * 4.6);
  float lower = exp(-dot(q - vec2(0.60, 0.31), q - vec2(0.60, 0.31)) * 5.1);
  float shear = q.y + 0.22 * sin(q.x * 3.8 - uPhase) + 0.12;
  float highlight = exp(-shear * shear * 94.0) * exp(-q.x * q.x * 1.7);
  float grain = fract(sin(dot(FlutterFragCoord().xy, vec2(12.9898, 78.233))) * 43758.5453);
  vec3 color = vec3(0.032, 0.043, 0.072)
    + uTint * (0.19 * upper + 0.025 * highlight)
    + vec3(0.055, 0.26, 0.28) * 0.22 * lower
    + (grain - 0.5) * 0.009;
  fragColor = vec4(color, 1.0);
}
