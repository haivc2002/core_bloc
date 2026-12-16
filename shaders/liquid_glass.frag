#include <flutter/runtime_effect.glsl>
#include "liquid_glass_optics.glsl"

// Optical surface adapted from liquid_glass_easy (Ahmed Gamil, MIT).
// See THIRD_PARTY_NOTICES.md and third_party/liquid_glass_easy.LICENSE.

// The engine supplies the first vec2 and sampler for ImageFilter.shader.
uniform vec2 uSize;
uniform vec4 uCorners;
uniform float uEdgeWidth;
uniform float uRefraction;
uniform float uDispersion;
uniform vec4 uTint;
uniform float uLightRim;
uniform float uPixel;
uniform vec2 uPanelOrigin;
uniform vec2 uPanelSize;
uniform vec2 uPanelScale;
uniform float uDarkRim;
uniform sampler2D uBackdrop;

out vec4 fragColor;

float glassDistance(vec2 p, vec2 halfSize, vec4 corners) {
  vec2 side = p.x < 0.0 ? corners.xz : corners.yw;
  float radius = min(p.y < 0.0 ? side.x : side.y, min(halfSize.x, halfSize.y));
  vec2 q = abs(p) - halfSize + radius;
  return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

vec2 glassNormal(vec2 p, vec2 halfSize, vec4 corners) {
  vec2 side = p.x < 0.0 ? corners.xz : corners.yw;
  float radius = min(p.y < 0.0 ? side.x : side.y, min(halfSize.x, halfSize.y));
  vec2 q = abs(p) - halfSize + radius;
  if (q.x > 0.0 && q.y > 0.0) return normalize(q) * sign(p);
  return q.x > q.y ? vec2(sign(p.x), 0.0) : vec2(0.0, sign(p.y));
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

void main() {
  vec2 position = FlutterFragCoord().xy;
  // A backdrop texture may cover the screen, not just the glass clip.
  vec2 panelScale = max(uPanelScale, vec2(0.0001));
  vec2 origin = uPanelOrigin;
  float unit = min(uPanelSize.x, uPanelSize.y);
  vec2 p = (position - origin) / panelScale - uPanelSize * 0.5;
  vec2 halfSize = uPanelSize * 0.5;
  vec4 corners = uCorners * unit;
  float d = glassDistance(p, halfSize, corners);
  // Keep the source large enough for refracted rays to sample beyond the
  // silhouette. Only the thin side strokes extend outside the glass.
  float logicalPixel = max(uPixel * unit, 1.0);
  vec2 normal = glassNormal(p, halfSize, corners);
  // Project one device pixel onto the SDF normal. Using a logical pixel here
  // softened hairlines over several physical pixels at high DPR. The panel
  // scale accounts for touch stretching without changing the AA footprint.
  float aa = max(dot(abs(normal), 1.0 / panelScale), 0.5);
  float coverage = clamp(0.5 - d / aa, 0.0, 1.0);
  // Use Euclidean distance for the stroke's one-device-pixel AA footprint.
  // The L1 footprint used by the glass softens diagonals more than flat edges.
  float strokeAA = max(length(normal / panelScale), 0.5);
  float strokeInnerCoverage = clamp(0.5 - d / strokeAA, 0.0, 1.0);
  float strokeWidth = mix(0.125, 0.5, normal.x * normal.x) * logicalPixel;
  float outerCoverage = clamp(0.5 - (d - strokeWidth) / strokeAA, 0.0, 1.0);
  // The backdrop input includes ray/blur padding. Those transparent pixels do
  // not need optical sampling or reflection calculations.
  if (outerCoverage <= 0.0 && coverage <= 0.0) {
    fragColor = vec4(0.0);
    return;
  }
  float depth = max(0.0, -d);
  float edgeWidth = clamp(uEdgeWidth * unit, 1.0, max(1.0, unit * 0.5 - 1.0));
  float whiteWidth = 0.85 * logicalPixel;
  // Beyond the curved surface and hairline, the original result is exactly
  // the backdrop plus tint. Keep that center free of edge lighting/IOR work.
  if (coverage >= 1.0 && depth >= edgeWidth && depth >= whiteWidth + 0.5 * aa) {
    vec3 color = mix(sampleBackdrop(position).rgb, uTint.rgb, uTint.a);
    fragColor = vec4(color, 1.0);
    return;
  }
  // Unroll each straight edge before evaluating the corner lighting. A wide
  // panel keeps a full top/bottom highlight; a tall one keeps full side strokes.
  // For a circle there is no straight span, so its angular profile is unchanged.
  vec2 sideRadii = p.x < 0.0 ? corners.xz : corners.yw;
  float radius = min(p.y < 0.0 ? sideRadii.x : sideRadii.y,
                     min(halfSize.x, halfSize.y));
  vec2 cornerPosition = max(abs(p) - (halfSize - radius), vec2(0.0));
  // A continuous OUTER stroke: 0.5 logical px on the sides, 0.125 at
  // the top/bottom. The side weighting is smooth around the whole perimeter. Its
  // coverage never subtracts from the glass, preserving the circular body.
  float darkStrength = min(1.0 - exp2(-10.0 * uDarkRim), 0.85);
  // Only thickness varies with direction. A second angular opacity mask used
  // to make the rounded corners look pinched and disconnected from the sides.
  float sideAlpha = min(max(outerCoverage - strokeInnerCoverage, 0.0)
                       * darkStrength, 1.0 - coverage);
  if (coverage <= 0.0) {
    fragColor = vec4(0.0, 0.0, 0.0, sideAlpha);
    return;
  }

  vec2 offset = vec2(0.0);
  float zone = 1.0 - clamp(depth / edgeWidth, 0.0, 1.0);
  if (zone > 0.0 && uRefraction > 0.0) {
    // The outline's SDF normal is constant along a straight edge. Using it
    // optically only flips that strip; softening its corner join cannot bend
    // the rest of the strip. A superellipse lens field turns rays along the
    // whole edge, from an axial midpoint toward the neighbouring corners.
    // Its exponent follows the authored radius: sharp corners stay box-like
    // and larger radii spread the turn. Fully round-ended shapes retain the
    // original outline-normal optics instead. All four normalized radii must
    // reach half the short side: a single round end is not a capsule.
    bool roundEnds = all(greaterThanEqual(uCorners, vec4(0.5 - 0.000001)));
    vec2 opticalNormal = normal;
    if (radius > 0.0 && !roundEnds) {
      float halfUnit = unit * 0.5;
      float power = clamp(halfUnit / radius, 1.0, 32.0);
      vec2 lensPosition = clamp(abs(p) / halfSize, vec2(0.0), vec2(1.0));
      vec2 direction = pow(lensPosition, vec2(power)) * (halfUnit / halfSize);
      if (dot(direction, direction) > 0.000000000001) {
        opticalNormal = normalize(direction) * sign(p);
      }
    }
    // Same fixed 70-logical-pixel optical depth as the referenced shader.
    // Existing refraction values map to IOR: 0 -> 1.0, 10 -> 1.1, etc.
    float strength = uRefraction / max(uPixel, 0.000001);
    offset = opticalRefraction(opticalNormal, depth, edgeWidth,
                               1.0 + strength * 0.01, 70.0 * logicalPixel);
  }
  // No uniform magnification: the undistorted body stays exactly 1:1.
  offset *= panelScale;
  vec3 color = sampleBackdrop(position + offset).rgb;
  if (zone > 0.0 && uRefraction > 0.0 && uDispersion > 0.0) {
    color.r = sampleBackdrop(position + offset * (1.0 + uDispersion * zone)).r;
    color.b = sampleBackdrop(position + offset * (1.0 - uDispersion * zone)).b;
  }
  // A live Impeller backdrop's alpha is not authored transparency: it may
  // read zero on dark pixels. Treat its RGB as the already-composited scene,
  // otherwise black refracted text can become a hole showing the old text.
  color = mix(color, uTint.rgb, uTint.a);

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
  float specularStrength = 1.0 - exp2(-32.0 * uLightRim);
  float reflection = specularStrength * clamp(topLight + bottomLight, 0.0, 1.0) * rim;
  color = mix(color, vec3(1.0), reflection);
  // Premultiplied black contributes alpha only, in the outer stroke area.
  fragColor = vec4(color * coverage, coverage + sideAlpha);
}
