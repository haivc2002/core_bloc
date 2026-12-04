# Third-party notices

## liquid_glass_easy

The optical refraction, surface/AA, and rim-light calculations in
`shaders/liquid_glass.frag` and `shaders/liquid_glass_optics.glsl`
are adapted from **liquid_glass_easy**,
Copyright (c) 2025 Ahmed Gamil, under the MIT License.

Original sources:

- https://github.com/AhmeedGamil/liquid_glass_easy/blob/main/lib/assets/shaders/liquid_glass_common.glsl
- https://github.com/AhmeedGamil/liquid_glass_easy/blob/main/lib/assets/shaders/liquid_glass_border.glsl

The full license is included in `third_party/liquid_glass_easy.LICENSE`.
The adaptation retains static optics only. Lens movement, flex, morphing,
metaball blending, geometry baking, and their controllers are not included.

The renderer adds bilinear backdrop sampling, native Gaussian blur, a
top/bottom light axis, and a smooth inner refraction envelope.

The independent menu renderer `shaders/liquid_navigation_highlight.frag`
contains its own adaptation of the same MIT-licensed optics. It does not
include or modify the shared liquid glass shaders.
