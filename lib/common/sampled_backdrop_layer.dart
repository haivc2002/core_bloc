import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

/// Skia can draw a fragment shader, but cannot use one as a backdrop filter.
/// Supply its sampler from the already composited layers behind this panel.
class SampledBackdropLayer extends Layer {
  SampledBackdropLayer({
    required this.shader,
    required this.uniforms,
    required this.bounds,
    required this.pixelsPerUnit,
    this.blur = 0,
    this.prepass,
  });

  final ui.FragmentShader shader;
  final List<double> uniforms;
  final Rect bounds;
  final Offset pixelsPerUnit;
  final double blur;

  /// Runs over the scene before [shader], which then reads its output. As with
  /// composed filters on Impeller, that output has a one-pixel gutter.
  final ({ui.FragmentShader shader, List<double> uniforms})? prepass;

  // A scrollable may repaint independently of the glass. Sample at composition
  // time, even when the bar's render object did not need to paint this frame.
  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    final sx = pixelsPerUnit.dx;
    final sy = pixelsPerUnit.dy;
    if (sx <= 0 || sy <= 0 || bounds.isEmpty) return;
    final width = (bounds.width * sx).ceil();
    final height = (bounds.height * sy).ceil();
    final capture = ui.SceneBuilder();
    if (blur > 0) {
      capture
          .pushImageFilter(
            ui.ImageFilter.blur(sigmaX: blur * sx, sigmaY: blur * sy),
          )
          .dispose();
    }
    final toPixels = Matrix4.diagonal3Values(sx, sy, 1)
      ..translateByDouble(-bounds.left, -bounds.top, 0, 1);
    _addBackground(capture, this, toPixels);
    if (blur > 0) capture.pop();

    final scene = capture.build();
    var gutter = 0;
    ui.Image image;
    try {
      image = scene.toImageSync(width, height);
    } finally {
      scene.dispose();
    }
    if (prepass case final pass?) {
      gutter = 1;
      image = _runPrepass(image, pass.shader, pass.uniforms);
    }
    final ui.Picture picture;
    try {
      picture = _drawGlass(image, gutter.toDouble());
    } finally {
      image.dispose();
    }
    // Retain this result so the lifted lens can sample the finished bar.
    try {
      engineLayer = builder.pushOffset(
        bounds.left,
        bounds.top,
        oldLayer: engineLayer as ui.OffsetEngineLayer?,
      );
      builder.addPicture(Offset.zero, picture);
      builder.pop();
    } finally {
      picture.dispose();
    }
  }

  ui.Picture _drawGlass(ui.Image image, double gutter) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..scale(1 / pixelsPerUnit.dx, 1 / pixelsPerUnit.dy)
      ..translate(-gutter, -gutter);
    _drawShader(canvas, image, shader, uniforms);
    return recorder.endRecording();
  }

  /// Takes ownership of [source].
  static ui.Image _runPrepass(
    ui.Image source,
    ui.FragmentShader shader,
    List<double> uniforms,
  ) {
    final recorder = ui.PictureRecorder();
    try {
      _drawShader(
        ui.Canvas(recorder)..translate(1, 1),
        source,
        shader,
        uniforms,
      );
      final picture = recorder.endRecording();
      try {
        return picture.toImageSync(source.width + 2, source.height + 2);
      } finally {
        picture.dispose();
      }
    } finally {
      source.dispose();
    }
  }

  static void _drawShader(
    ui.Canvas canvas,
    ui.Image image,
    ui.FragmentShader shader,
    List<double> uniforms,
  ) {
    final width = image.width.toDouble();
    final height = image.height.toDouble();
    shader
      ..setFloat(0, width)
      ..setFloat(1, height)
      ..setImageSampler(0, image, filterQuality: ui.FilterQuality.low);
    for (var i = 0; i < uniforms.length; i++) {
      shader.setFloat(i + 2, uniforms[i]);
    }
    canvas.drawRect(
      Rect.fromLTWH(0, 0, width, height),
      Paint()..shader = shader,
    );
  }

  // Walk from the outermost background towards the glass, excluding the
  // current branch and later siblings. Never recompose a live subtree here:
  // its engine layers already belong to the main scene.
  void _addBackground(
    ui.SceneBuilder builder,
    Layer branch,
    Matrix4 transform,
  ) {
    final parent = branch.parent;
    if (parent == null) return;
    if (parent.parent != null) {
      final step = Matrix4.identity();
      parent.applyTransform(branch, step);
      if (step.invert() != 0) {
        _addBackground(builder, parent, transform.clone()..multiply(step));
      }
    }
    if (branch.previousSibling == null) return;
    builder.pushTransform(transform.storage).dispose();
    var sibling = parent.firstChild;
    while (sibling != null && sibling != branch) {
      _addExisting(builder, sibling);
      sibling = sibling.nextSibling;
    }
    builder.pop();
  }

  void _addExisting(ui.SceneBuilder builder, Layer layer) {
    final retained = layer.engineLayer;
    if (retained != null) {
      builder.addRetained(retained);
    } else if (layer is PictureLayer || layer is TextureLayer) {
      layer.addToScene(builder);
    } else if (layer is ContainerLayer) {
      for (
        var child = layer.firstChild;
        child != null;
        child = child.nextSibling
      ) {
        _addExisting(builder, child);
      }
    }
  }
}
