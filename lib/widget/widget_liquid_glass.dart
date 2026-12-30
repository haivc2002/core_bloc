import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:core_bloc/common/liquid_backdrop_sampler.dart';
import 'package:core_bloc/common/sampled_backdrop_layer.dart';
import 'package:core_bloc/overlay/touch_reactive_surface.dart';
import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Custom refractive glass over previously painted content in a Stack.
///
/// Uses a shader backdrop filter on Impeller and samples a cropped scene on
/// Skia. Optional Gaussian blur is applied before refraction; child content
/// remains sharp. Roles can disable touch without changing optics.
/// Resolved size and corner radii select outline-normal optics for circles and
/// fully rounded capsules; other rounded boxes also bend rays along their edges.
/// Give the glass finite dimensions through its child or parent constraints.
class WidgetLiquidGlass extends StatefulWidget {
  const WidgetLiquidGlass({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.edgeWidth = 21,
    this.refraction = 9,
    this.dispersion = 0.02,
    this.tint = const Color(0x2AD9D9D9),
    this.lightRimIntensity = 0.07,
    this.darkRimIntensity = 0.07,
    this.blur = 2,
    this.enableTouchFeedback = true,
    this.shadows = const [],
    this.pressedScale = 1.10,
    this.pullSensitivity = 1.8,
  }) : assert(
         edgeWidth == null || (edgeWidth > 0 && edgeWidth < double.infinity),
       ),
       assert(refraction >= 0 && refraction < double.infinity),
       assert(dispersion >= 0 && dispersion <= 1),
       assert(lightRimIntensity >= 0 && lightRimIntensity <= 1),
       assert(darkRimIntensity >= 0 && darkRimIntensity <= 1),
       assert(blur >= 0 && blur < double.infinity);

  final Widget child;
  final BorderRadius borderRadius;

  /// Width of the curved refractive surface, in logical pixels. Refraction
  /// eases to zero at its inner edge, joining the unchanged body smoothly.
  /// Near rounded corners, rays turn gradually into the adjoining edges;
  /// the optical shoulder follows the corner radius without changing the rim.
  /// Null automatically uses 42.5% of the shortest side.
  final double? edgeWidth;

  /// Refraction strength: zero is clear, 10 corresponds to an optical index
  /// of 1.1, and 20 to 1.2. Does not magnify the unchanged center.
  final double refraction;
  final double dispersion;
  final Color tint;

  /// White top/bottom reflections, from 0 (off) to 1.
  final double lightRimIntensity;

  /// Black outer stroke, from 0 (off) to 1. Independent of the white rim.
  final double darkRimIntensity;

  /// Gaussian backdrop blur in logical pixels, applied before refraction.
  /// Defaults to 2. Use zero for clear glass. Used on all renderers.
  final double blur;

  /// Disable interactive lighting/tickers for display-only uses such as Hero.
  final bool enableTouchFeedback;

  /// Optional outer shadows, following the glass shape and touch transforms.
  /// The interior is excluded so the shadow does not tint the clear center.
  final List<BoxShadow> shadows;
  final double pressedScale;
  final double pullSensitivity;

  @override
  State<WidgetLiquidGlass> createState() => _WidgetLiquidGlassState();
}

class _WidgetLiquidGlassState extends State<WidgetLiquidGlass> {
  static Future<ui.FragmentProgram>? _program;
  static ui.FragmentProgram? _loadedProgram;
  ui.FragmentShader? _shader;
  @override
  void initState() {
    super.initState();
    final program = _loadedProgram;
    if (program != null && LiquidBackdropSampler.isReady) {
      _shader = LiquidBackdropSampler.createShader(program);
    } else {
      unawaited(_loadShader());
    }
  }

  Future<void> _loadShader() async {
    try {
      await LiquidBackdropSampler.ensureLoaded();
      final program = await (_program ??= _loadProgram());
      _loadedProgram = program;
      if (mounted) {
        setState(() => _shader = LiquidBackdropSampler.createShader(program));
      }
    } catch (error, stack) {
      _program = null;
      _loadedProgram = null;
      // Keep the blurred fallback if compilation/loading fails.
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'core_bloc liquid glass',
        ),
      );
    }
  }

  static Future<ui.FragmentProgram> _loadProgram() async {
    try {
      return await ui.FragmentProgram.fromAsset(
        'packages/core_bloc/shaders/liquid_glass.frag',
      );
    } on Exception {
      // When running the package's own tests/examples it is the root bundle.
      return ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag');
    }
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final glass = Stack(
      clipBehavior: Clip.none,
      children: [
        if (_shader != null)
          Positioned.fill(
            child: IgnorePointer(
              child: _GlassFilter(
                shader: _shader!,
                settings: widget,
                pixelRatio: View.of(context).devicePixelRatio,
                routeAnimation: ModalRoute.of(context)?.animation,
                child: const SizedBox.expand(),
              ),
            ),
          )
        else if (widget.blur > 0)
          Positioned.fill(
            child: ClipRRect(
              borderRadius: widget.borderRadius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: widget.blur,
                  sigmaY: widget.blur,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        if (_shader == null)
          Positioned.fill(
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: widget.borderRadius,
                child: ColoredBox(color: widget.tint),
              ),
            ),
          ),
        ClipRRect(borderRadius: widget.borderRadius, child: widget.child),
        if (widget.shadows.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _GlassShadowPainter(
                  widget.borderRadius,
                  widget.shadows,
                ),
              ),
            ),
          ),
      ],
    );
    if (!widget.enableTouchFeedback || !roleUi.enableTouchFeedback) {
      return glass;
    }
    return TouchReactiveSurface(
      color: Colors.transparent,
      borderRadius: widget.borderRadius,
      clipChild: false,
      foregroundLighting: true,
      glowOpacity: 0.288,
      rimOpacity: 0.35,
      rimWidth: 0.65,
      pressedScale: widget.pressedScale,
      maxStretch: 0.24,
      pullSensitivity: widget.pullSensitivity,
      bounceOnRelease: true,
      child: glass,
    );
  }
}

class _GlassShadowPainter extends CustomPainter {
  const _GlassShadowPainter(this.borderRadius, this.shadows);

  final BorderRadius borderRadius;
  final List<BoxShadow> shadows;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = borderRadius.toRRect(Offset.zero & size).scaleRadii();
    final margin = shadows.fold<double>(
      1,
      (value, shadow) => math.max(
        value,
        shadow.blurRadius * 3 +
            shadow.spreadRadius.abs() +
            shadow.offset.distance,
      ),
    );
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect((Offset.zero & size).inflate(margin))
      ..addRRect(shape);
    canvas.save();
    canvas.clipPath(outside);
    for (final shadow in shadows) {
      canvas.drawRRect(
        shape.shift(shadow.offset).inflate(shadow.spreadRadius).scaleRadii(),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassShadowPainter oldDelegate) =>
      borderRadius != oldDelegate.borderRadius ||
      !listEquals(shadows, oldDelegate.shadows);
}

class _GlassFilter extends SingleChildRenderObjectWidget {
  const _GlassFilter({
    required this.shader,
    required this.settings,
    required this.pixelRatio,
    required this.routeAnimation,
    required super.child,
  });
  final ui.FragmentShader shader;
  final WidgetLiquidGlass settings;
  final double pixelRatio;
  final Animation<double>? routeAnimation;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlassFilter(shader, settings, pixelRatio, routeAnimation);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGlassFilter renderObject,
  ) {
    renderObject.update(shader, settings, pixelRatio, routeAnimation);
  }
}

class _RenderGlassFilter extends RenderProxyBox {
  _RenderGlassFilter(
    this._shader,
    this._settings,
    this._pixelRatio,
    this._routeAnimation,
  );
  ui.FragmentShader _shader;
  WidgetLiquidGlass _settings;
  double _pixelRatio;
  Animation<double>? _routeAnimation;
  final _clipLayer = LayerHandle<ClipRectLayer>();
  ui.ImageFilter? _filter;
  ui.ImageFilter? _blurFilter;
  double? _filterBlur;
  List<double>? _lastValues;

  void update(
    ui.FragmentShader shader,
    WidgetLiquidGlass settings,
    double pixelRatio,
    Animation<double>? routeAnimation,
  ) {
    if (_routeAnimation != routeAnimation) {
      if (attached) _routeAnimation?.removeListener(markNeedsPaint);
      _routeAnimation = routeAnimation;
      if (attached) _routeAnimation?.addListener(markNeedsPaint);
    }
    if (_shader != shader) _filter = null;
    _shader = shader;
    _settings = settings;
    _pixelRatio = pixelRatio;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    // Ancestor route transforms can be composited without repainting this
    // subtree. Refresh the shader's screen-space geometry as they animate.
    _routeAnimation?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _routeAnimation?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final unit = math.max(1.0, size.shortestSide);
    final corners = _settings.borderRadius
        .toRRect(Offset.zero & size)
        .scaleRadii();
    final worldOrigin = localToGlobal(Offset.zero);
    final transform = getTransformTo(null).storage;
    final scaleX = math.sqrt(
      transform[0] * transform[0] + transform[1] * transform[1],
    );
    final scaleY = math.sqrt(
      transform[4] * transform[4] + transform[5] * transform[5],
    );
    final ior = 1 + _settings.refraction * 0.01;
    final rayTravel = 70 * math.sqrt(math.max(0.0, 1 - 1 / (ior * ior)));
    // Bound Snell's lateral ray travel using the authored IOR, rather than
    // reserving the full 70px optical depth on every side for weak glass.
    // Include touch scale, chromatic spread, Gaussian support and bilinear AA.
    final scale = math.max(scaleX, scaleY);
    final margin =
        (scale * (rayTravel * (1 + _settings.dispersion) + 3 * _settings.blur) +
                2)
            .ceilToDouble();
    final sampled = !ui.ImageFilter.isShaderFilterSupported;
    final pixels = Offset(scaleX, scaleY) * _pixelRatio;
    final origin = sampled ? pixels * margin : worldOrigin * _pixelRatio;
    final values = <double>[
      corners.tlRadiusX / unit,
      corners.trRadiusX / unit,
      corners.blRadiusX / unit,
      corners.brRadiusX / unit,
      (_settings.edgeWidth ?? unit * 0.425) / unit,
      _settings.refraction / unit,
      _settings.dispersion,
      _settings.tint.r,
      _settings.tint.g,
      _settings.tint.b,
      _settings.tint.a,
      _settings.lightRimIntensity,
      1 / unit,
      origin.dx,
      origin.dy,
      size.width * _pixelRatio,
      size.height * _pixelRatio,
      scaleX,
      scaleY,
      _settings.darkRimIntensity,
    ];
    if (sampled) {
      context.addLayer(
        SampledBackdropLayer(
          shader: _shader,
          uniforms: values,
          bounds: (offset & size).inflate(margin),
          pixelsPerUnit: pixels,
          blur: _settings.blur,
        ),
      );
      return;
    }
    // ImageFilter.shader snapshots uniforms. Reuse the native filter only
    // while both geometry and settings are unchanged; dragging still updates it.
    if (_filter == null ||
        _filterBlur != _settings.blur ||
        !listEquals(_lastValues, values)) {
      for (var index = 0; index < values.length; index++) {
        _shader.setFloat(index + 2, values[index]);
      }
      if (_filterBlur != _settings.blur) {
        _filterBlur = _settings.blur;
        _blurFilter = _settings.blur > 0
            ? ui.ImageFilter.blur(
                sigmaX: _settings.blur,
                sigmaY: _settings.blur,
              )
            : null;
      }
      final refraction = ui.ImageFilter.shader(_shader);
      _filter = _blurFilter == null
          ? refraction
          : ui.ImageFilter.compose(outer: refraction, inner: _blurFilter!);
      _lastValues = values;
    }
    layer ??= BackdropFilterLayer();
    layer!.filter = _filter;
    layer!.blendMode = BlendMode.srcOver;
    _clipLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      (Offset.zero & size).inflate(margin),
      (ctx, off) => ctx.pushLayer(layer!, super.paint, off),
      oldLayer: _clipLayer.layer,
    );
  }

  @override
  void dispose() {
    _clipLayer.layer = null;
    super.dispose();
  }
}
