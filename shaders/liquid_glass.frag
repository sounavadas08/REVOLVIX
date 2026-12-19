#include <flutter/runtime_effect.glsl>

// Impeller supplies the dimensions and texture of the filtered backdrop.
uniform vec2 uSize;
uniform float uRadius;
uniform float uDepth;
uniform float uDispersion;
uniform sampler2D uBackdrop;
out vec4 fragColor;

vec4 sampleAt(vec2 pixel) {
  vec2 uv = clamp(pixel, vec2(0.5), uSize - 0.5) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
  uv.y = 1.0 - uv.y;
#endif
  return texture(uBackdrop, uv);
}

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  vec2 halfSize = 0.5 * uSize;
  vec2 p = pixel - halfSize;
  float radius = min(uRadius, min(halfSize.x, halfSize.y));
  vec2 q = abs(p) - halfSize + radius;
  vec2 corner = max(q, vec2(0.0));
  float lengthOutside = length(corner);
  float inset = radius - lengthOutside - min(max(q.x, q.y), 0.0);
  float rim = 1.0 - smoothstep(0.0, max(1.0, min(radius, 1.65 * uDepth)), inset);
  vec2 normal = sign(p) * corner / max(lengthOutside, 0.001);

  // Curved edge with a flat centre. Snell's law for air to glass (n=1.5).
  float sinI = rim * 0.96;
  float sinT = sinI / 1.5;
  float bend = sinI * sqrt(1.0 - sinT*sinT) - sinT * sqrt(1.0 - sinI*sinI);
  vec2 shift = normal * bend * uDepth;
  vec2 source = pixel - shift;
  vec4 base = sampleAt(source);
  if (uDispersion > 0.0 && rim > 0.0) {
    base.r = sampleAt(source - shift * uDispersion).r;
    base.b = sampleAt(source + shift * uDispersion).b;
  }
  float shine = dot(normal, vec2(-0.6, -0.8));
  float glint = pow(abs(shine), 6.0) * rim * rim;
  base.rgb = mix(base.rgb, vec3(base.a), glint * (shine > 0.0 ? 0.22 : 0.11));
  fragColor = base;
}
