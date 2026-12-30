import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';


// ───────── Effect model ─────────

typedef _TouchEffect = ({
  Offset globalPoint,
  Offset pull,
  Offset stretch,
  double scale,
  double glow,
  double release,
});

typedef _Pose = ({Offset pull, Offset stretch, double scale});

const _rest = (
  globalPoint: Offset.zero,
  pull: Offset.zero,
  stretch: Offset.zero,
  scale: 1.0,
  glow: 0.0,
  release: 1.0,
);

const _pullLimit = 100.0;

extension _TouchEffectX on _TouchEffect {
  _TouchEffect copyWith({
    Offset? globalPoint,
    Offset? pull,
    Offset? stretch,
    double? scale,
    double? glow,
    double? release,
  }) => (
  globalPoint: globalPoint ?? this.globalPoint,
  pull: pull ?? this.pull,
  stretch: stretch ?? this.stretch,
  scale: scale ?? this.scale,
  glow: glow ?? this.glow,
  release: release ?? this.release,
  );
}

Matrix4 _panelTransform(_TouchEffect effect, double maxStretch) {
  // Scale each screen axis independently so diagonal pulls do not shear.
  final stretchX = effect.stretch.dx / _pullLimit * maxStretch;
  final stretchY = effect.stretch.dy / _pullLimit * maxStretch;
  return Matrix4.identity()
    ..setEntry(0, 0, effect.scale + stretchX)
    ..setEntry(1, 1, effect.scale + stretchY)
    ..setEntry(0, 3, effect.pull.dx * 0.075)
    ..setEntry(1, 3, effect.pull.dy * 0.075);
}

Offset _limitLength(Offset value, double max) {
  final distance = value.distance;
  return distance > max ? value * (max / distance) : value;
}

// ───────── Shader loading ─────────

/// Nạp shader ánh sáng một lần, dùng chung cho mọi instance.
/// Lỗi thì trả về null (đã có Canvas gradient làm phương án dự phòng).
abstract final class _LightProgram {

  static const _packageAsset = 'packages/core_bloc/shaders/touch_surface_light.frag';
  static const _rootAsset = 'shaders/touch_surface_light.frag';
  static ui.FragmentProgram? cached;

  static Future<ui.FragmentProgram?> load() async {
    return cached ??= await ui.FragmentProgram.fromAsset(_packageAsset)
        .onError<Exception>((_, _) => ui.FragmentProgram.fromAsset(_rootAsset))
        .then<ui.FragmentProgram?>((program) => program)
        .onError<Exception>((_, _) => null);
  }
}

// ───────── Public widget ─────────

/// Adds elastic pull and touch lighting to a rounded surface.
class TouchReactiveSurface extends StatelessWidget {
  const TouchReactiveSurface({
    super.key,
    this.color,
    this.borderRadius,
    this.child,
    this.builder,
    this.glowOpacity,
    this.rimOpacity,
    this.foregroundLighting = false,
    this.maxStretch = 0.035,
    this.clipChild = true,
    this.pullSensitivity = 1.0,
    this.pullResponseDuration,
    this.rimWidth = 1.5,
    this.bounceOnRelease = false,
    this.pressedScale = 1.015,
  }) : assert((child == null) != (builder == null)),
        assert(glowOpacity == null || (glowOpacity >= 0 && glowOpacity <= 1)),
        assert(rimOpacity == null || (rimOpacity >= 0 && rimOpacity <= 1)),
        assert(maxStretch >= 0 && maxStretch < double.infinity),
        assert(pullSensitivity > 0 && pullSensitivity < double.infinity),
        assert(pullResponseDuration == null || pullResponseDuration > Duration.zero),
        assert(rimWidth > 0 && rimWidth < double.infinity),
        assert(pressedScale >= 1 && pressedScale < double.infinity);

  /// Optional surface fill. Omitted colors leave the child's background intact.
  final Color? color;

  /// Overrides the shape inferred from a directly supplied decorated/clipped
  /// child. Unknown widgets default to a rectangle.
  final BorderRadiusGeometry? borderRadius;

  /// Content lit from behind, or from the front with [foregroundLighting].
  /// Exactly one of [child] and [builder] is given.
  final Widget? child;

  /// Builds content that places the lighting between its own layers.
  final Widget Function(BuildContext context, Widget lighting)? builder;

  /// Peak opacity of the halo and ripple. Defaults to a theme-specific value.
  final double? glowOpacity;

  /// Peak opacity of the rim light. Defaults to a theme-specific value.
  final double? rimOpacity;

  /// Paint lighting above opaque content, such as an avatar image.
  final bool foregroundLighting;

  /// Maximum extra scale along each axis while pulling (0.35 adds up to 35%).
  final double maxStretch;

  /// Uniform scale while holding, independent of extra directional pull.
  final double pressedScale;

  /// Clip the child to the surface. Set false for backdrop-filter content:
  /// only lighting is clipped, and the child repaints with the transform.
  final bool clipChild;

  /// Pointer response multiplier; one preserves the standard surface feel.
  final double pullSensitivity;

  /// Drag smoothing time constant, independent of movement sensitivity.
  /// Null preserves the existing sensitivity-dependent response. This is
  /// not the total animation duration; smaller values follow the hand faster.
  final Duration? pullResponseDuration;

  /// Touch rim thickness in logical pixels, independent of its opacity.
  final double rimWidth;

  /// Return with an underdamped spring, including a small compression rebound.
  final bool bounceOnRelease;

  @override
  Widget build(BuildContext context) {
    if (roleUi.enableTouchFeedback) {
      return _AnimatedTouchReactiveSurface(surface: this);
    }

    final child = this.child ?? builder!(context, const SizedBox.shrink());
    final panel = ColoredBox(
      color: color ?? Colors.transparent,
      child: Material(type: MaterialType.transparency, child: child),
    );
    if (!clipChild) return panel;
    return _TouchShape.resolve(child, borderRadius, context).clip(panel);
  }
}

// ───────── Shape inference ─────────

class _TouchShape {
  const _TouchShape(this.radius) : circle = false;
  const _TouchShape.circle() : radius = _pill, circle = true;

  static const _pill = BorderRadius.all(Radius.circular(1e9));

  final BorderRadius radius;
  final bool circle;

  static _TouchShape resolve(
      Widget child,
      BorderRadiusGeometry? override,
      BuildContext context,
      ) {
    final direction = Directionality.of(context);
    BorderRadius resolved(BorderRadiusGeometry value) =>
        value.resolve(direction);

    if (override != null) return _TouchShape(resolved(override));
    if (child is CircleAvatar) return const _TouchShape.circle();
    if (child is ClipRRect && child.clipper == null) {
      return _TouchShape(resolved(child.borderRadius));
    }

    final decoration = _decorationOf(child);
    if (decoration is BoxDecoration) {
      if (decoration.shape == BoxShape.circle) {
        return const _TouchShape.circle();
      }
      return _TouchShape(
        resolved(decoration.borderRadius ?? BorderRadius.zero),
      );
    }

    final border = switch (decoration) {
      ShapeDecoration(:final shape) => shape,
      _ => child is Material ? child.shape : null,
    };
    final isCircle =
        border is CircleBorder ||
            (child is Material && child.type == MaterialType.circle);
    if (isCircle) return const _TouchShape.circle();

    return switch (border) {
      StadiumBorder() => const _TouchShape(_pill),
      RoundedRectangleBorder(:final borderRadius) =>
          _TouchShape(resolved(borderRadius)),
      _ => const _TouchShape(BorderRadius.zero),
    };
  }

  static Decoration? _decorationOf(Widget child) => switch (child) {
    Container(:final decoration, :final margin)
    when margin == null || margin == EdgeInsets.zero =>
    decoration,
    DecoratedBox(:final decoration) => decoration,
    _ => null,
  };

  Widget clip(Widget child) => circle
      ? ClipPath.shape(shape: const CircleBorder(), child: child)
      : ClipRRect(borderRadius: radius, child: child);
}

// ───────── Animated state ─────────

class _AnimatedTouchReactiveSurface extends StatefulWidget {
  const _AnimatedTouchReactiveSurface({required this.surface});

  final TouchReactiveSurface surface;

  @override
  State<_AnimatedTouchReactiveSurface> createState() =>
      _TouchReactiveSurfaceState();
}

class _TouchReactiveSurfaceState extends State<_AnimatedTouchReactiveSurface>
    with SingleTickerProviderStateMixin {
  static const _releaseDuration = 0.73;
  static const _tapPulseDuration = 0.26;
  static const _tapPulseAmplitude = 0.012;
  static const _touchResponse = 0.087;
  static const _idleResponse = 0.115;
  static const _glowDecay = 0.12;
  static const _snapDistance = 0.08;
  static const _releaseSpring = SpringDescription(mass: 1, stiffness: 420, damping: 17,);

  TouchReactiveSurface get surface => widget.surface;

  final _effect = ValueNotifier<_TouchEffect>(_rest);
  late final Ticker _ticker;
  ui.FragmentShader? _shader;
  Duration _lastTick = Duration.zero;

  int? _activePointer;
  Offset _touchOrigin = Offset.zero;
  Offset _initialPull = Offset.zero;
  Offset _targetPull = Offset.zero;
  bool _reduceMotion = false;
  SpringSimulation? _spring;
  _TouchEffect _springOrigin = _rest;
  double _springTime = 0;

  // ───────── Lifecycle ─────────

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);

    final program = _LightProgram.cached;
    program != null
        ? _shader = program.fragmentShader()
        : unawaited(_loadLighting());
  }

  Future<void> _loadLighting() async {
    final program = await _LightProgram.load();
    if (!mounted || program == null) return;
    setState(() => _shader = program.fragmentShader());
  }

  @override
  void dispose() {
    // Flutter can still dispatch events for a pointer that was already down.
    _activePointer = null;
    _ticker.dispose();
    _shader?.dispose();
    _effect.dispose();
    super.dispose();
  }

  // ───────── Pointer handling ─────────

  void _onDown(PointerDownEvent event) {
    if (_activePointer != null || (event.buttons & kPrimaryButton) == 0) return;
    _activePointer = event.pointer;
    _spring = null;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _touchOrigin = event.localPosition;
    _initialPull = _effect.value.pull;
    _onMove(event);
  }

  void _onMove(PointerEvent event) {
    if (event.pointer != _activePointer) return;

    final drag = (event.localPosition - _touchOrigin) * surface.pullSensitivity;
    final pull = _initialPull + drag * (_pullLimit / (145 + drag.distance));
    _targetPull = _limitLength(pull, _pullLimit);

    final base = _reduceMotion ? _rest : _effect.value;
    _effect.value = base.copyWith(
      globalPoint: event.position,
      glow: 1.0,
      release: 1.0,
    );
    if (!_reduceMotion) _startTicker();
  }

  void _release(PointerEvent event, {required bool ripple}) {
    if (event.pointer != _activePointer) return;
    _activePointer = null;
    _targetPull = Offset.zero;
    if (_reduceMotion) {
      _effect.value = _rest;
      return;
    }

    final current = _effect.value;
    _springTime = 0;
    _springOrigin = current;
    _spring = surface.bounceOnRelease
        ? SpringSimulation(_releaseSpring, 1, 0, 0)
        : null;
    _effect.value = ripple
        ? current.copyWith(globalPoint: event.position, release: 0.0)
        : current.copyWith(release: 1.0);
    _startTicker();
  }

  // ───────── Animation ─────────

  void _startTicker() {
    if (_ticker.isActive) return;
    _lastTick = Duration.zero;
    _ticker.start();
  }

  double get _pullSeconds {
    final time = surface.pullResponseDuration;
    return time == null
        ? 0.24 / surface.pullSensitivity
        : time.inMicroseconds / Duration.microsecondsPerSecond;
  }

  double _targetScale({required bool touching, required double release}) {
    if (touching) return surface.pressedScale;
    if (surface.bounceOnRelease) return 1.0;
    final tapProgress = (release * _releaseDuration / _tapPulseDuration).clamp(
      0.0,
      1.0,
    );
    return 1.0 + _tapPulseAmplitude * math.sin(math.pi * tapProgress);
  }

  Offset _snap(Offset value, Offset target) =>
      (value - target).distance < _snapDistance ? target : value;

  void _tick(Duration elapsed) {
    final delta =
        (elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastTick = elapsed;

    final current = _effect.value;
    final touching = _activePointer != null;
    final release = math.min(1.0, current.release + delta / _releaseDuration);
    final targetScale = _targetScale(touching: touching, release: release);
    final targetStretch = Offset(_targetPull.dx.abs(), _targetPull.dy.abs());

    final pose = !touching && _spring != null
        ? _stepSpring(delta)
        : _stepFollow(
      current,
      delta,
      touching: touching,
      targetStretch: targetStretch,
      targetScale: targetScale,
    );

    var glow = touching ? 1.0 : current.glow * math.exp(-delta / _glowDecay);
    if (glow < 0.003) glow = 0.0;

    _effect.value = (
    globalPoint: current.globalPoint,
    pull: pose.pull,
    stretch: pose.stretch,
    scale: pose.scale,
    glow: glow,
    release: release,
    );

    final settled =
        pose.pull == _targetPull &&
            pose.stretch == targetStretch &&
            pose.scale == targetScale &&
            _spring == null &&
            (touching || (glow == 0 && release == 1));
    if (settled) _ticker.stop();
  }

  /// Quay về trạng thái nghỉ bằng lò xo underdamped.
  _Pose _stepSpring(double delta) {
    final spring = _spring!;
    _springTime += delta;
    if (spring.isDone(_springTime)) {
      _spring = null;
      return (pull: Offset.zero, stretch: Offset.zero, scale: 1.0);
    }
    final factor = spring.x(_springTime);
    return (
    pull: _springOrigin.pull * factor,
    stretch: _springOrigin.stretch * factor,
    scale: 1 + (_springOrigin.scale - 1) * factor,
    );
  }

  /// Bám theo mục tiêu (ngón tay hoặc vị trí nghỉ) bằng làm mượt theo hàm mũ.
  _Pose _stepFollow(
      _TouchEffect current,
      double delta, {
        required bool touching,
        required Offset targetStretch,
        required double targetScale,
      }) {
    final response =
        1 - math.exp(-delta / (touching ? _touchResponse : _idleResponse));
    final pullResponse = touching
        ? 1 - math.exp(-delta / _pullSeconds)
        : response;

    final pull = Offset.lerp(current.pull, _targetPull, pullResponse)!;
    final stretch = surface.bounceOnRelease
        ? Offset.lerp(current.stretch, targetStretch, pullResponse)!
        : Offset(pull.dx.abs(), pull.dy.abs());
    final scale = ui.lerpDouble(current.scale, targetScale, response)!;

    return (
    pull: _snap(pull, _targetPull),
    stretch: _snap(stretch, targetStretch),
    scale: (scale - targetScale).abs() < 0.0003 ? targetScale : scale,
    );
  }

  // ───────── Build ─────────

  @override
  Widget build(BuildContext context) {
    final shape = _TouchShape.resolve(
      surface.child ?? const SizedBox.shrink(),
      surface.borderRadius,
      context,
    );
    final panel = ColoredBox(
      color: surface.color ?? Colors.transparent,
      child: _buildLayers(context, shape),
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: (event) => _release(event, ripple: true),
      onPointerCancel: (event) => _release(event, ripple: false),
      child: ValueListenableBuilder<_TouchEffect>(
        valueListenable: _effect,
        builder: _buildTransformed,
        child: surface.clipChild ? shape.clip(panel) : panel,
      ),
    );
  }

  Widget _buildTransformed(
      BuildContext context,
      _TouchEffect effect,
      Widget? child,
      ) {
    return FractionalTranslation(
      translation: effect.pull * (surface.maxStretch / _pullLimit / 2),
      child: Transform(
        alignment: Alignment.center,
        transform: _panelTransform(effect, surface.maxStretch),
        child: child,
      ),
    );
  }

  Widget _buildLayers(BuildContext context, _TouchShape shape) {
    final builder = surface.builder;
    if (builder != null) {
      final lighting = shape.clip(_buildLighting(context, shape));
      return Material(
        type: MaterialType.transparency,
        child: builder(context, lighting),
      );
    }
    final material = Material(
      type: MaterialType.transparency,
      child: surface.child,
    );
    final content = surface.clipChild
        ? RepaintBoundary(child: material)
        : material;
    final lighting = _buildLighting(context, shape);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (surface.foregroundLighting) content,
        Positioned.fill(
          child: surface.clipChild ? lighting : shape.clip(lighting),
        ),
        if (!surface.foregroundLighting) content,
      ],
    );
  }

  Widget _buildLighting(BuildContext context, _TouchShape shape) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final pixelRatio = View.of(context).devicePixelRatio;

    return IgnorePointer(
      child: RepaintBoundary(
        child: Builder(
          builder: (paintContext) => CustomPaint(
            painter: _TouchLighting(
              _effect,
              _shader,
              paintContext: paintContext,
              borderRadius: shape.radius,
              circle: shape.circle,
              strength: surface.glowOpacity ?? (dark ? 0.12 : 0.63),
              rimStrength: surface.rimOpacity ?? (dark ? 0.14 : 1.0),
              rimWidth: surface.rimWidth,
              pixelRatio: pixelRatio,
            ),
            willChange: true,
          ),
        ),
      ),
    );
  }
}

// ───────── Lighting painter ─────────

class _TouchLighting extends CustomPainter {
  _TouchLighting(
      this.effect,
      this.shader, {
        required this.paintContext,
        required this.borderRadius,
        required this.circle,
        required this.strength,
        required this.rimStrength,
        required this.rimWidth,
        required this.pixelRatio,
      }) : super(repaint: effect);

  static final _waveStops = List<double>.generate(13,
        (index) => index / 12,
    growable: false,
  );

  final ValueNotifier<_TouchEffect> effect;
  final ui.FragmentShader? shader;
  final BuildContext paintContext;
  final BorderRadius borderRadius;
  final bool circle;
  final double strength;
  final double rimStrength;
  final double rimWidth;
  final double pixelRatio;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    if (!circle) {
      _paintLighting(canvas, size, Offset.zero);
      return;
    }
    final bounds = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.shortestSide / 2,
    );
    canvas.save();
    canvas.translate(bounds.left, bounds.top);
    _paintLighting(canvas, bounds.size, bounds.topLeft);
    canvas.restore();
  }

  void _paintLighting(Canvas canvas, Size size, Offset origin) {
    final frame = effect.value;
    if ((frame.glow == 0 && frame.release == 1) || size.isEmpty) return;

    final point = _contactPoint(frame, size, origin);
    final radius = math.max(122.0, size.longestSide * 0.58);

    final lighting = shader;
    if (lighting != null) {
      _paintShader(canvas, lighting, size, frame, point, radius);
      return;
    }

    // Canvas fallback khi shader không khả dụng.
    if (frame.glow > 0) {
      _paintGlow(canvas, frame, point, radius);
      final bounds = Offset.zero & size;
      if (!bounds.deflate(52).contains(point)) {
        _paintRim(canvas, frame, point, bounds);
      }
    }
    _paintRipple(canvas, frame, point, radius);
  }

  /// Dùng transform hiện tại để panel trượt/giãn vẫn bám theo điểm chạm.
  /// Điểm chạm nằm ngoài panel sẽ được chiếu về mép để cả hai ánh sáng còn thấy.
  Offset _contactPoint(_TouchEffect frame, Size size, Offset origin) {
    final center = size.center(Offset.zero);
    final paintBox = paintContext.findRenderObject()! as RenderBox;
    final contact = paintBox.globalToLocal(frame.globalPoint) - origin - center;
    final extent = math.max(
      1.0,
      math.max(contact.dx.abs() / center.dx, contact.dy.abs() / center.dy),
    );
    return center + contact / extent;
  }

  void _paintShader(
      Canvas canvas,
      ui.FragmentShader lighting,
      Size size,
      _TouchEffect frame,
      Offset point,
      double radius,
      ) {
    lighting
      ..setFloat(0, point.dx)
      ..setFloat(1, point.dy)
      ..setFloat(2, radius)
      ..setFloat(3, frame.glow)
      ..setFloat(4, frame.release)
      ..setFloat(5, strength)
      ..setFloat(6, size.width)
      ..setFloat(7, size.height)
      ..setFloat(8, borderRadius.topLeft.x)
      ..setFloat(9, borderRadius.topRight.x)
      ..setFloat(10, borderRadius.bottomLeft.x)
      ..setFloat(11, borderRadius.bottomRight.x)
      ..setFloat(12, rimStrength)
      ..setFloat(13, rimWidth)
      ..setFloat(14, pixelRatio);
    canvas.drawRect(Offset.zero & size, _paint..shader = lighting);
  }

  void _paintGlow(
      Canvas canvas,
      _TouchEffect frame,
      Offset point,
      double radius,
      ) {
    final alpha = strength * frame.glow;
    _paint.shader = ui.Gradient.radial(
      point,
      radius * 1.6,
      [
        Colors.white.withValues(alpha: alpha),
        Colors.white.withValues(alpha: alpha * 0.48),
        Colors.white.withValues(alpha: alpha * 0.09),
        const Color(0x00FFFFFF),
      ],
      const [0.0, 0.34, 0.68, 1.0],
    );
    canvas.drawCircle(point, radius * 1.6, _paint);
  }

  void _paintRim(
      Canvas canvas,
      _TouchEffect frame,
      Offset point,
      Rect bounds,
      ) {
    final rimAlpha = frame.glow * rimStrength;
    final highlight = Colors.white.withValues(alpha: rimAlpha);
    _paint
      ..shader = ui.Gradient.radial(
        point,
        160,
        [
          highlight,
          highlight,
          Colors.white.withValues(alpha: 0.81 * rimAlpha),
          Colors.white.withValues(alpha: 0.42 * rimAlpha),
          Colors.white.withValues(alpha: 0.10 * rimAlpha),
          const Color(0x00FFFFFF),
        ],
        const [0.0, 0.375, 0.55, 0.72, 0.88, 1.0],
      )
      ..style = PaintingStyle.stroke
      ..strokeWidth = rimWidth;
    canvas.drawRRect(
      borderRadius.toRRect(bounds).deflate(rimWidth / 2),
      _paint,
    );
    _paint.style = PaintingStyle.fill;
  }

  void _paintRipple(
      Canvas canvas,
      _TouchEffect frame,
      Offset point,
      double radius,
      ) {
    final age = frame.release;
    if (age <= 0 || age >= 1) return;

    final crest = radius * (0.08 + 1.85 * age);
    final width = radius * (0.54 + 0.48 * age);
    final outer = crest + width * 2.5;
    final peak = strength * 0.65 * math.min(age * 10, 1.0) * (1 - age);

    final colors = [
      for (var sample = 0; sample < 12; sample++)
        Colors.white.withValues(
          alpha:
          peak *
              math.pow(
                2,
                -1.65 * math.pow((outer * sample / 12 - crest) / width, 2),
              ),
        ),
      const Color(0x00FFFFFF),
    ];
    _paint.shader = ui.Gradient.radial(point, outer, colors, _waveStops);
    canvas.drawCircle(point, outer, _paint);
  }

  @override
  bool shouldRepaint(_TouchLighting oldDelegate) =>
      circle != oldDelegate.circle ||
          pixelRatio != oldDelegate.pixelRatio ||
          strength != oldDelegate.strength ||
          rimStrength != oldDelegate.rimStrength ||
          rimWidth != oldDelegate.rimWidth ||
          borderRadius != oldDelegate.borderRadius ||
          shader != oldDelegate.shader ||
          effect != oldDelegate.effect;
}
