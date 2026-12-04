// Optical refraction adapted from liquid_glass_easy.
// Copyright (c) 2025 Ahmed Gamil. MIT license.
// Sources: liquid_glass_common.glsl / liquid_glass_border.glsl.
// See ../third_party/liquid_glass_easy.LICENSE and THIRD_PARTY_NOTICES.md.
#ifndef CORE_LIQUID_GLASS_OPTICS
#define CORE_LIQUID_GLASS_OPTICS

vec2 opticalRefraction(vec2 normal, float depth, float width,
                       float refractiveIndex, float rayTravel) {
  float h = clamp(depth / max(width, 0.0001), 0.0, 1.0);
  float bulge = sqrt(max(1.0 - h * h, 0.0));
  vec3 surface = normalize(vec3(normal * bulge, h));
  vec3 ray = refract(vec3(0.0, 0.0, -1.0), surface,
                     1.0 / max(refractiveIndex, 1.0));
  // Keep the authored Snell model, easing only its inner envelope so the
  // sampled position and its derivatives meet the unchanged body smoothly.
  float t = 1.0 - h;
  float envelope = t * t * t * (t * (6.0 * t - 15.0) + 10.0);
  return ray.xy * rayTravel * envelope;
}

#endif
