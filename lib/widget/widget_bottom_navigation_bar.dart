import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:core_bloc/common/liquid_backdrop_sampler.dart';
import 'package:core_bloc/common/sampled_backdrop_layer.dart';
import 'package:core_bloc/core_bloc.dart';
import 'package:core_bloc/overlay/touch_reactive_surface.dart';
import 'package:flutter/material.dart';

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ChangeNotifier, listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart' show Ticker, TickerProvider;
import 'package:flutter/gestures.dart' show kPrimaryButton;

enum WidgetBottomNavigationBarType { classic, liquidGlass }

typedef _ItemBuilder = Widget Function(
  BuildContext context,
  int index,
  double position,
  RRect selection,
  double glassStrength,
);

/// Hệ số co giãn của một trục (cột 0 cho X, cột 4 cho Y) từ ma trận thế giới.
double _axisScale(Float64List m, int start) =>
    math.sqrt(m[start] * m[start] + m[start + 1] * m[start + 1]);

// ───────── Public widget ─────────

class WidgetBottomNavigationBar extends StatelessWidget {
  final List<BottomNavigationBarItem> items;
  final int currentIndex;
  final ValueChanged<int>? onTap;
  final Color? backgroundColor;

  /// Tint of the liquid glass; [backgroundColor] only paints the classic bar.
  /// Its opacity sets how much of the page shows through. Defaults to a
  /// slightly darkened [ColorScheme.surface] at 60% in light themes and a
  /// faint grey in dark themes.
  final Color? glassColor;

  /// Gaussian blur of the page behind the liquid bar, in logical pixels. Zero
  /// is clear glass.
  final double backgroundBlur;

  /// Gaussian blur behind the resting liquid highlight, in logical pixels.
  /// Icons and labels stay sharp. It clears while the highlight is lifted.
  final double highlightBlur;

  final Color? selectedItemColor;
  final Color? unselectedItemColor;
  final BottomNavigationBarType? type;
  final double? elevation;
  final bool? showSelectedLabels;
  final bool? showUnselectedLabels;
  final double iconSize;
  final double selectedFontSize;
  final double unselectedFontSize;
  final TextStyle? selectedLabelStyle;
  final TextStyle? unselectedLabelStyle;

  const WidgetBottomNavigationBar({
    super.key,
    required this.items,
    this.currentIndex = 0,
    this.onTap,
    this.backgroundColor,
    this.glassColor,
    this.backgroundBlur = 1.0,
    this.highlightBlur = 0.0,
    this.selectedItemColor,
    this.unselectedItemColor,
    this.type,
    this.elevation = 0,
    this.showSelectedLabels,
    this.showUnselectedLabels,
    this.iconSize = 24.0,
    this.selectedFontSize = 14.0,
    this.unselectedFontSize = 12.0,
    this.selectedLabelStyle,
    this.unselectedLabelStyle,
  }) : assert(backgroundBlur >= 0 && backgroundBlur < double.infinity),
       assert(highlightBlur >= 0 && highlightBlur < double.infinity);

  @override
  Widget build(BuildContext context) {
    return switch (roleUi.bottomNavigationBarType) {
      WidgetBottomNavigationBarType.classic => _buildClassic(),
      WidgetBottomNavigationBarType.liquidGlass => _buildLiquidGlass(context),
    };
  }

  // ───────── Classic ─────────

  static BottomNavigationBarItem _withEmptyLabel(BottomNavigationBarItem item) {
    return BottomNavigationBarItem(
      icon: item.icon,
      activeIcon: item.activeIcon,
      label: item.label ?? '',
      backgroundColor: item.backgroundColor,
      tooltip: '',
    );
  }

  Widget _buildClassic() {
    final hasAnyLabel = items.any((item) => item.label != null);

    return Theme(
      data: Theme.of(coreNavigatorKey.currentContext!)
          .copyWith(highlightColor: Colors.transparent),
      child: BottomNavigationBar(
        items: items.map(_withEmptyLabel).toList(growable: false),
        currentIndex: currentIndex,
        onTap: onTap,
        backgroundColor: backgroundColor,
        selectedItemColor: selectedItemColor,
        unselectedItemColor: unselectedItemColor,
        type: type ?? BottomNavigationBarType.fixed,
        elevation: elevation,
        showSelectedLabels: showSelectedLabels ?? hasAnyLabel,
        showUnselectedLabels: showUnselectedLabels ?? hasAnyLabel,
        iconSize: iconSize,
        selectedFontSize: selectedFontSize,
        unselectedFontSize: unselectedFontSize,
        selectedLabelStyle: selectedLabelStyle,
        unselectedLabelStyle: unselectedLabelStyle,
      ),
    );
  }

  // ───────── Liquid glass ─────────

  Widget _buildLiquidGlass(BuildContext context) {
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: LayoutBuilder(builder: _buildLiquidSurface),
      ),
    );
  }

  Widget _buildLiquidSurface(BuildContext context, BoxConstraints constraints) {
    final hasLabels = Iterable<int>.generate(items.length)
        .any((index) => _showLiquidLabel(context, index));
    final barTheme = Theme.of(context).bottomNavigationBarTheme;
    final selectedSize =
        (selectedLabelStyle ?? barTheme.selectedLabelStyle)?.fontSize ??
        selectedFontSize;
    final unselectedSize =
        (unselectedLabelStyle ?? barTheme.unselectedLabelStyle)?.fontSize ??
        unselectedFontSize;
    final labelHeight = MediaQuery.textScalerOf(context)
        .scale(math.max(selectedSize, unselectedSize));
    final height = hasLabels
        ? math.max(58.0, iconSize + labelHeight + 24)
        : math.max(54.0, iconSize + 24);
    final itemWidth = hasLabels ? 112.0 : 96.0;
    final width = math.min(items.length * itemWidth, constraints.maxWidth);

    return _LiquidNavigationSurface(
      width: width,
      height: height,
      itemCount: items.length,
      currentIndex: currentIndex,
      onTap: onTap,
      enableTouchFeedback: roleUi.enableTouchFeedback,
      itemBuilder: (context, index, position, selection, glassStrength) =>
          _buildLiquidItem(
            context,
            index,
            height,
            position,
            selection,
            glassStrength,
          ),
      background: _buildGlassBackground(context),
      highlightBlur: highlightBlur,
      tint: _glassTint(context),
    );
  }

  Color _glassTint(BuildContext context) {
    final theme = Theme.of(context);
    return glassColor ??
        (theme.brightness == Brightness.light
            // Slightly below white, leaving room for the touch light to lift it.
            ? Color.lerp(
                theme.colorScheme.surface,
                Colors.black,
                0.11,
              )!.withValues(alpha: 0.6)
            : const Color(0x2AD9D9D9));
  }

  Widget _buildGlassBackground(BuildContext context) {
    return WidgetLiquidGlass(
      tint: _glassTint(context),
      enableTouchFeedback: false,
      blur: backgroundBlur,
      lightRimIntensity: 0.02,
      darkRimIntensity: 0.12,
      borderRadius: BorderRadius.circular(100),
      child: const SizedBox.expand(),
    );
  }

  bool _showLiquidLabel(BuildContext context, int index, [int? selectedIndex]) {
    if (items[index].label?.isNotEmpty != true) return false;

    final barTheme = Theme.of(context).bottomNavigationBarTheme;
    final selected = index == (selectedIndex ?? currentIndex);
    return selected
        ? showSelectedLabels ?? barTheme.showSelectedLabels ?? true
        : showUnselectedLabels ?? barTheme.showUnselectedLabels ?? true;
  }

  ({Color active, Color inactive}) _itemColors(BuildContext context) {
    final theme = Theme.of(context);
    final barTheme = theme.bottomNavigationBarTheme;
    return (
      active:
          selectedItemColor ??
          barTheme.selectedItemColor ??
          theme.colorScheme.primary,
      inactive:
          unselectedItemColor ??
          barTheme.unselectedItemColor ??
          theme.colorScheme.onSurfaceVariant,
    );
  }

  Widget _buildLiquidItem(
    BuildContext context,
    int index,
    double height,
    double position,
    RRect selection,
    double glassStrength,
  ) {
    final item = items[index];
    final selectedIndex = position.round();
    final progress = (1 - (position - index).abs()).clamp(0.0, 1.0);
    final colors = _itemColors(context);
    final showLabel = _showLiquidLabel(context, index, selectedIndex);

    return Builder(
      builder: (itemContext) => Semantics(
        selected: index == selectedIndex,
        button: true,
        onTap: onTap == null ? null : () => onTap!(index),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _buildItemColumn(
                itemContext,
                item,
                selection,
                glassStrength,
                progress,
                colors,
                showLabel,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildItemColumn(
    BuildContext itemContext,
    BottomNavigationBarItem item,
    RRect selection,
    double glassStrength,
    double progress,
    ({Color active, Color inactive}) colors,
    bool showLabel,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _NavigationIconReveal(
          itemContext: itemContext,
          selection: selection,
          glassStrength: glassStrength,
          icon: item.icon,
          activeIcon: item.activeIcon,
          iconSize: iconSize,
          inactiveColor: colors.inactive,
          activeColor: colors.active,
          progress: progress,
        ),
        if (showLabel) ...[
          const SizedBox(height: 4),
          _NavigationContentReveal(
            itemContext: itemContext,
            selection: selection,
            glassStrength: glassStrength,
            progress: progress,
            activeChild: _buildLiquidLabel(
              itemContext,
              item.label!,
              colors.active,
              progress,
              isActive: true,
            ),
            child: _buildLiquidLabel(
              itemContext,
              item.label!,
              colors.inactive,
              progress,
              isActive: false,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildLiquidLabel(
    BuildContext context,
    String label,
    Color color,
    double progress, {
    required bool isActive,
  }) {
    final theme = Theme.of(context);
    final barTheme = theme.bottomNavigationBarTheme;
    final rawSelectedStyle = selectedLabelStyle ?? barTheme.selectedLabelStyle;
    final rawUnselectedStyle =
        unselectedLabelStyle ?? barTheme.unselectedLabelStyle;

    final selectedSize = rawSelectedStyle?.fontSize ?? selectedFontSize;
    final unselectedSize = rawUnselectedStyle?.fontSize ?? unselectedFontSize;

    final resolvedColor = isActive
        ? (selectedItemColor ??
              barTheme.selectedItemColor ??
              rawSelectedStyle?.color ??
              color)
        : (unselectedItemColor ??
              barTheme.unselectedItemColor ??
              rawUnselectedStyle?.color ??
              color);

    final baseUnselected = (rawUnselectedStyle ?? const TextStyle()).copyWith(
      fontSize: unselectedSize,
    );
    final baseSelected = (rawSelectedStyle ?? const TextStyle()).copyWith(
      fontSize: selectedSize,
    );
    final lerpedStyle =
        TextStyle.lerp(baseUnselected, baseSelected, progress) ??
        const TextStyle();

    return Text(
      label,
      maxLines: 1,
      softWrap: false,
      style: lerpedStyle.copyWith(color: resolvedColor),
    );
  }
}

// ───────── Icon / label reveal ─────────

/// Reveal the active glyph spatially, before the glass samples the menu.
/// Both glyphs retain the same layout; crossing the midpoint never swaps them.
class _NavigationIconReveal extends StatelessWidget {
  const _NavigationIconReveal({
    required this.itemContext,
    required this.selection,
    required this.glassStrength,
    required this.icon,
    required this.activeIcon,
    required this.iconSize,
    required this.inactiveColor,
    required this.activeColor,
    required this.progress,
  });

  final BuildContext itemContext;
  final RRect selection;
  final double glassStrength;
  final Widget icon;
  final Widget activeIcon;
  final double iconSize;
  final Color inactiveColor;
  final Color activeColor;
  final double progress;

  /// A shared subtree (including nested GlobalKeys) may only be mounted once.
  /// A plain Icon is safe to paint twice, with both themes and masks.
  bool get _mountsOnce =>
      identical(icon, activeIcon) && (icon is! Icon || icon.key is GlobalKey);

  Widget _themed(Widget child, Color? color) => IconTheme(
    data: IconThemeData(size: iconSize, color: color),
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    if (_mountsOnce) {
      return _LensMagnifier(
        itemContext: itemContext,
        center: selection.center,
        strength: glassStrength * progress,
        child: _themed(icon, Color.lerp(inactiveColor, activeColor, progress)),
      );
    }
    return _NavigationContentReveal(
      itemContext: itemContext,
      selection: selection,
      glassStrength: glassStrength,
      progress: progress,
      activeChild: _themed(activeIcon, activeColor),
      child: _themed(icon, inactiveColor),
    );
  }
}

class _NavigationContentReveal extends StatelessWidget {
  const _NavigationContentReveal({
    required this.itemContext,
    required this.selection,
    required this.glassStrength,
    required this.progress,
    required this.child,
    required this.activeChild,
  });

  final BuildContext itemContext;
  final RRect selection;
  final double glassStrength;
  final double progress;
  final Widget child;
  final Widget activeChild;

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: Alignment.center,
      children: [_buildPart(child, false), _buildPart(activeChild, true)],
    );
  }

  Widget _buildPart(Widget child, bool inside) {
    return ExcludeSemantics(
      excluding: inside ? progress < 0.5 : progress >= 0.5,
      child: Builder(
        builder: (iconContext) => ClipPath(
          clipper: _NavigationIconClipper(
            itemContext: itemContext,
            iconContext: iconContext,
            selection: selection,
            inside: inside,
          ),
          child: inside
              ? _LensMagnifier(
                  itemContext: itemContext,
                  center: selection.center,
                  strength: glassStrength,
                  child: child,
                )
              : child,
        ),
      ),
    );
  }
}

class _NavigationIconClipper extends CustomClipper<Path> {
  const _NavigationIconClipper({
    required this.itemContext,
    required this.iconContext,
    required this.selection,
    required this.inside,
  });

  final BuildContext itemContext;
  final BuildContext iconContext;
  final RRect selection;
  final bool inside;

  @override
  Path getClip(Size size) {
    final itemBox = itemContext.findRenderObject()! as RenderBox;
    // Most items are outside the moving lens. Skip matrix inversion and
    // path subtraction for both their glyph and label.
    if (!selection.outerRect.overlaps(Offset.zero & itemBox.size)) {
      return inside ? Path() : (Path()..addRect(Offset.zero & size));
    }
    final iconBox = iconContext.findRenderObject()! as RenderBox;
    final itemToIcon = Matrix4.inverted(iconBox.getTransformTo(itemBox));
    final aperture = (Path()..addRRect(selection)).transform(
      itemToIcon.storage,
    );

    if (inside) return aperture;
    return Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      aperture,
    );
  }

  @override
  bool shouldReclip(_NavigationIconClipper oldClipper) => true;
}

/// Enlarges the content seen through the lifted lens. Like on iOS, each item
/// grows about its own centre, so icons stay in line with their part outside
/// the glass. Only painting changes, not layout or hit testing.
class _LensMagnifier extends SingleChildRenderObjectWidget {
  const _LensMagnifier({
    required this.itemContext,
    required this.center,
    required this.strength,
    required super.child,
  });

  final BuildContext itemContext;

  /// Lens centre in the coordinates of the item.
  final Offset center;
  final double strength;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLensMagnifier(itemContext, center, strength);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLensMagnifier renderObject,
  ) => renderObject.update(itemContext, center, strength);
}

class _RenderLensMagnifier extends RenderProxyBox {
  _RenderLensMagnifier(this._itemContext, this._center, this._strength);

  // Size of icons and labels in the fully lifted lens, relative to rest.
  static const _contentZoom = 1.12;

  BuildContext _itemContext;
  Offset _center;
  double _strength;

  void update(BuildContext itemContext, Offset center, double strength) {
    if (_itemContext == itemContext &&
        _center == center &&
        _strength == strength) {
      return;
    }
    _itemContext = itemContext;
    _center = center;
    _strength = strength;
    markNeedsPaint();
  }

  Matrix4 _transform() {
    final itemBox = _itemContext.findRenderObject()! as RenderBox;
    final lens = globalToLocal(_center, ancestor: itemBox);
    final item = globalToLocal(
      itemBox.size.center(Offset.zero),
      ancestor: itemBox,
    );
    final zoom = 1 + (_contentZoom - 1) * _strength;
    // The lens shrinks everything it refracts about its centre, which bends
    // the bar's edge inward. Undo that here, or the content would shrink too.
    final undo = 1 / _RenderNavigationGlass._bodyScale(_strength);
    return Matrix4.identity()
      ..translateByDouble(lens.dx, lens.dy, 0, 1)
      ..scaleByDouble(undo, undo, 1, 1)
      ..translateByDouble(item.dx - lens.dx, item.dy - lens.dy, 0, 1)
      ..scaleByDouble(zoom, zoom, 1, 1)
      ..translateByDouble(-item.dx, -item.dy, 0, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_strength == 0) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      _transform(),
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_strength != 0) transform.multiply(_transform());
  }
}

// ───────── Motion ─────────

/// One clock for position and deformation. Updating the destination never
/// resets position, shape, or their velocities, including while being grabbed.
///
/// The highlight behaves like a mass of liquid with two edges:
/// * the leading edge (front, along the travel direction) rides the position;
/// * the trailing edge is a second mass tied to it by a critically damped
///   spring, pushed by the inertial force −acceleration. Speeding up leaves it
///   behind (longer); braking lets it keep coming (shorter, and taller to keep
///   volume). Critical damping returns it once, with no overshoot or rebound.
/// Edges are logical (index order); the surface mirrors them for RTL.
class _LiquidNavigationMotion extends ChangeNotifier {
  _LiquidNavigationMotion({
    required TickerProvider vsync,
    required double position,
    required double maximum,
  }) : _maximum = math.max(0.0, maximum),
       _position = _LiquidSpring(position),
       _target = position {
    _ticker = vsync.createTicker(_tick);
  }

  // Angular frequencies (rad/s): higher values follow/settle sooner.
  // Travel is critically damped: it glides in and stops without overshoot.
  static const _tapFrequency = 16.0;
  static const _dragFrequency = 90.0;

  // Material.
  static const _pressFrequency = 36.0;
  static const _releaseFrequency = 12.0;
  static const _dispersionReleaseFrequency = 40.0;
  static const _opticsReleaseFrequency = 22.0;

  // Lens size (geometry only), critically damped: no pop-and-settle.
  static const _sizePressFrequency = 18.0;
  static const _sizeReleaseFrequency = 11.0;

  // Trailing edge: frequency sets how quickly it reacts and recovers
  // (~0.85 s from a hard stop back to rest); inertia scales the push.
  static const _edgeFrequency = 12.0;
  static const _inertia = 1.0;
  static const _accelerationSmoothing = 0.012;

  // Which edge trails is remembered from the last real motion, so the
  // recovery after a stop stays one-sided instead of drifting to the centre.
  static const _directionRate = 200.0;
  static const _directionSpeed = 0.3;

  // Soft limits on the total change of width, in item widths.
  static const _maxStretch = 0.30;
  static const _maxSquash = 0.22;

  // Height follows width: stretching thins it slightly; braking piles the
  // liquid up, so squashing grows the height more than area alone would.
  static const _thinningWhenStretched = 0.35;
  static const _swellWhenSquashed = 1.5;

  static const _edgeOvershoot = 0.08;

  late final Ticker _ticker;
  final _LiquidSpring _position;
  final _LiquidSpring _startEdge = _LiquidSpring(0);
  final _LiquidSpring _endEdge = _LiquidSpring(0);
  final _LiquidSpring _pressure = _LiquidSpring(0);
  final _LiquidSpring _size = _LiquidSpring(0);
  final _LiquidSpring _dispersionMotion = _LiquidSpring(0);
  final _LiquidSpring _glass = _LiquidSpring(0);
  double _maximum;
  double _target;
  double _acceleration = 0;
  // +1: moving toward higher indices (start edge trails), −1: the reverse.
  double _direction = 0;
  bool _animated = true;
  bool _dragging = false;
  double _pressureTarget = 0;
  bool _finishTap = false;
  Duration _lastTick = Duration.zero;

  double get position {
    // Let the spring retain its momentum at an end item. A soft, bounded
    // excursion replaces the hard position/velocity reset at the bar's edge.
    if (_maximum == 0) return 0;
    final value = _position.value;
    if (value < 0) {
      return -_edgeOvershoot * (1 - math.exp(value / _edgeOvershoot));
    }
    if (value > _maximum) {
      return _maximum +
          _edgeOvershoot * (1 - math.exp((_maximum - value) / _edgeOvershoot));
    }
    return value;
  }

  double get target => _target;
  double get pressure => _pressure.value.clamp(0.0, 1.0);

  /// Geometry progress of the lens size (inset and pressed scale).
  double get sizeProgress => _size.value.clamp(0.0, 1.0);
  double get glassStrength => _glass.value.clamp(0.0, 1.0);
  double get dispersionProgress => _dispersionMotion.value.clamp(0.0, 1.0);
  bool get _nearDestination =>
      (_position.value - _target).abs() < 0.10 &&
      _position.velocity.abs() < 2.5;

  /// Edge displacements in item widths, in logical index order. A positive
  /// value moves that edge toward higher indices. The total width change is
  /// soft-limited while keeping the ratio between the two edges.
  ({double start, double end}) get edges {
    final start = _startEdge.value;
    final end = _endEdge.value;
    final strain = end - start;
    if (strain.abs() < 1e-9) return (start: start, end: end);
    final limited = strain > 0
        ? _maxStretch * _tanh(strain / _maxStretch)
        : -_maxSquash * _tanh(-strain / _maxSquash);
    final factor = limited / strain;
    return (start: start * factor, end: end * factor);
  }

  /// Width relative to rest (1 + change in item widths).
  double get scaleX {
    final e = edges;
    return 1 + e.end - e.start;
  }

  double get scaleY {
    final width = scaleX;
    final exponent = width > 1 ? _thinningWhenStretched : _swellWhenSquashed;
    return math.pow(width, -exponent).toDouble();
  }

  static double _tanh(double x) {
    final e = math.exp(-2 * x.abs());
    return x.sign * (1 - e) / (1 + e);
  }

  bool get _atRest =>
      (_position.value - _target).abs() < 0.0001 * math.max(_maximum, 1.0) &&
      !_finishTap &&
      (_pressure.value - _pressureTarget).abs() < 0.0002 &&
      _pressure.velocity.abs() < 0.001 &&
      (_size.value - _pressureTarget).abs() < 0.0002 &&
      _size.velocity.abs() < 0.001 &&
      (_dispersionMotion.value - _pressureTarget).abs() < 0.0002 &&
      _dispersionMotion.velocity.abs() < 0.001 &&
      (_glass.value - _pressureTarget).abs() < 0.0002 &&
      _glass.velocity.abs() < 0.001 &&
      _position.velocity.abs() < 0.001 &&
      _acceleration.abs() < 0.01 &&
      _startEdge.value.abs() < 0.0002 &&
      _startEdge.velocity.abs() < 0.002 &&
      _endEdge.value.abs() < 0.0002 &&
      _endEdge.velocity.abs() < 0.002;

  void configure({required double maximum, required bool animated}) {
    _maximum = math.max(0.0, maximum);
    _animated = animated;
  }

  void snapTo(double position) {
    _target = position.clamp(0.0, _maximum);
    _finishTap = false;
    _dragging = false;
    _pressureTarget = 0;
    _settle();
    notifyListeners();
  }

  void follow(double position, {bool dragging = false}) {
    if (!_animated) {
      snapTo(position);
      return;
    }
    _target = position.clamp(0.0, _maximum);
    _dragging = dragging;
    _wake();
  }

  void press() {
    if (!_animated) return;
    // A fresh lens starts with its usual spectrum. Re-pressing a visible lens
    // keeps the current spectral value and velocity instead of flashing it on.
    if (glassStrength == 0) _dispersionMotion.reset(1);
    _finishTap = false;
    _pressureTarget = 1;
    _wake();
  }

  void release({bool finishTravel = false}) {
    if (!_animated) return;
    _dragging = false;
    _finishTap = finishTravel;
    _pressureTarget = finishTravel ? 1 : 0;
    if (!finishTravel && glassStrength == 0) _dispersionMotion.reset(0);
    _wake();
  }

  void _wake() {
    if (_atRest || _ticker.isActive) return;
    // Ticker starts at elapsed zero. Give the first painted frame one
    // physics substep so a quick tap already shows movement.
    _lastTick = const Duration(microseconds: -8333);
    _ticker.start();
  }

  /// Puts everything at rest on `_target` and stops the ticker.
  void _settle() {
    _position.reset(_target);
    _startEdge.reset(0);
    _endEdge.reset(0);
    _pressure.reset(_pressureTarget);
    _size.reset(_pressureTarget);
    _dispersionMotion.reset(_pressureTarget);
    _glass.reset(_pressureTarget);
    _acceleration = 0;
    _direction = 0;
    _ticker.stop();
  }

  void _tick(Duration elapsed) {
    var remaining =
        ((elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond)
        // A heavy destination frame must not skip the tap's travel.
        // Dragging still tracks the finger in real time.
        .clamp(0.0, _finishTap && !_nearDestination ? 1 / 30 : 1.0);
    _lastTick = elapsed;
    if (remaining == 0) return;

    // Bounded substeps keep the coupled inertial force consistent at 60/120Hz.
    // Each spring step itself is analytic and retains velocity.
    while (remaining > 0.000001) {
      final dt = math.min(remaining, 1 / 120);
      _advance(dt);
      remaining -= dt;
    }
    if (_atRest) _settle();
    notifyListeners();
  }

  void _advance(double dt) {
    final previousVelocity = _position.velocity;
    _position.advance(_target, _dragging ? _dragFrequency : _tapFrequency, dt);
    final velocity = _position.velocity;
    _acceleration +=
        ((velocity - previousVelocity) / dt - _acceleration) *
        (1 - math.exp(-dt / _accelerationSmoothing));

    // Remember the travel direction while moving; hold it once stopped.
    if (velocity != 0) {
      final engagement = math.min(1.0, velocity.abs() / _directionSpeed);
      _direction +=
          (velocity.sign - _direction) *
          (1 - math.exp(-dt * _directionRate * engagement));
    }

    // Inertial force on the trailing mass, as its rest displacement.
    final push = -_inertia * _acceleration / (_edgeFrequency * _edgeFrequency);
    _startEdge.advance(push * (1 + _direction) / 2, _edgeFrequency, dt);
    _endEdge.advance(push * (1 - _direction) / 2, _edgeFrequency, dt);

    // Start relaxing during the final braking phase, overlapping the tail of
    // travel. A stationary tap still gets a visible, short press pulse.
    if (_finishTap && _nearDestination && _pressure.value >= 0.85) {
      _finishTap = false;
      _pressureTarget = 0;
    }
    // One clock and retained velocity keep re-pressing/retargeting continuous.
    final pressing = _pressureTarget == 1;
    _pressure.advance(
      _pressureTarget,
      pressing ? _pressFrequency : _releaseFrequency,
      dt,
    );
    _size.advance(
      _pressureTarget,
      pressing ? _sizePressFrequency : _sizeReleaseFrequency,
      dt,
    );
    _dispersionMotion.advance(
      _pressureTarget,
      pressing ? _pressFrequency : _dispersionReleaseFrequency,
      dt,
    );

    // Material and geometry relax together. Hold full optics at the start of
    // return, then ease them out over its remaining span, not an end threshold.
    // Advancing (rather than resetting) preserves velocity on interruption.
    final t = ((pressure - 0.1) / 0.8).clamp(0.0, 1.0);
    final glassTarget = pressing ? 1.0 : t * t * (3 - 2 * t);
    _glass.advance(
      glassTarget,
      pressing ? _pressFrequency : _opticsReleaseFrequency,
      dt,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }
}

/// Exact spring integration, preserving position/velocity when retargeted.
/// Every caller uses it critically damped: nothing overshoots or rebounds.
class _LiquidSpring {
  _LiquidSpring(this.value);

  double value;
  double velocity = 0;

  void advance(
    double target,
    double frequency,
    double dt, {
    double dampingRatio = 1,
  }) {
    final offset = value - target;
    if (dampingRatio < 1) {
      final decayRate = dampingRatio * frequency;
      final oscillation =
          frequency * math.sqrt(1 - dampingRatio * dampingRatio);
      final sine = math.sin(oscillation * dt);
      final cosine = math.cos(oscillation * dt);
      final momentum = (velocity + decayRate * offset) / oscillation;
      final decay = math.exp(-decayRate * dt);
      value = target + decay * (offset * cosine + momentum * sine);
      velocity =
          decay *
          ((oscillation * momentum - decayRate * offset) * cosine -
              (oscillation * offset + decayRate * momentum) * sine);
      return;
    }
    final momentum = velocity + frequency * offset;
    final decay = math.exp(-frequency * dt);
    value = target + (offset + momentum * dt) * decay;
    velocity = (velocity - frequency * momentum * dt) * decay;
  }

  void reset(double position) {
    value = position;
    velocity = 0;
  }
}

// ───────── Menu surface ─────────

// Menu interaction and optics are isolated from WidgetLiquidGlass.
class _LiquidNavigationSurface extends StatefulWidget {
  const _LiquidNavigationSurface({
    required this.width,
    required this.height,
    required this.itemCount,
    required this.currentIndex,
    required this.onTap,
    required this.enableTouchFeedback,
    required this.itemBuilder,
    required this.background,
    required this.highlightBlur,
    required this.tint,
  });

  final double width;
  final double height;
  final int itemCount;
  final int currentIndex;
  final ValueChanged<int>? onTap;
  final bool enableTouchFeedback;
  final _ItemBuilder itemBuilder;
  final Widget background;
  final double highlightBlur;

  /// Tint of [background]; sets the strength of the touch light.
  final Color tint;

  @override
  State<_LiquidNavigationSurface> createState() =>
      _LiquidNavigationSurfaceState();
}

class _LiquidNavigationSurfaceState extends State<_LiquidNavigationSurface>
    with SingleTickerProviderStateMixin {
  static const _highlightPressedScale = 1.112;
  // Extra width of the lifted lens: like on iOS it reaches past its own item,
  // which keeps a long label clear of the bent edge. At either end of the bar
  // only the inner side widens, so the lens stays on the screen.
  static const _lensExtraWidth = 12.0;
  // Extra height, for a clear gap between the lens and the bar inside it.
  static const _lensExtraHeight = 1.0;
  static const _selectionInset = 4.0;
  static const _tapDuration = Duration(milliseconds: 220);
  static const _dragSlop = 6.0;
  // Touch light over dark and over white glass. White light needs far more
  // strength to read on a bright surface; colors in between are interpolated.
  static const _darkGlow = 0.18;
  static const _brightGlow = 0.95;
  // iOS-like lift: faint, wide and only below. A negative spread pulls the
  // shadow inside the silhouette so nothing shows above or beside it, and no
  // dark band sits where the glass rim refracts just outside its edge.
  static const _menuShadows = [
    BoxShadow(
      color: Color(0x0F000000),
      blurRadius: 30,
      spreadRadius: -6,
      offset: Offset(0, 12),
    ),
  ];
  static const _lensShadows = [
    BoxShadow(
      color: Color(0x1A000000),
      blurRadius: 22,
      spreadRadius: -10,
      offset: Offset(0, 16),
    ),
  ];
  final _menuKey = GlobalKey();

  /// Inside the touch feedback, so it follows the bar's scale and stretch.
  final _barKey = GlobalKey();
  late final _LiquidNavigationMotion _motion;
  int? _pointer;
  Offset? _downPoint;
  Duration? _downTime;
  bool _dragging = false;
  bool _reducedMotion = false;

  bool get _motionEnabled =>
      widget.enableTouchFeedback && widget.onTap != null && !_reducedMotion;
  double get _itemWidth => widget.width / widget.itemCount;
  double get _maximum => math.max(0, widget.itemCount - 1).toDouble();

  double _highlightScale(double progress) =>
      1 + (_highlightPressedScale - 1) * progress;

  /// Mirrors an index for RTL. The mapping is symmetric, so it converts
  /// both ways between logical and physical order.
  double _mirror(BuildContext context, num index) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return (rtl ? widget.itemCount - 1 - index : index).toDouble();
  }

  // ───────── Lifecycle ─────────

  @override
  void initState() {
    super.initState();
    _motion = _LiquidNavigationMotion(
      vsync: this,
      position: widget.currentIndex.toDouble().clamp(0.0, _maximum),
      maximum: _maximum,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _configureMotion();
  }

  void _configureMotion({bool reset = false}) {
    _motion.configure(maximum: _maximum, animated: _motionEnabled);
    if (reset || !_motionEnabled) {
      _motion.snapTo(widget.currentIndex.toDouble());
    }
  }

  @override
  void didUpdateWidget(_LiquidNavigationSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    final geometryChanged =
        oldWidget.itemCount != widget.itemCount ||
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height;
    final indexChanged = oldWidget.currentIndex != widget.currentIndex;

    if (geometryChanged || widget.onTap == null || indexChanged) {
      if (_pointer != null) _motion.release();
      _clearPointer();
    }
    _configureMotion(reset: geometryChanged);
    if (!geometryChanged && indexChanged) {
      _motion.follow(widget.currentIndex.toDouble());
    }
  }

  @override
  void dispose() {
    _clearPointer();
    _motion.dispose();
    super.dispose();
  }

  // ───────── Pointer handling ─────────

  void _clearPointer() {
    _pointer = null;
    _downPoint = null;
    _downTime = null;
    _dragging = false;
  }

  double _positionAt(Offset globalPoint) {
    final box = _menuKey.currentContext!.findRenderObject()! as RenderBox;
    final index = box.globalToLocal(globalPoint).dx / _itemWidth - 0.5;
    return _mirror(context, index).clamp(0.0, _maximum);
  }

  void _onDown(PointerDownEvent event) {
    final blocked =
        !mounted ||
        _pointer != null ||
        widget.onTap == null ||
        (event.buttons & kPrimaryButton) == 0;
    if (blocked) return;

    _pointer = event.pointer;
    _downPoint = event.position;
    _downTime = event.timeStamp;
    _dragging = false;
    _motion.press();
    // A tap has one destination. Only a drag follows fractional positions.
    _motion.follow(_positionAt(event.position).roundToDouble());
  }

  void _onMove(PointerMoveEvent event) {
    if (_pointer != event.pointer || !widget.enableTouchFeedback) return;
    if (!_dragging && (event.position - _downPoint!).distance < _dragSlop) {
      return;
    }
    _dragging = true;
    _motion.follow(_positionAt(event.position), dragging: true);
  }

  void _onUp(PointerUpEvent event) {
    if (_pointer != event.pointer) return;

    final index = _positionAt(event.position).round();
    final quickTap =
        !_dragging &&
        _motionEnabled &&
        event.timeStamp - _downTime! <= _tapDuration;
    _clearPointer();
    _motion.follow(index.toDouble());
    _motion.release(finishTravel: quickTap);
    widget.onTap?.call(index);

    // The parent still owns selection, including rejected changes.
    WidgetsBinding.instance.addPostFrameCallback((_) => _resyncWithParent());
  }

  void _resyncWithParent() {
    if (!mounted || _pointer != null) return;
    final selected = widget.currentIndex.toDouble();
    if (_motion.target != selected) _motion.follow(selected);
  }

  void _onCancel(PointerCancelEvent event) {
    if (_pointer != event.pointer) return;
    _clearPointer();
    _motion.release();
    _motion.follow(widget.currentIndex.toDouble());
  }

  // ───────── Build ─────────

  @override
  Widget build(BuildContext context) {
    if (widget.itemCount == 0) return const SizedBox.shrink();
    return SizedBox(
      key: _menuKey,
      width: widget.width,
      height: widget.height,
      child: _buildMenuFeedback(),
    );
  }

  Widget _buildInteractive(Widget? lighting) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: AnimatedBuilder(
        animation: _motion,
        builder: (context, _) =>
            _buildSurface(context, _motion.sizeProgress, lighting),
      ),
    );
  }

  Widget _buildMenuFeedback() {
    if (!_motionEnabled) return _buildInteractive(null);
    final light = Theme.of(context).brightness == Brightness.light;
    final body = Color.alphaBlend(
      widget.tint,
      light ? Colors.white : Colors.black,
    ).computeLuminance();
    return TouchReactiveSurface(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(100),
      clipChild: false,
      glowOpacity: _darkGlow + (_brightGlow - _darkGlow) * body * body,
      rimOpacity: 0.35,
      rimWidth: 0.65,
      pressedScale: 1.025,
      maxStretch: 0.14,
      pullSensitivity: 0.03,
      pullResponseDuration: const Duration(milliseconds: 70),
      bounceOnRelease: true,
      builder: (context, lighting) => _buildInteractive(lighting),
    );
  }

  Widget _buildSurface(
    BuildContext context,
    double progress,
    Widget? lighting,
  ) {
    final left = _mirror(context, _motion.position) * _itemWidth;
    final lens = _highlightShape(context, left, progress);
    final bar = Offset.zero & Size(widget.width, widget.height);
    final menuShape = RRect.fromRectAndRadius(
      bar,
      Radius.circular(widget.height / 2),
    );
    return Stack(
      key: _barKey,
      clipBehavior: Clip.none,
      children: [
        // A soft ambient shadow under the whole menu.
        Positioned.fill(
          // Not behind the lens: there the lens shades the page itself, and
          // stacking both made the part below the bar darker than the rest.
          child: _OuterShadow(
            shape: menuShape,
            shadows: _menuShadows,
            cutout: lens.shape,
          ),
        ),
        // The lifted lens casts its own, below the bar's glass like on iOS, so
        // it shows on the page under the bar and barely through the bar.
        Positioned.fill(
          child: _OuterShadow(
            shape: lens.shape,
            shadows: [
              for (final shadow in _lensShadows)
                shadow.copyWith(
                  color: shadow.color.withValues(
                    alpha: shadow.color.a * _motion.glassStrength,
                  ),
                ),
            ],
          ),
        ),
        Positioned.fill(child: widget.background),
        // Above the tint, which would absorb it, and below the items and the
        // lens, so icons keep their contrast and the lens refracts the light.
        if (lighting != null) Positioned.fill(child: lighting),
        _buildSelection(lens),
        Positioned.fill(child: _buildItems(context, lens.shape)),
        _buildHighlight(lens, _motion.glassStrength, _lensEnds(left)),
      ],
    );
  }

  /// Items keep their layout; only the reveal aperture follows the lens.
  Widget _buildItems(BuildContext context, RRect shape) {
    return Row(
      children: [
        for (var index = 0; index < widget.itemCount; index++)
          Expanded(
            child: widget.itemBuilder(
              context,
              index,
              _motion.position,
              shape.shift(Offset(-_mirror(context, index) * _itemWidth, 0)),
              _motion.glassStrength,
            ),
          ),
      ],
    );
  }

  Widget _buildSelection(_LensShape lens) {
    final resting = 1 - _motion.glassStrength;
    final borderRadius = BorderRadius.all(lens.restRadius);
    final fill = DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.14 * resting),
        borderRadius: borderRadius,
      ),
    );
    // Painted under the items, so only the bar and the page are blurred.
    final blur = widget.highlightBlur * resting;
    return _buildDeformed(
      lens,
      blur > 0
          ? ClipRRect(
              borderRadius: borderRadius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: fill,
              ),
            )
          : fill,
    );
  }

  Rect _highlightBounds(double left, double progress) {
    final inset = _selectionInset * (1 - progress);
    return Rect.fromLTWH(
      left + inset,
      inset,
      math.max(0, _itemWidth - 2 * inset),
      math.max(0, widget.height - 2 * inset),
    );
  }

  /// The lens is the resting pill scaled per axis, like iOS, with its sides
  /// always fully round. The two horizontal edges
  /// still move independently, so the scale is anchored on a shifting centre
  /// (the leading edge holds while the trailing edge catches up).
  _LensShape _highlightShape(
    BuildContext context,
    double left,
    double progress,
  ) {
    final bounds = _highlightBounds(left, progress);
    final scale = _highlightScale(progress);
    final extra = _lensExtraWidth / 2 * progress;
    final extraLeft = extra * (left / _itemWidth).clamp(0.0, 1.0);
    final extraRight =
        extra * (widget.itemCount - 1 - left / _itemWidth).clamp(0.0, 1.0);
    final rest = Size(
      bounds.width * scale + extraLeft + extraRight,
      bounds.height * scale + _lensExtraHeight * progress,
    );
    final height = rest.height * _motion.scaleY;
    final edges = _motion.edges;
    // Logical edges are in index order; RTL lays indices out right-to-left.
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final leftShift = (rtl ? -edges.end : edges.start) * _itemWidth;
    final rightShift = (rtl ? -edges.start : edges.end) * _itemWidth;
    final center = bounds.center.translate((extraRight - extraLeft) / 2, 0);
    final rect = Rect.fromLTRB(
      center.dx - rest.width / 2 + leftShift,
      center.dy - height / 2,
      math.max(
        center.dx - rest.width / 2 + leftShift,
        center.dx + rest.width / 2 + rightShift,
      ),
      center.dy + height / 2,
    );
    final scaleX = rest.width == 0 ? 1.0 : rect.width / rest.width;
    final scaleY = rest.height == 0 ? 1.0 : rect.height / rest.height;
    // Stretched, the ends lengthen with the lens. Squashed, they must not
    // narrow with it: that leaves a long flat top and a boxy outline, so they
    // stay as round as the lens is tall and it swells into a ball.
    final radius = rest.height / 2;
    final radiusX = math.min(radius * math.max(scaleX, scaleY), rect.width / 2);
    return (
      shape: RRect.fromRectXY(rect, radiusX, radius * scaleY),
      rest: rest,
      restRadius: Radius.elliptical(
        scaleX == 0 ? radius : radiusX / scaleX,
        radius,
      ),
      scaleX: scaleX,
      scaleY: scaleY,
    );
  }

  /// Lays the layer out at its resting size on the lens centre, then scales
  /// it per axis, so its pill corners deform exactly like the reveal shape.
  Widget _buildDeformed(_LensShape lens, Widget child) {
    return Positioned.fromRect(
      rect: Rect.fromCenter(
        center: lens.shape.center,
        width: lens.rest.width,
        height: lens.rest.height,
      ),
      child: IgnorePointer(
        child: Transform(
          alignment: Alignment.center,
          transform: Matrix4.diagonal3Values(lens.scaleX, lens.scaleY, 1),
          child: child,
        ),
      ),
    );
  }

  /// Reaches 1 on the first or last item and fades out half an item away,
  /// where the end of the bar has left the lens.
  _LensEnds _lensEnds(double left) {
    final index = left / _itemWidth;
    double nearness(double distance) => (1 - 2 * distance).clamp(0.0, 1.0);
    return (
      left: nearness(index),
      right: nearness(widget.itemCount - 1 - index),
    );
  }

  Widget _buildHighlight(
    _LensShape lens,
    double glassStrength,
    _LensEnds ends,
  ) {
    return _buildDeformed(
      lens,
      _NavigationGlass(
        cornerRadius: lens.restRadius,
        strength: glassStrength,
        dispersionProgress: _motion.dispersionProgress,
        ends: ends,
        barKey: _barKey,
      ),
    );
  }
}

typedef _LensShape = ({
  RRect shape,
  Size rest,

  /// Corner radius of [rest], before the scale.
  Radius restRadius,
  double scaleX,
  double scaleY,
});

/// How far the lens is over the bar's left and right end, from 0 to 1.
typedef _LensEnds = ({double left, double right});

/// Paints shadows only outside [shape]. Glass layers sample whatever is
/// painted beneath them, so a shadow under the glass would darken its body;
/// keeping the inside clear leaves only the natural darkening at the rim.
class _OuterShadow extends StatelessWidget {
  const _OuterShadow({required this.shape, required this.shadows, this.cutout});

  final RRect shape;
  final List<BoxShadow> shadows;

  /// When set, the shadow is never painted inside this shape.
  final RRect? cutout;

  @override
  Widget build(BuildContext context) {
    if (shadows.every((shadow) => shadow.color.a == 0)) {
      return const SizedBox.shrink();
    }
    return IgnorePointer(
      child: CustomPaint(painter: _OuterShadowPainter(shape, shadows, cutout)),
    );
  }
}

class _OuterShadowPainter extends CustomPainter {
  const _OuterShadowPainter(this.shape, this.shadows, this.cutout);

  final RRect shape;
  final List<BoxShadow> shadows;
  final RRect? cutout;

  @override
  void paint(Canvas canvas, Size size) {
    if (shape.isEmpty) return;
    final body = Path()..addRRect(shape);
    final cutout = this.cutout;
    if (cutout != null && !cutout.isEmpty) {
      body.addRRect(cutout);
    }
    final reach = shadows.fold<double>(
      0,
      (reach, s) => math.max(
        reach,
        s.blurRadius * 2 + s.offset.distance + math.max(0.0, s.spreadRadius),
      ),
    );
    canvas.save();
    canvas.clipPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(shape.outerRect.inflate(reach + 2)),
        body,
      ),
    );
    for (final shadow in shadows) {
      canvas.drawRRect(
        shape.inflate(shadow.spreadRadius).shift(shadow.offset),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_OuterShadowPainter old) =>
      old.shape != shape ||
      old.cutout != cutout ||
      !listEquals(old.shadows, shadows);
}

// ───────── Highlight glass ─────────

/// Loads the highlight shader once and shares it between instances.
/// On failure, clears the cache for a later retry and rethrows to the caller.
abstract final class _HighlightProgram {
  static const _packageAsset =
      'packages/core_bloc/shaders/liquid_navigation_highlight.frag';
  static const _rootAsset = 'shaders/liquid_navigation_highlight.frag';

  static Future<ui.FragmentProgram>? _future;
  static ui.FragmentProgram? cached;

  static Future<ui.FragmentProgram> load() async {
    await LiquidBackdropSampler.ensureLoaded();
    return _future ??= ui.FragmentProgram.fromAsset(_packageAsset)
        .onError<Exception>((_, _) => ui.FragmentProgram.fromAsset(_rootAsset))
        .then((program) => cached = program)
        .onError<Object>((error, stack) {
          _future = null;
          Error.throwWithStackTrace(error, stack);
        });
  }
}

class _NavigationGlass extends StatefulWidget {
  const _NavigationGlass({
    required this.cornerRadius,
    required this.strength,
    required this.dispersionProgress,
    required this.ends,
    required this.barKey,
  });

  final Radius cornerRadius;
  final double strength;
  final double dispersionProgress;
  final _LensEnds ends;

  /// Box of the whole bar, whose outline the lens shades around.
  final GlobalKey barKey;

  @override
  State<_NavigationGlass> createState() => _NavigationGlassState();
}

class _NavigationGlassState extends State<_NavigationGlass> {
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();

    final program = _HighlightProgram.cached;
    program != null && LiquidBackdropSampler.isReady
        ? _shader = LiquidBackdropSampler.createShader(program)
        : unawaited(
            _HighlightProgram.load().then(_onLoaded, onError: _onLoadError),
          );
  }

  void _onLoaded(ui.FragmentProgram program) {
    if (!mounted) return;
    setState(() => _shader = LiquidBackdropSampler.createShader(program));
  }

  void _onLoadError(Object error, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'core_bloc menu highlight',
      ),
    );
  }

  @override
  void dispose() {
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null || widget.strength == 0) {
      return const SizedBox.expand();
    }
    return _NavigationGlassFilter(
      shader: shader,
      cornerRadius: widget.cornerRadius,
      strength: widget.strength,
      dispersionProgress: widget.dispersionProgress,
      ends: widget.ends,
      barKey: widget.barKey,
      pixelRatio: View.of(context).devicePixelRatio,
      child: const SizedBox.expand(),
    );
  }
}

class _NavigationGlassFilter extends SingleChildRenderObjectWidget {
  const _NavigationGlassFilter({
    required this.shader,
    required this.cornerRadius,
    required this.strength,
    required this.dispersionProgress,
    required this.ends,
    required this.barKey,
    required this.pixelRatio,
    required super.child,
  });

  final ui.FragmentShader shader;
  final Radius cornerRadius;
  final double strength;
  final double dispersionProgress;
  final _LensEnds ends;
  final GlobalKey barKey;
  final double pixelRatio;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderNavigationGlass(
        shader,
        cornerRadius,
        strength,
        dispersionProgress,
        ends,
        barKey,
        pixelRatio,
      );

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderNavigationGlass renderObject,
  ) {
    renderObject.update(
      shader,
      cornerRadius,
      strength,
      dispersionProgress,
      ends,
      barKey,
      pixelRatio,
    );
  }
}

class _RenderNavigationGlass extends RenderProxyBox {
  _RenderNavigationGlass(
    this._shader,
    this._cornerRadius,
    this._strength,
    this._dispersionProgress,
    this._ends,
    this._barKey,
    this._pixelRatio,
  );

  // One constant image scale throughout the body; no boundary scale ramp.
  static const _imageScale = 0.88;
  static double _bodyScale(double strength) => 1 - (1 - _imageScale) * strength;
  // Peak local stretch at the rim. 1 means no edge stretch; UVs keep their order.
  static const _edgeZoom = 4.5;
  // Bounded wavelength-power separation, independent of zoom saturation.
  static const _dispersion = 1.2;
  // Logical pixels inward from left/right and top/bottom, respectively.
  // Zoom grows toward the silhouette only within this band. Zero disables
  // the edge effects on that axis. Corners blend both widths.
  static const _edgeWidthHorizontal = 20.0;
  static const _edgeWidthVertical = 10.0;
  // Maximum disk blur radius in the edge band; zero disables blur.
  static const _edgeBlur = 0.8;

  ui.FragmentShader _shader;
  Radius _cornerRadius;
  double _strength;
  double _dispersionProgress;
  _LensEnds _ends;
  GlobalKey _barKey;
  double _pixelRatio;
  final _clipLayer = LayerHandle<ClipRectLayer>();
  ui.ImageFilter? _filter;
  List<double>? _lastValues;

  void update(
    ui.FragmentShader shader,
    Radius cornerRadius,
    double strength,
    double dispersionProgress,
    _LensEnds ends,
    GlobalKey barKey,
    double pixelRatio,
  ) {
    if (_shader != shader) _filter = null;
    _shader = shader;
    _cornerRadius = cornerRadius;
    _strength = strength;
    _dispersionProgress = dispersionProgress;
    _ends = ends;
    _barKey = barKey;
    _pixelRatio = pixelRatio;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  /// Shader uniforms from index 2 (0 and 1 hold the backdrop size).
  List<double> _uniforms(
    Offset origin,
    double scaleX,
    double scaleY,
    Offset shift,
  ) {
    final unit = math.max(1.0, size.shortestSide);
    return <double>[
      _cornerRadius.x / unit,
      _cornerRadius.y / unit,
      _edgeWidthHorizontal / unit,
      _edgeWidthVertical / unit,
      1 + (_edgeZoom - 1) * _strength,
      _dispersion * _dispersionProgress,
      _ends.left,
      _ends.right,
      0.07 * _strength,
      1 / unit,
      origin.dx,
      origin.dy,
      size.width * _pixelRatio,
      size.height * _pixelRatio,
      scaleX,
      scaleY,
      _bodyScale(_strength),
      _edgeBlur * _strength,
      ..._barUniforms(shift),
    ];
  }

  /// The bar's outline on screen: origin, size and end radius along X.
  List<double> _barUniforms(Offset shift) {
    final bar = _barKey.currentContext!.findRenderObject()! as RenderBox;
    final storage = bar.getTransformTo(null).storage;
    final origin = bar.localToGlobal(Offset.zero) * _pixelRatio + shift;
    final scaleX = _axisScale(storage, 0) * _pixelRatio;
    final scaleY = _axisScale(storage, 4) * _pixelRatio;
    return [
      origin.dx,
      origin.dy,
      bar.size.width * scaleX,
      bar.size.height * scaleY,
      bar.size.height / 2 * scaleX,
    ];
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;

    final storage = getTransformTo(null).storage;
    final origin = localToGlobal(Offset.zero) * _pixelRatio;
    final scaleX = _axisScale(storage, 0);
    final scaleY = _axisScale(storage, 4);
    final margin = _sampleMargin();
    if (!ui.ImageFilter.isShaderFilterSupported) {
      final pixels = Offset(scaleX, scaleY) * _pixelRatio;
      final inset = pixels * margin;
      context.addLayer(
        SampledBackdropLayer(
          shader: _shader,
          uniforms: _uniforms(inset, scaleX, scaleY, inset - origin),
          bounds: (offset & size).inflate(margin),
          pixelsPerUnit: pixels,
        ),
      );
      return;
    }

    _refreshFilter(_uniforms(origin, scaleX, scaleY, Offset.zero));
    _pushBackdropFilter(context, offset, margin, paintChild: super.paint);
  }

  /// ImageFilter.shader snapshots uniforms when created, so rebuild it only
  /// when geometry or settings change; dragging still updates it.
  void _refreshFilter(List<double> values) {
    if (_filter != null && listEquals(_lastValues, values)) return;

    for (var index = 0; index < values.length; index++) {
      _shader.setFloat(index + 2, values[index]);
    }
    _filter = ui.ImageFilter.shader(_shader);
    _lastValues = values;
  }

  double _sampleMargin() {
    // Keep source pixels available for the fixed body scale and edge blur,
    // without filtering the whole screen for a small highlight.
    final imageScale = _bodyScale(_strength);
    final zoom = 1 + (_edgeZoom - 1) * _strength;
    final amplitude = 1 - 1 / zoom;
    final separation = 0.16 * _dispersion * _dispersionProgress * amplitude;
    final redAmplitude =
        amplitude + math.min(separation, math.max(0.0, 0.995 - amplitude));
    final maxWidth = math.max(0.0, size.shortestSide * 0.5 - 1);
    final edgeWidth = math.min(
      math.max(_edgeWidthHorizontal, _edgeWidthVertical),
      maxWidth,
    );
    final zoomMargin = (1 / imageScale - 1) * size.longestSide * 0.5;
    // The current bevel's displacement is bounded by 0.6 * edgeWidth, not the
    // old Snell model's 70px depth. Include the disk radius and bilinear AA.
    final bendMargin = 0.6 * edgeWidth * redAmplitude / imageScale;
    final blurMargin = _edgeBlur * _strength * amplitude / imageScale;
    return (zoomMargin + bendMargin + blurMargin + 2).ceilToDouble();
  }

  void _pushBackdropFilter(
    PaintingContext context,
    Offset offset,
    double margin, {
    required PaintingContextCallback paintChild,
  }) {
    layer ??= BackdropFilterLayer();
    final backdrop = layer!
      ..filter = _filter
      ..blendMode = BlendMode.srcOver;

    _clipLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      (Offset.zero & size).inflate(margin),
      (ctx, off) => ctx.pushLayer(backdrop, paintChild, off),
      oldLayer: _clipLayer.layer,
    );
  }

  @override
  void dispose() {
    _clipLayer.layer = null;
    super.dispose();
  }
}
