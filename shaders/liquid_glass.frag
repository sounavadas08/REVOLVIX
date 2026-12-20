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

float capsuleDist(vec2 p, vec2 halfSize, float radius) {
  vec2 q = abs(p) - halfSize + radius;
  return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

void main() {
  vec2 pixel = FlutterFragCoord().xy;
  vec2 halfSize = 0.5 * uSize;
  vec2 p = pixel - halfSize;
  float radius = min(uRadius, min(halfSize.x, halfSize.y));
  float dist = capsuleDist(p, halfSize, radius);
  float inset = max(-dist, 0.0);

  // Smooth finite-difference SDF normal avoids NaN along center axes and seams on diagonals.
  float eps = 0.75;
  vec2 grad = vec2(
    capsuleDist(p + vec2(eps, 0.0), halfSize, radius) -
      capsuleDist(p - vec2(eps, 0.0), halfSize, radius),
    capsuleDist(p + vec2(0.0, eps), halfSize, radius) -
      capsuleDist(p - vec2(0.0, eps), halfSize, radius)
  );
  float gradLen = length(grad);
  vec2 normal = gradLen > 0.0001 ? grad / gradLen : vec2(0.0, -1.0);

  float bezelWidth = max(1.0, min(radius * 1.1, 2.1 * uDepth));
  float rim = 1.0 - smoothstep(0.0, bezelWidth, inset);
  float innerDome = smoothstep(0.0, max(1.0, radius), inset);

  // Subtle convex dome magnification in the center plus Snell's law refraction on the rim (n = 1.5).
  float zoom = 1.0 - (0.042 * innerDome * clamp(uDepth / 12.0, 0.0, 1.4));
  vec2 magnified = halfSize + p * zoom;

  float sinI = pow(rim, 1.15) * 0.94;
  float sinT = sinI / 1.5;
  float bend = sinI * sqrt(1.0 - sinT * sinT) - sinT * sqrt(1.0 - sinI * sinI);
  vec2 shift = normal * bend * (uDepth * 1.25);
  vec2 source = magnified - shift;

  vec4 base = sampleAt(source);
  if (uDispersion > 0.0 && rim > 0.01) {
    vec2 chroma = shift * (uDispersion * (0.45 + 0.8 * rim));
    float r = sampleAt(source - chroma).r;
    float g = sampleAt(source - chroma * 0.12).g;
    float b = sampleAt(source + chroma).b;
    base.rgb = vec3(r, g, b);
  }

  // Soft opposing specular highlights + crisp edge sheen.
  float shine = dot(normal, normalize(vec2(-0.55, -0.84)));
  float topGlint = pow(max(shine, 0.0), 5.0) * rim * rim;
  float botGlint = pow(max(-shine, 0.0), 5.0) * rim * rim;
  float microEdge = smoothstep(2.0, 0.0, inset);
  base.rgb = mix(
    base.rgb,
    vec3(base.a),
    topGlint * 0.24 + botGlint * 0.12 + microEdge * 0.10
  );
  fragColor = base;
}
