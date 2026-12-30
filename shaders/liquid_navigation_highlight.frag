#include <flutter/runtime_effect.glsl>
// Optical refraction adapted from liquid_glass_easy.
// Copyright (c) 2025 Ahmed Gamil. MIT license.
// Sources: liquid_glass_common.glsl / liquid_glass_border.glsl.
// See ../third_party/liquid_glass_easy.LICENSE and THIRD_PARTY_NOTICES.md.
// Independent menu highlight. Optical surface adapted from liquid_glass_easy (Ahmed Gamil, MIT).
// See THIRD_PARTY_NOTICES.md and third_party/liquid_glass_easy.LICENSE.

// The engine supplies the first vec2 and sampler for ImageFilter.shader.
uniform vec2 uSize;
uniform vec2 uCornerRadii; // along X and Y, the same for all corners
uniform vec2 uEdgeWidths;
uniform float uEdgeZoom;
uniform float uDispersion;
// How far the lens is over the bar's left and right end, from 0 to 1.
uniform vec2 uEnds;
uniform float uRim;
uniform float uPixel;
uniform vec2 uPanelOrigin;
uniform vec2 uPanelSize;
uniform vec2 uPanelScale;
uniform float uImageScale;
uniform float uEdgeBlur;
uniform vec4 uBar;         // origin and size of the whole bar
uniform float uBarRadiusX; // its round ends; along Y it is half the height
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
const float INNER_SHADOW_OPACITY = 0.02;
// uRim is 0.07 at full glass; it fades the shade in and out with the lens.
const float RIM_AT_FULL_GLASS = 0.07;
const float CORNER_EXTENT = 1.1;
const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
// How far near-white glass clears to pure white inside the lens.
const float WHITE_LIFT = 0.7;
// Shade over the page seen past the bar's outline, so the gap around the bar
// reads as a separate layer of glass.
const float OUTSIDE_SHADE = 0.075;
// Right at the rim the glass turns so steeply that rays bend back into the
// bar. The strip of page past the bar's edge therefore tapers to a point at
// both ends and melts into a bright, iridescent rim. Logical px.
const float RIM_FOLD_WIDTH = 5.0;
const float RIM_FOLD_REACH = 7.5;

// Semi-axes of the corner curve along x and y, bounded by the panel.
vec2 cornerExtent(vec2 radii, vec2 halfSize) {
  return max(min(radii * CORNER_EXTENT, halfSize), vec2(0.0001));
}

// x: signed distance (first-order for the corner curve), yz: outward normal.
vec3 glassShape(vec2 p, vec2 halfSize, vec2 radii) {
  vec2 extent = cornerExtent(radii, halfSize);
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

// 0 inside the bar, 1 on the page around it, for a sampled point.
float outsideBar(vec2 point) {
  vec2 radius = max(vec2(uBarRadiusX, uBar.w * 0.5), vec2(0.0001));
  vec2 q = max(abs(point - uBar.xy - uBar.zw * 0.5) - (uBar.zw * 0.5 - radius),
               vec2(0.0)) / radius;
  return clamp((length(q) - 1.0) * radius.y + 0.5, 0.0, 1.0);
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

// One ray through the lens: the scene at [point], cleared and shaded.
vec3 sampleGlass(vec2 point, float glassAmount) {
  vec3 color = sampleBackdrop(point).rgb;
  // On a near-white bar iOS's lens is clearer than the glass around it. Only
  // near-white pixels are lifted, so icons and coloured pages keep their hue.
  float lightest = min(min(color.r, color.g), color.b);
  color = mix(color, vec3(1.0),
              WHITE_LIFT * glassAmount * smoothstep(0.86, 0.96, lightest));
  return color * (1.0 - OUTSIDE_SHADE * glassAmount * outsideBar(point));
}

// Spreads the rays evenly between the red and the blue end of the spectrum.
// Three separate channel copies would leave hard coloured outlines; a
// continuous spread melts an edge into the soft iridescence of real glass.
// Each ray also takes one point of a golden-angle disk for the edge blur.
vec3 sampleSpectrum(vec2 redSource, vec2 blueSource, vec2 blurRadius,
                    float glassAmount) {
  const float COUNT = 14.0;
  // Rotation by the golden angle.
  const mat2 TURN = mat2(-0.7373688, 0.6754903, -0.6754903, -0.7373688);
  vec2 direction = vec2(1.0, 0.0);
  vec3 color = vec3(0.0);
  vec3 total = vec3(0.0);
  for (int i = 0; i < 14; i++) {
    float s = (float(i) + 0.5) / COUNT;
    // Red, green and blue respond around the start, middle and end.
    vec3 weight = max(1.0 - abs(s - vec3(0.12, 0.5, 0.88)) * 2.4, vec3(0.0));
    // The disk radius runs through its own order, independent of the hue.
    vec2 blur = direction * blurRadius * sqrt(fract(s * 5.0 + 0.1));
    color += weight * sampleGlass(mix(redSource, blueSource, s) + blur,
                                  glassAmount);
    total += weight;
    direction = TURN * direction;
  }
  return color / total;
}

void main() {
  vec2 position = FlutterFragCoord().xy;
  // A backdrop texture may cover the screen, not just the glass clip.
  vec2 panelScale = max(uPanelScale, vec2(0.0001));
  vec2 origin = uPanelOrigin;
  float unit = min(uPanelSize.x, uPanelSize.y);
  vec2 p = (position - origin) / panelScale - uPanelSize * 0.5;
  vec2 halfSize = uPanelSize * 0.5;
  vec2 radii = uCornerRadii * unit;
  vec3 shape = glassShape(p, halfSize, radii);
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
  float strokeWidth = mix(0.3, 0.45, normal.x * normal.x) * logicalPixel;
  float strokeAA = max(length(normal / panelScale), 0.5);
  float strokeInnerCoverage = clamp(0.5 - d / strokeAA, 0.0, 1.0);
  float outerCoverage = clamp(0.5 - (d - strokeWidth) / strokeAA, 0.0, 1.0);
  float glassAmount = clamp(uRim / RIM_AT_FULL_GLASS, 0.0, 1.0);
  // A light grey hairline over bright content, a clear dark one over dark.
  float behind = coverage < 1.0
      ? dot(sampleBackdrop(position).rgb, LUMA) : 1.0;
  float darkStrength = mix(0.7, 0.14, smoothstep(0.1, 0.6, behind)) * glassAmount;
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
  // Over an end of the bar, that side bends as gently as the top and bottom.
  // The bar's round end then shows inside the lens with an even gap around it,
  // instead of being smeared into a rainbow by the wide side band.
  float end = normal.x < 0.0 ? uEnds.x : uEnds.y;
  float side = normal.x * normal.x * (1.0 - end);
  float edgeWidth = mix(widths.y, widths.x, side);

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
    // The sides already bend far inward, so they fold less. The fold leaves
    // early as the lens settles: it no longer hangs past the bar by then, and
    // folding would mirror the icons along its rim.
    float fold = clamp(1.0 - depth / (RIM_FOLD_WIDTH * logicalPixel), 0.0, 1.0);
    bend += RIM_FOLD_REACH * logicalPixel * fold * fold * (1.0 - 0.7 * side)
          * glassAmount * glassAmount * glassAmount;
    vec2 bendVector = normal * panelScale * bend / uImageScale;
    vec2 redSource = source - bendVector * redAmplitude;
    vec2 blueSource = source - bendVector * blueAmplitude;
    vec2 blurRadius = panelScale * (uEdgeBlur * logicalPixel
                                  * effectFactor * amplitude) / uImageScale;
    color = sampleSpectrum(redSource, blueSource, blurRadius, glassAmount);
  } else {
    color = sampleGlass(source, glassAmount);
  }

  // The band is a soft stroke along the outline shifted down and inset, so
  // it never touches the top rim; a vertical fade removes it near the bottom.
  // Skip the second shape evaluation where the band is invisible anyway:
  // the deep body (beyond three band radii past the shifted outline), the
  // lower part, and a lens without glass. Shifting moves the SDF by at most
  // the offset, so the depth test is conservative.
  float topWeight = 1.0 - smoothstep(-0.3, 0.7, p.y / halfSize.y);
  float bandReach = (INNER_SHADOW_OFFSET + INNER_SHADOW_INSET
                     + 3.0 * INNER_SHADOW_WIDTH) * logicalPixel;
  if (topWeight > 0.0 && glassAmount > 0.0 && depth < bandReach) {
    float shiftedDistance = glassShape(
        p - vec2(0.0, INNER_SHADOW_OFFSET * logicalPixel), halfSize, radii).x;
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
  vec2 cornerPosition = max(abs(p) - (halfSize - cornerExtent(radii, halfSize)),
                            vec2(0.0));
  // Keep the broad angular spread of the top/bottom reflections, but confine
  // their radial profile to a crisp inner hairline rather than a milky band.
  float lightSpread = 1.08 * 1.4;
  float lightPower = 10.0 / (lightSpread * lightSpread);
  float horizontal = exp2(-8.0 * pow(cornerPosition.x / max(radii.x * lightSpread, 1.0), 2.0));
  float topLight = pow(max(-normal.y, 0.0), lightPower) * horizontal;
  float bottomLight = pow(max(normal.y, 0.0), lightPower) * horizontal;
  float rim = 1.0 - smoothstep(whiteWidth - 0.5 * aa, whiteWidth + 0.5 * aa, depth);
  // Concentrate the reflection in its narrow core. Zero still disables the
  // entire rim; a perceptual response keeps a thin highlight from washing out
  // at low authored intensities. Specular light is independent of tint hue.
  float specularStrength = 1.0 - exp2(-7.0 * uRim);
  float reflection = specularStrength * clamp(topLight + bottomLight, 0.0, 1.0) * rim;
  color = mix(color, vec3(1.0), reflection);
  // Premultiplied black contributes alpha only, in the outer stroke area.
  fragColor = vec4(color * coverage, coverage + sideAlpha);
}
