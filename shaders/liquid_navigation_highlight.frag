#include <flutter/runtime_effect.glsl>
// Optical refraction adapted from liquid_glass_easy.
// Copyright (c) 2025 Ahmed Gamil. MIT license.
// Sources: liquid_glass_common.glsl / liquid_glass_border.glsl.
// See ../third_party/liquid_glass_easy.LICENSE and THIRD_PARTY_NOTICES.md.
// Independent menu highlight. Optical surface adapted from liquid_glass_easy (Ahmed Gamil, MIT).
// See THIRD_PARTY_NOTICES.md and third_party/liquid_glass_easy.LICENSE.

// The engine supplies the first vec2 and sampler for ImageFilter.shader.
uniform vec2 uSize;
uniform vec4 uCorners;
uniform vec2 uEdgeWidths;
uniform float uEdgeZoom;
uniform float uDispersion;
uniform vec4 uTint;
uniform float uRim;
uniform float uPixel;
uniform vec2 uPanelOrigin;
uniform vec2 uPanelSize;
uniform vec2 uPanelScale;
uniform float uImageScale;
uniform float uEdgeBlur;
uniform sampler2D uBackdrop;

out vec4 fragColor;

// Continuous ("squircle") corners, as on iOS. A circular arc meets the
// straight edge with a jump in curvature, which the normal-driven refraction
// turns into a kink and a rainbow blob at the join. A superellipse corner
// keeps the same silhouette within a pixel or two but its curvature eases to
// zero into the straight edge, so the rim light and spectrum flow along it.
const float CORNER_EXPONENT = 2.2;

// Inner contour shadow, as iOS draws inside its glass: a slim dark band that
// follows the outline a little way in, with normal bright glass between it
// and the rim. It sits deepest under the top edge, runs down the sides and
// fades out toward the bottom. Logical px.
const float INNER_SHADOW_OFFSET = 5.0;   // band drops this much below the top
const float INNER_SHADOW_INSET = 5.0;    // gap between rim and band centre
const float INNER_SHADOW_WIDTH = 4.5;    // band softness (Gaussian radius)
const float INNER_SHADOW_OPACITY = 0.038;
// uRim is 0.07 at full glass; it fades the shade in and out with the lens.
const float RIM_AT_FULL_GLASS = 0.07;
const float CORNER_EXTENT = 1.1;

float cornerRadius(vec2 p, vec2 halfSize, vec4 corners) {
  vec2 side = p.x < 0.0 ? corners.xz : corners.yw;
  return min(p.y < 0.0 ? side.x : side.y, min(halfSize.x, halfSize.y));
}

// Semi-axes of the corner curve along x and y, bounded by the panel.
vec2 cornerExtent(float radius, vec2 halfSize) {
  return max(min(vec2(radius * CORNER_EXTENT), halfSize), vec2(0.0001));
}

// x: signed distance (first-order for the corner curve), yz: outward normal.
vec3 glassShape(vec2 p, vec2 halfSize, vec4 corners) {
  vec2 extent = cornerExtent(cornerRadius(p, halfSize, corners), halfSize);
  vec2 a = abs(p);
  vec2 q = a - (halfSize - extent);
  if (q.x > 0.0 && q.y > 0.0) {
    vec2 u = q / extent;
    float n = CORNER_EXPONENT;
    // u^(n-1) once per axis; u^n follows by one multiply (fewer pow calls).
    vec2 un1 = pow(u, vec2(n - 1.0));
    vec2 un = un1 * u;
    float sn = un.x + un.y;
    float s = pow(sn, 1.0 / n);
    // s^(1-n) = s / s^n, and s^n is sn: no further pow.
    vec2 g = un1 / extent * (max(s, 1e-4) / max(sn, 1e-12));
    float gl = length(g);
    if (gl < 1e-6) {
      return vec3(-min(extent.x, extent.y), normalize(sign(p)));
    }
    float d = (s - 1.0) / max(gl, 1.0 / max(extent.x, extent.y));
    return vec3(d, g / gl * sign(p));
  }
  float d = max(a.x - halfSize.x, a.y - halfSize.y);
  vec2 normal = a.x - halfSize.x > a.y - halfSize.y
      ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y));
  return vec3(d, normal);
}

vec2 backdropUV(vec2 uv) {
#ifdef IMPELLER_TARGET_OPENGLES
#ifndef IMPELLER_OPENGLES_UNFLIPPED_DEPRECATED
  uv.y = 1.0 - uv.y;
#endif
#endif
  return uv;
}

vec4 sampleBackdrop(vec2 position) {
  // Sampler zero uses FilterQuality.low, so the GPU interpolates once instead
  // of emulating bilinear sampling with four texture reads in this shader.
  vec2 pixel = clamp(position, vec2(0.5), uSize - 0.5);
  return texture(uBackdrop, backdropUV(pixel / uSize));
}

vec3 diskPair(vec2 redSource, vec2 greenSource, vec2 blueSource,
              vec2 jitter, bool sameSource) {
  if (sameSource) {
    return sampleBackdrop(greenSource + jitter).rgb
         + sampleBackdrop(greenSource - jitter).rgb;
  }
  return vec3(
      sampleBackdrop(redSource + jitter).r + sampleBackdrop(redSource - jitter).r,
      sampleBackdrop(greenSource + jitter).g + sampleBackdrop(greenSource - jitter).g,
      sampleBackdrop(blueSource + jitter).b + sampleBackdrop(blueSource - jitter).b);
}

vec3 sampleSpectrum(vec2 redSource, vec2 greenSource, vec2 blueSource,
                    vec2 blurRadius) {
  bool sameSource = all(equal(redSource, greenSource)) && all(equal(blueSource, greenSource));
  if (max(blurRadius.x, blurRadius.y) < 0.03) {
    if (sameSource) return sampleBackdrop(greenSource).rgb;
    return vec3(sampleBackdrop(redSource).r, sampleBackdrop(greenSource).g,
                sampleBackdrop(blueSource).b);
  }
  // Twelve golden-angle disk samples, paired about the center so the blur
  // cannot introduce a directional image shift. All channels share offsets.
  // Offset i is (cos, sin)(i * 2.3999632) * sqrt((i + 0.5) / 6), written out
  // so no backend evaluates sqrt/cos/sin per pixel.
  vec3 color = vec3(0.0);
  color += diskPair(redSource, greenSource, blueSource, vec2(0.2886751, 0.0000000) * blurRadius, sameSource);
  color += diskPair(redSource, greenSource, blueSource, vec2(-0.3686844, 0.3377452) * blurRadius, sameSource);
  color += diskPair(redSource, greenSource, blueSource, vec2(0.0564330, -0.6430256) * blurRadius, sameSource);
  color += diskPair(redSource, greenSource, blueSource, vec2(0.4647029, 0.6061225) * blurRadius, sameSource);
  color += diskPair(redSource, greenSource, blueSource, vec2(-0.8527869, -0.1508459) * blurRadius, sameSource);
  color += diskPair(redSource, greenSource, blueSource, vec2(0.8078341, -0.5138781) * blurRadius, sameSource);
  return color / 12.0;
}

void main() {
  vec2 position = FlutterFragCoord().xy;
  // A backdrop texture may cover the screen, not just the glass clip.
  vec2 panelScale = max(uPanelScale, vec2(0.0001));
  vec2 origin = uPanelOrigin;
  float unit = min(uPanelSize.x, uPanelSize.y);
  vec2 p = (position - origin) / panelScale - uPanelSize * 0.5;
  vec2 halfSize = uPanelSize * 0.5;
  vec4 corners = uCorners * unit;
  vec3 shape = glassShape(p, halfSize, corners);
  float d = shape.x;
  // Keep the source large enough for refracted rays to sample beyond the
  // silhouette. Only the thin side strokes extend outside the glass.
  float logicalPixel = max(uPixel * unit, 1.0);
  vec2 normal = shape.yz;
  // Project one device pixel onto the SDF normal. Using a logical pixel here
  // softened hairlines over several physical pixels at high DPR. The panel
  // scale accounts for touch stretching without changing the AA footprint.
  float aa = max(dot(abs(normal), 1.0 / panelScale), 0.5);
  float coverage = clamp(0.5 - d / aa, 0.0, 1.0);
  // A continuous OUTER stroke: 0.5 logical px on the sides, 0.125 at
  // the top/bottom. The side weighting is smooth around the whole perimeter. Its
  // coverage never subtracts from the glass, preserving the circular body.
  float strokeWidth = mix(0.125, 0.5, normal.x * normal.x) * logicalPixel;
  float strokeAA = max(length(normal / panelScale), 0.5);
  float strokeInnerCoverage = clamp(0.5 - d / strokeAA, 0.0, 1.0);
  float outerCoverage = clamp(0.5 - (d - strokeWidth) / strokeAA, 0.0, 1.0);
  float darkStrength = min(1.0 - exp2(-10.0 * uRim), 0.85);
  // Keep opacity continuous; the width alone changes from top/bottom to sides.
  float sideAlpha = min(max(outerCoverage - strokeInnerCoverage, 0.0)
                       * darkStrength, 1.0 - coverage);
  if (coverage <= 0.0) {
    fragColor = vec4(0.0, 0.0, 0.0, sideAlpha);
    return;
  }
  float depth = max(0.0, -d);
  // X controls left/right, Y controls top/bottom. Squared normal weights
  // interpolate the widths continuously around corners. No minimum width:
  // zero really disables that edge instead of leaving a one-pixel band.
  vec2 widths = clamp(uEdgeWidths * unit, vec2(0.0),
                      vec2(max(0.0, unit * 0.5 - logicalPixel)));
  float edgeWidth = dot(normal * normal, widths);

  // The body now has one constant scale: there is no separate scale ramp
  // between the exterior and interior. Only the edge band adds magnification.
  vec2 center = origin + uPanelSize * panelScale * 0.5;
  vec2 bodyVector = (position - center) / uImageScale;
  vec2 source = center + bodyVector;
  vec3 color;
  if (edgeWidth > 0.0 && depth < edgeWidth) {
    float t = clamp(1.0 - depth / edgeWidth, 0.0, 1.0);
    float t2 = t * t;
    // A smooth bevel: zero slope at the inner boundary, broad curvature in
    // the band, and maximum magnification exactly at the silhouette.
    float effectFactor = t2 * (6.0 - 8.0 * t + 3.0 * t2);
    float zoom = max(uEdgeZoom, 1.0);
    float amplitude = 1.0 - 1.0 / zoom;

    // Analytic integral of the bevel profile. Unlike scaling the radial UV
    // vector by a varying factor, this keeps source ordering and a C1 join
    // with the unchanged body. At the rim its normal derivative is 1/zoom.
    float bend = edgeWidth * t2 * t * (2.0 - 2.0 * t + 0.6 * t2);
    // Separate optical powers, not almost-saturated zoom ratios. Keep every
    // channel's normal derivative positive: a visible spectrum without folding
    // the source into repeated icons. At zoom 1 all three rays stay unchanged.
    float separation = 0.16 * max(uDispersion, 0.0) * amplitude;
    float redAmplitude = amplitude + min(separation, max(0.0, 0.995 - amplitude));
    float blueAmplitude = max(amplitude - separation, 0.0);
    vec2 bendVector = normal * panelScale * bend / uImageScale;
    vec2 redSource = source - bendVector * redAmplitude;
    vec2 greenSource = source - bendVector * amplitude;
    vec2 blueSource = source - bendVector * blueAmplitude;
    vec2 blurRadius = panelScale * (uEdgeBlur * logicalPixel
                                  * effectFactor * amplitude) / uImageScale;
    color = sampleSpectrum(redSource, greenSource, blueSource, blurRadius);
  } else {
    color = sampleBackdrop(source).rgb;
  }

  // A live Impeller backdrop's alpha is not authored transparency: it may
  // read zero on dark pixels. Treat its RGB as the already-composited scene,
  // otherwise black refracted text can become a hole showing the old text.
  color = mix(color, uTint.rgb, uTint.a);

  // The band is a soft stroke along the outline shifted down and inset, so
  // it never touches the top rim; a vertical fade removes it near the bottom.
  // Skip the second shape evaluation where the band is invisible anyway:
  // the deep body (beyond three band radii past the shifted outline), the
  // lower part, and a lens without glass. Shifting moves the SDF by at most
  // the offset, so the depth test is conservative.
  float topWeight = 1.0 - smoothstep(-0.3, 0.7, p.y / halfSize.y);
  float glassAmount = clamp(uRim / RIM_AT_FULL_GLASS, 0.0, 1.0);
  float bandReach = (INNER_SHADOW_OFFSET + INNER_SHADOW_INSET
                     + 3.0 * INNER_SHADOW_WIDTH) * logicalPixel;
  if (topWeight > 0.0 && glassAmount > 0.0 && depth < bandReach) {
    float shiftedDistance = glassShape(
        p - vec2(0.0, INNER_SHADOW_OFFSET * logicalPixel), halfSize, corners).x;
    float bandOffset = (shiftedDistance + INNER_SHADOW_INSET * logicalPixel)
                     / (INNER_SHADOW_WIDTH * logicalPixel);
    float band = exp(-bandOffset * bandOffset);
    color *= 1.0 - INNER_SHADOW_OPACITY * glassAmount * band * topWeight;
  }

  float whiteWidth = 0.85 * logicalPixel;
  if (depth >= whiteWidth + 0.5 * aa) {
    fragColor = vec4(color * coverage, coverage + sideAlpha);
    return;
  }
  // Unroll each straight edge before evaluating the corner lighting. A wide
  // panel keeps a full top/bottom highlight; a tall one keeps full side strokes.
  // For a circle there is no straight span, so its angular profile is unchanged.
  float radius = cornerRadius(p, halfSize, corners);
  vec2 cornerPosition = max(abs(p) - (halfSize - cornerExtent(radius, halfSize)),
                            vec2(0.0));
  // Keep the broad angular spread of the top/bottom reflections, but confine
  // their radial profile to a crisp inner hairline rather than a milky band.
  float lightSpread = 1.08 * 1.4;
  float lightPower = 10.0 / (lightSpread * lightSpread);
  float horizontal = exp2(-8.0 * pow(cornerPosition.x / max(radius * lightSpread, 1.0), 2.0));
  float topLight = pow(max(-normal.y, 0.0), lightPower) * horizontal;
  float bottomLight = pow(max(normal.y, 0.0), lightPower) * horizontal;
  float rim = 1.0 - smoothstep(whiteWidth - 0.5 * aa, whiteWidth + 0.5 * aa, depth);
  // Concentrate the reflection in its narrow core. Zero still disables the
  // entire rim; a perceptual response keeps a thin highlight from washing out
  // at low authored intensities. Specular light is independent of tint hue.
  float specularStrength = 1.0 - exp2(-32.0 * uRim);
  float reflection = specularStrength * clamp(topLight + bottomLight, 0.0, 1.0) * rim;
  color = mix(color, vec3(1.0), reflection);
  // Premultiplied black contributes alpha only, in the outer stroke area.
  fragColor = vec4(color * coverage, coverage + sideAlpha);
}
