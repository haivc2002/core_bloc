#include <flutter/runtime_effect.glsl>

// Two separable Gaussian passes, each reading the preceding pass on the GPU.
uniform vec2 uSize;
uniform vec2 uOrigin;
uniform vec2 uBounds;
uniform vec4 uTint;
uniform vec2 uAxis;
uniform vec2 uViewportSize;
uniform float uSigma;
uniform float uBlurStrength;
uniform sampler2D uBackdrop;

out vec4 fragColor;

vec4 samplePixel(vec2 position, vec2 inset) {
  // A fading route can have transparent texels on either side of its
  // painted surface. Sample only fully covered texels, even mid-slide.
  vec2 first = max(ceil(uOrigin), vec2(0.0)) + inset + 0.5;
  vec2 last = min(uSize - inset, uViewportSize + inset) - 0.5;
  last.x = min(last.x, floor(uOrigin.x + uBounds.x) + inset.x - 0.5);
  vec2 uv = clamp(position, min(first, last), last) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
#ifndef IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED
  uv.y = 1.0 - uv.y;
#endif
#endif
  return texture(uBackdrop, uv);
}

void main() {
  vec2 position = FlutterFragCoord().xy;
  bool vertical = uAxis.y > 0.5;
  // Impeller adds a one-pixel gutter around the first pass. Keep texture
  // coordinates for reads, but measure both Gaussian ramps in scene space.
  vec2 inset = vertical ? vec2(0.0) : vec2(1.0);
  vec2 local = (position - inset - uOrigin) / max(uBounds, vec2(0.0001));
  // The first pass keeps the horizontal halo. Only the final pass clips it.
  if (local.y < 0.0 || local.y >= 1.0 ||
      (!vertical && (local.x < 0.0 || local.x >= 1.0))) {
    fragColor = vec4(0.0);
    return;
  }

  float ramp = smoothstep(0.0, max(uBlurStrength, 0.0001), 1.0 - local.y);
  float sigma = uSigma * ramp;
  vec4 center = samplePixel(position, inset);
  vec3 sum = center.rgb;
  float total = vertical ? 1.0 : center.a;
  if (sigma > 0.15) {
    float weight = exp(-0.5 / (sigma * sigma));
    float ratioStep = weight * weight;
    float ratio = weight * ratioStep;
    // Pair adjacent device pixels using the sampler's bilinear interpolation.
    // Taper the last half-sigma so entering taps don't introduce visible bands.
    for (int i = 1; i <= 192; i += 2) {
      float d = float(i);
      if (d > 3.0 * sigma) break;
      float next = weight * ratio;
      float a = weight * (1.0 - smoothstep(2.5, 3.0, d / sigma));
      float b = next * (1.0 - smoothstep(2.5, 3.0, (d + 1.0) / sigma));
      float pair = a + b;
      vec2 offset = uAxis * (d + b / max(pair, 0.000001));
      vec4 taps = samplePixel(position - offset, inset) + samplePixel(position + offset, inset);
      sum += taps.rgb * pair;
      total += (vertical ? 2.0 : taps.a) * pair;
      ratio *= ratioStep;
      weight = next * ratio;
      ratio *= ratioStep;
    }
  }
  vec3 color = sum / max(total, 0.0001);
  if (!vertical) {
    float tint = 1.0 - smoothstep(0.0, 1.0, local.y);
    color = mix(color, uTint.rgb, 0.4 * uTint.a * tint);
  }
  fragColor = vec4(color, 1.0);
}
