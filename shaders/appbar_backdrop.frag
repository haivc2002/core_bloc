#include <flutter/runtime_effect.glsl>

// Two separable Gaussian passes, each reading the preceding pass on the GPU.
uniform vec2 uSize;
uniform vec2 uOrigin;
uniform vec2 uBounds;
uniform vec4 uTint;
uniform vec2 uAxis;
uniform float uPixelRatio;
uniform vec2 uViewportSize;
uniform float uSigma;
uniform float uBlurStrength;
uniform sampler2D uBackdrop;

out vec4 fragColor;

vec4 readTexel(vec2 texel) {
  vec2 uv = (clamp(texel, vec2(0.0), uSize - 1.0) + 0.5) / uSize;
#ifdef IMPELLER_TARGET_OPENGLES
#ifndef IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED
  uv.y = 1.0 - uv.y;
#endif
#endif
  return texture(uBackdrop, uv);
}

vec4 samplePixel(vec2 position) {
  // Runtime shader samplers can be nearest-neighbor. Interpolate explicitly
  // for fractional texel positions; integer-centered taps keep the fast path.
  vec2 p = clamp(position - 0.5, vec2(0.0), uSize - 1.0);
  vec2 base = floor(p);
  vec2 f = fract(p);
  if (f.x == 0.0 && f.y == 0.0) return readTexel(base);
  return mix(mix(readTexel(base), readTexel(base + vec2(1, 0)), f.x),
             mix(readTexel(base + vec2(0, 1)), readTexel(base + vec2(1, 1)), f.x), f.y);
}

void main() {
  vec2 position = FlutterFragCoord().xy;
  vec2 local = (position - uOrigin) / max(uBounds, vec2(0.0001));
  // A final native-resolution pass owns the silhouette. Gaussian passes keep
  // their source halo intact; no transparent pixels enter either convolution.
  if (uAxis.x == 0.0 && uAxis.y == 0.0) {
    float depth = uBounds.y - (position.y - uOrigin.y);
    float coverage = smoothstep(0.0, 3.0 * uPixelRatio, depth);
    if (local.x < 0.0 || local.x > 1.0 || local.y < 0.0 || local.y > 1.0) coverage = 0.0;
    vec4 resolved = samplePixel(position);
    if (uSigma <= 0.0) {
      float tintStrength = 1.0 - smoothstep(0.0, 1.0, clamp(local.y, 0.0, 1.0));
      vec3 clearColor = mix(resolved.rgb, uTint.rgb, 0.4 * uTint.a * tintStrength);
      fragColor = vec4(clearColor * coverage, coverage);
      return;
    }
    // The resampling pass can end in the snapshot's transparent gutter at
    // a viewport boundary. Extend a valid edge texel rather than turning
    // transparent padding into opaque black.
    if (resolved.a <= 0.0001) {
      vec2 inset = vec2(uPixelRatio + 0.5);
      vec2 edge = clamp(position, inset, max(inset, uViewportSize - inset));
      resolved = samplePixel(edge);
    }
    vec3 color = resolved.a > 0.0001 ? resolved.rgb / resolved.a : vec3(0.0);
    if (resolved.a <= 0.0001) coverage = 0.0;
    fragColor = vec4(color * coverage, coverage);
    return;
  }
  float y = clamp((position.y - uOrigin.y) / max(uBounds.y, 0.0001), 0.0, 1.0);
  float strength = 1.0 - smoothstep(0.0, 1.0, y);
  // Ramp through the configured bottom fraction, then hold maximum blur above it.
  // Tint keeps its independent, full-height gradient.
  float blurStrength = smoothstep(0.0, max(uBlurStrength, 0.0001), 1.0 - y);
  float sigma = clamp(uSigma, 0.0, 64.0) * blurStrength;
  vec4 center = samplePixel(position);
  bool original = uAxis.y > 0.5;
  vec3 sum = center.rgb;
  float total = original ? 1.0 : center.a;
  // Both passes operate at logical-pixel resolution (the native matrix filter
  // downsamples first). Pixel-spaced taps avoid sparse sampling artifacts.
  if (sigma > 0.15) {
    // Gaussian recurrence: one exp per fragment, not one per tap.
    float gaussian = exp(-0.5 / (sigma * sigma));
    float ratioStep = gaussian * gaussian;
    float ratio = gaussian * ratioStep;
    float weight = gaussian;
    for (int i = 1; i <= 192; i++) {
      float distance = float(i);
      if (distance > 3.0 * sigma) break;
      vec2 offset = uAxis * distance;
      // Fade the truncated tail continuously as taps enter/leave the kernel.
      float tapWeight = weight * (1.0 - smoothstep(2.5, 3.0, distance / sigma));
      vec4 a = samplePixel(position + offset);
      vec4 b = samplePixel(position - offset);
      sum += (a.rgb + b.rgb) * tapWeight;
      // The original backdrop's alpha is backend-dependent, so the first pass
      // owns opaque coverage. Its output has reliable alpha: later passes
      // exclude transparent snapshot gutters from the normalization weight.
      total += (original ? 2.0 : a.a + b.a) * tapWeight;
      weight *= ratio;
      ratio *= ratioStep;
    }
  }
  vec3 result = sum / max(total, 0.0001);
  if (uAxis.x > 0.5) {
    result = mix(result, uTint.rgb, 0.4 * uTint.a * strength);
  }
  // This replaces the scene inside the clip. Alpha must NOT follow strength:
  // doing that exposes the sharp original and creates a double-image effect.
  fragColor = vec4(result, 1.0);
}
