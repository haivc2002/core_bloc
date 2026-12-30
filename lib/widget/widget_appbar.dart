import 'dart:async';

import 'package:core_bloc/common/color_opacity.dart';
import 'package:core_bloc/common/liquid_backdrop_sampler.dart';
import 'package:core_bloc/common/sampled_backdrop_layer.dart';
import 'package:core_bloc/widget/widget_liquid_glass.dart';

import 'dart:ui' as ui;

import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

enum WidgetAppbarType { classic, liquidGlass }

/// Cubit managing pull/overscroll progress for expanding AppBar.
class PullProgressCubit extends Cubit<double> {
  PullProgressCubit([super.initialState = 0.0]);

  void update(double value) {
    if (state != value) emit(value);
  }

  void reset() {
    if (state != 0.0) emit(0.0);
  }
}

/// Global fallback Cubit for overscroll pull progress when not provided in context.
final PullProgressCubit pullProgressCubit = PullProgressCubit();

const Object _defaultLeadingTransitionTag = Object();

/// Resolves the effective [PullProgressCubit] from explicit parameter,
/// context [BlocProvider], or the fallback shared instance.
PullProgressCubit resolvePullProgressCubit(
  BuildContext context, [
  PullProgressCubit? explicit,
]) {
  if (explicit != null) return explicit;
  try {
    return BlocProvider.of<PullProgressCubit>(context, listen: false);
  } catch (_) {
    return pullProgressCubit;
  }
}

class WidgetAppbar extends StatelessWidget implements PreferredSizeWidget {
  /// AppBar color. Liquid glass fades it from 40% at the top to clear below.
  final Color? backgroundColor;
  final Widget? leading;
  final Widget? title;
  final double toolbarHeight;
  final List<Widget>? actions;
  final double? leadingWidth;
  final bool? centerTitle;
  final bool automaticallyImplyLeading;
  final PullProgressCubit? pullProgress;

  /// Matches leading widgets across routes. Set to null to disable the flight.
  final Object? leadingTransitionTag;

  const WidgetAppbar({
    super.key,
    this.backgroundColor,
    this.leading,
    this.title,
    this.toolbarHeight = kToolbarHeight,
    this.actions,
    this.leadingWidth,
    this.centerTitle,
    this.automaticallyImplyLeading = true,
    this.pullProgress,
    this.leadingTransitionTag = _defaultLeadingTransitionTag,
  });

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context) as PageRoute?;
    final bool isAndroid = Theme.of(context).platform == TargetPlatform.android;
    final double screenWidth = MediaQuery.of(context).size.width;
    final double? resolvedLeadingWidth =
        leadingWidth ??
        (_type == WidgetAppbarType.liquidGlass ? 80.0 : null) ??
        AppBarTheme.of(context).leadingWidth;

    final leadingWidget = _buildLeading(
      context,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
    );

    Widget? titleWidget = title;
    List<Widget>? actionWidgets = actions;

    if (route != null) {
      if (titleWidget != null) {
        final double clipLeadingWidth = resolvedLeadingWidth ?? kToolbarHeight;
        titleWidget = _ClipTitle(
          animation: route.animation!,
          secondaryAnimation: route.secondaryAnimation!,
          clipBoundaryX: leadingWidget != null ? clipLeadingWidth : 0.0,
          centerTitle: centerTitle,
          screenWidth: screenWidth,
          targetX: leadingWidget != null ? clipLeadingWidth : 16.0,
          isAndroid: isAndroid,
          child: titleWidget,
        );
      }

      if (actionWidgets != null) {
        actionWidgets = actionWidgets
            .map(
              (action) => _FixedPosition(
                animation: route.animation!,
                secondaryAnimation: route.secondaryAnimation!,
                enableFadeAndBlur: true,
                child: action,
              ),
            ).toList();
      }
    }

    final animation = route?.animation;
    final cubit = resolvePullProgressCubit(context, pullProgress);

    final liquid = _type == WidgetAppbarType.liquidGlass;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final resolvedBackground = backgroundColor ??
        AppBarTheme.of(context).backgroundColor ??
        (theme.useMaterial3 || colors.brightness == Brightness.dark
            ? colors.surface
            : colors.primary);

    Widget buildToolbar(double currentToolbarHeight) {
      Widget appBar;
      if (animation == null) {
        appBar = _buildAppBar(
          resolvedBackground,
          currentToolbarHeight,
          resolvedLeadingWidth,
          leadingWidget,
          titleWidget,
          actionWidgets,
        );
      } else {
        appBar = AnimatedBuilder(
          animation: animation,
          builder: (context, child) {
            double dx = 0;
            if (animation.status == AnimationStatus.forward &&
                animation.value < 1.0) {
              final bool isGesture =
                  route?.navigator?.userGestureInProgress ?? false;
              double progress;
              if (isGesture) {
                progress = animation.value;
              } else if (isAndroid) {
                progress = Curves.easeInOutCubicEmphasized.transform(
                  animation.value,
                );
              } else {
                progress = Curves.fastEaseInToSlowEaseOut.transform(
                  animation.value,
                );
              }
              final factor = isAndroid ? 0.25 : 1.0;
              dx = -screenWidth * factor * (1.0 - progress);
            }
            return _buildAppBar(
              resolvedBackground,
              currentToolbarHeight,
              resolvedLeadingWidth,
              leadingWidget == null
                  ? null
                  : _positionLeading(route!, leadingWidget, dx),
              titleWidget,
              actionWidgets
                  ?.map((a) =>
                        Transform.translate(offset: Offset(dx, 0), child: a),
                  ).toList(),
            );
          },
        );
      }

      return appBar;
    }

    // Keep the toolbar's layout and route animations independent of pull
    // distance. Only the glass grows, with the controls centered over it.
    final toolbar = liquid ? buildToolbar(toolbarHeight) : null;
    final glass = liquid ? _LiquidAppBarBackground(color: resolvedBackground) : null;
    final topInset = MediaQuery.paddingOf(context).top;
    return BlocBuilder<PullProgressCubit, double>(
      bloc: cubit,
      builder: (context, progress) {
        final extra = progress * 0.4;
        return OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: toolbar == null
              ? buildToolbar(toolbarHeight + extra)
              : Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: topInset + toolbarHeight + extra,
                      child: glass,
                    ),
                    Positioned(top: extra / 2, left: 0, right: 0, child: toolbar),
                  ],
                ),
        );
      },
    );
  }

  AppBar _buildAppBar(
    Color resolvedBackground,
    double currentToolbarHeight,
    double? resolvedLeadingWidth,
    Widget? leadingWidget,
    Widget? titleWidget,
    List<Widget>? actionWidgets,
  ) {
    final liquid = _type == WidgetAppbarType.liquidGlass;
    return AppBar(
      leading: leadingWidget,
      title: titleWidget,
      centerTitle: centerTitle,
      elevation: 0,
      titleSpacing: leadingWidget == null
          ? NavigationToolbar.kMiddleSpacing
          : 0,
      automaticallyImplyLeading: automaticallyImplyLeading,
      leadingWidth: resolvedLeadingWidth,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      forceMaterialTransparency: liquid || resolvedBackground.a == 0,
      clipBehavior: liquid ? Clip.none : null,
      backgroundColor: resolvedBackground,
      toolbarHeight: currentToolbarHeight,
      actions: actionWidgets,
    );
  }

  WidgetAppbarType get _type => roleUi.appBarType;

  Widget? _buildLeading(
    BuildContext context, {
    Widget? leading,
    bool automaticallyImplyLeading = true,
  }) => switch (_type) {
    WidgetAppbarType.classic => _classicLeading(
      context,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
    ),
    WidgetAppbarType.liquidGlass => _liquidLeading(
      context,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
    ),
  };

  Widget _positionLeading(PageRoute<dynamic> route, Widget child, double dx) {
    final positioned = _FixedPosition(
      animation: route.animation!,
      secondaryAnimation: route.secondaryAnimation!,
      horizontalPaintOffset: dx,
      child: child,
    );
    if (leadingTransitionTag == null) return positioned;
    // Hero measures the toolbar slot in route coordinates. Only the visible
    // child compensates for the page slide, never the Hero or its shuttle.
    return Hero(
      tag: leadingTransitionTag!,
      transitionOnUserGestures: true,
      createRectTween: (begin, end) => RectTween(begin: begin, end: end),
      flightShuttleBuilder: _leadingFlight,
      placeholderBuilder: (_, size, _) => SizedBox.fromSize(size: size),
      child: positioned,
    );
  }

  Widget _flightContent(BuildContext context) {
    var child = (context.widget as Hero).child;
    if (child is _FixedPosition) child = child.child!;
    // A matched leading keeps its full size throughout the Hero flight.
    return child is _LiquidBackExit ? child.child : child;
  }

  Widget _leadingFlight(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromContext,
    BuildContext toContext,
  ) => switch (_type) {
    WidgetAppbarType.classic => _classicLeadingFlight(
      context,
      animation,
      direction,
      fromContext,
      toContext,
    ),
    WidgetAppbarType.liquidGlass => _liquidLeadingFlight(
      context,
      animation,
      direction,
      fromContext,
      toContext,
    ),
  };

  Widget? _classicLeading(
    BuildContext context, {
    Widget? leading,
    bool automaticallyImplyLeading = true,
  }) {
    return leading ??
        (automaticallyImplyLeading && (ModalRoute.of(context)?.canPop ?? false)
            ? const BackButton()
            : null);
  }

  Widget? _liquidLeading(
    BuildContext context, {
    Widget? leading,
    bool automaticallyImplyLeading = true,
  }) {
    final resolved =
        leading ??
        (automaticallyImplyLeading &&
                (Scaffold.maybeOf(context)?.hasDrawer ?? false)
            ? const DrawerButton()
            : _classicLeading(
                context,
                automaticallyImplyLeading: automaticallyImplyLeading,
              ));
    if (resolved == null || resolved is WidgetLiquidGlass) return resolved;
    final button = Center(
      child: WidgetLiquidGlass(
        borderRadius: BorderRadius.circular(100),
        enableTouchFeedback: roleUi.enableTouchFeedback,
        pressedScale: 1.16,
        blur: 0,
        lightRimIntensity: Theme.of(context).brightness == Brightness.light
            ? 0.01
            : 0.04,
        edgeWidth: 15,
        tint: Theme.of(context).brightness == Brightness.light
            ? Theme.of(context).colorScheme.surface.op6
            : const Color(0x2AD9D9D9),
        shadows: [
          BoxShadow(
            color: Theme.of(context).brightness == Brightness.dark
                ? const Color(0x52000000)
                : const Color(0x1F000000),
            blurRadius: 14,
            spreadRadius: -1,
            offset: const Offset(0, 4),
          ),
        ],
        child: _leadingContent(context, resolved),
      ),
    );
    return resolved is BackButton ? _LiquidBackExit(child: button) : button;
  }

  Widget _leadingContent(BuildContext context, Widget child) {
    final theme = Theme.of(context);
    final iconColor =
        theme.appBarTheme.iconTheme?.color ??
        theme.appBarTheme.foregroundColor ??
        theme.colorScheme.onSurface;
    return Theme(
      data: theme.copyWith(
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
      ),
      child: IconTheme.merge(
        data: IconThemeData(color: iconColor),
        child: IconButtonTheme(
          data: IconButtonThemeData(
            style: (IconButtonTheme.of(context).style ?? const ButtonStyle())
                .copyWith(
                  foregroundColor: WidgetStatePropertyAll(iconColor),
                  iconColor: WidgetStatePropertyAll(iconColor),
                  overlayColor: const WidgetStatePropertyAll(
                    Colors.transparent,
                  ),
                  splashFactory: NoSplash.splashFactory,
                ),
          ),
          child: child is BackButton
              ? TooltipVisibility(visible: false, child: child)
              : child,
        ),
      ),
    );
  }

  Widget _classicLeadingFlight(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromContext,
    BuildContext toContext,
  ) {
    final from = _flightContent(fromContext);
    final to = _flightContent(toContext);
    final incoming = direction == HeroFlightDirection.push
        ? animation
        : ReverseAnimation(animation);
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Material(
          type: MaterialType.transparency,
          child: Stack(
            fit: StackFit.expand,
            children: [
              FadeTransition(
                opacity: ReverseAnimation(incoming),
                child: InheritedTheme.captureAll(fromContext, from),
              ),
              FadeTransition(
                opacity: incoming,
                child: InheritedTheme.captureAll(toContext, to),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _liquidLeadingFlight(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext fromContext,
    BuildContext toContext,
  ) {
    WidgetLiquidGlass? glassOf(Widget child) {
      if (child is Center) child = child.child ?? const SizedBox.shrink();
      return child is WidgetLiquidGlass ? child : null;
    }

    final from = glassOf(_flightContent(fromContext));
    final to = glassOf(_flightContent(toContext));
    if (from == null || to == null) {
      return _classicLeadingFlight(
        context,
        animation,
        direction,
        fromContext,
        toContext,
      );
    }
    final incoming = direction == HeroFlightDirection.push
        ? animation
        : ReverseAnimation(animation);
    // Cross-fade only the icons. Opacity around two live backdrop filters
    // would create multiple offscreen passes for the same moving lens.
    return IgnorePointer(
      child: ExcludeSemantics(
        child: Center(
          child: WidgetLiquidGlass(
            borderRadius: to.borderRadius,
            edgeWidth: to.edgeWidth,
            refraction: to.refraction,
            dispersion: to.dispersion,
            tint: to.tint,
            lightRimIntensity: to.lightRimIntensity,
            darkRimIntensity: to.darkRimIntensity,
            blur: to.blur,
            shadows: to.shadows,
            enableTouchFeedback: false,
            child: Stack(
              alignment: Alignment.center,
              children: [
                FadeTransition(
                  opacity: ReverseAnimation(incoming),
                  child: InheritedTheme.captureAll(fromContext, from.child),
                ),
                FadeTransition(
                  opacity: incoming,
                  child: InheritedTheme.captureAll(toContext, to.child),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Size get preferredSize => Size.fromHeight(toolbarHeight);
}

class _LiquidBackExit extends StatelessWidget {
  const _LiquidBackExit({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final route = ModalRoute.of(context);
    final animation = route?.animation;
    if (route == null || animation == null) return child;
    final theme = Theme.of(context);
    // Android's FadeForwards hides the outgoing page in the first quarter.
    final transition = theme.pageTransitionsTheme.builders[theme.platform];
    final fadesEarly =
        transition is FadeForwardsPageTransitionsBuilder ||
        transition is PredictiveBackPageTransitionsBuilder;
    final exitCurve = Interval(
      0,
      fadesEarly ? 0.25 : 0.6,
      curve: Curves.easeInOutQuad,
    );
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        var scale = 1.0;
        if (route.popGestureInProgress) {
          scale = animation.value;
        } else if (animation.status == AnimationStatus.reverse) {
          scale = 1 - exitCurve.transform(1 - animation.value);
        }
        return Transform.scale(scale: scale, child: child);
      },
    );
  }
}

class _FixedPosition extends SingleChildRenderObjectWidget {
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final bool enableFadeAndBlur;
  final double horizontalPaintOffset;

  const _FixedPosition({
    required super.child,
    required this.animation,
    required this.secondaryAnimation,
    this.enableFadeAndBlur = false,
    this.horizontalPaintOffset = 0,
  });

  @override
  _RenderFixedPosition createRenderObject(BuildContext context) {
    return _RenderFixedPosition(enableFadeAndBlur: enableFadeAndBlur)
      ..animation = animation
      ..secondaryAnimation = secondaryAnimation
      ..horizontalPaintOffset = horizontalPaintOffset;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFixedPosition renderObject,
  ) {
    renderObject
      ..animation = animation
      ..secondaryAnimation = secondaryAnimation
      ..horizontalPaintOffset = horizontalPaintOffset
      ..enableFadeAndBlur = enableFadeAndBlur;
  }
}

class _RenderFixedPosition extends RenderProxyBox {
  _RenderFixedPosition({required this._enableFadeAndBlur});

  bool _enableFadeAndBlur;
  set enableFadeAndBlur(bool value) {
    if (_enableFadeAndBlur == value) return;
    _enableFadeAndBlur = value;
    markNeedsPaint();
  }

  double? _anchorScreenX;
  bool _pendingCapture = false;
  double _horizontalPaintOffset = 0;

  set horizontalPaintOffset(double value) {
    if (_horizontalPaintOffset == value) return;
    _horizontalPaintOffset = value;
    markNeedsPaint();
  }

  Animation<double>? _animation;
  set animation(Animation<double>? value) {
    if (_animation == value) return;
    _animation?.removeStatusListener(_onStatus);
    _animation?.removeListener(markNeedsPaint);
    _animation = value;
    _animation?.addStatusListener(_onStatus);
    _animation?.addListener(markNeedsPaint);
    if (value != null && value.isCompleted) _pendingCapture = true;
  }

  Animation<double>? _secondaryAnimation;
  set secondaryAnimation(Animation<double>? value) {
    if (_secondaryAnimation == value) return;
    _secondaryAnimation?.removeListener(markNeedsPaint);
    _secondaryAnimation = value;
    _secondaryAnimation?.addListener(markNeedsPaint);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      _pendingCapture = true;
      markNeedsPaint();
    }
  }

  double _getOpacity() {
    double opacity = 1.0;
    if (_animation != null && _animation!.status != AnimationStatus.completed) {
      opacity *= Curves.easeIn.transform(_animation!.value);
    }
    if (_secondaryAnimation != null &&
        _secondaryAnimation!.status != AnimationStatus.dismissed) {
      opacity *= (1.0 - Curves.easeOut.transform(_secondaryAnimation!.value));
    }
    return opacity.clamp(0.0, 1.0);
  }

  double _getBlurSigma() {
    double sigma = 0.0;
    if (_animation != null && _animation!.status != AnimationStatus.completed) {
      sigma += 15.0 * (1.0 - Curves.easeIn.transform(_animation!.value));
    }
    if (_secondaryAnimation != null &&
        _secondaryAnimation!.status != AnimationStatus.dismissed) {
      sigma += 15.0 * Curves.easeOut.transform(_secondaryAnimation!.value);
    }
    return sigma.clamp(0.0, 15.0);
  }

  double _paintDx = 0;

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    // The glass shader uses localToGlobal to position the rim.
    transform.translateByDouble(_paintDx, 0, 0, 1);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    return result.addWithPaintOffset(
      offset: Offset(_paintDx, 0),
      position: position,
      hitTest: (result, local) => super.hitTestChildren(result, position: local),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final screenX = localToGlobal(Offset.zero).dx + _horizontalPaintOffset;

    final bool isSteadyState =
        (_animation == null || _animation!.isCompleted) &&
        (_secondaryAnimation == null || _secondaryAnimation!.isDismissed);

    if (isSteadyState) {
      _anchorScreenX = screenX;
      _pendingCapture = false;
    } else if (_pendingCapture) {
      _anchorScreenX = screenX;
      _pendingCapture = false;
    }

    double dx = _horizontalPaintOffset;
    if (!isSteadyState && _anchorScreenX != null) {
      dx += _anchorScreenX! - screenX;
    }
    _paintDx = dx.abs() > 0.1 ? dx : 0;
    final double opacity = _enableFadeAndBlur ? _getOpacity() : 1.0;
    final int alpha = (opacity * 255).round();
    final double sigma = _enableFadeAndBlur ? _getBlurSigma() : 0.0;
    if (alpha == 0) return;
    void paintTransform(PaintingContext ctx, Offset off) {
      if (_paintDx != 0) {
        ctx.pushTransform(
          needsCompositing,
          off,
          Matrix4.translationValues(_paintDx, 0, 0),
          super.paint,
        );
      } else {
        super.paint(ctx, off);
      }
    }

    void paintBlur(PaintingContext ctx, Offset off) {
      if (sigma > 0.1) {
        ctx.pushLayer(
          ImageFilterLayer(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: ui.TileMode.decal,
            ),
          ),
          paintTransform,
          off,
        );
      } else {
        paintTransform(ctx, off);
      }
    }

    alpha < 255
        ? context.pushOpacity(offset, alpha, paintBlur)
        : paintBlur(context, offset);
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_onStatus);
    _animation?.removeListener(markNeedsPaint);
    _secondaryAnimation?.removeListener(markNeedsPaint);
    super.dispose();
  }
}

class _ClipTitle extends SingleChildRenderObjectWidget {
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final double clipBoundaryX;
  final bool? centerTitle;
  final double screenWidth;
  final double targetX;
  final bool isAndroid;

  const _ClipTitle({
    required super.child,
    required this.animation,
    required this.secondaryAnimation,
    required this.clipBoundaryX,
    required this.centerTitle,
    required this.screenWidth,
    required this.targetX,
    required this.isAndroid,
  });

  @override
  _RenderClipTitle createRenderObject(BuildContext context) {
    return _RenderClipTitle(
        clipBoundaryX: clipBoundaryX,
        centerTitle: centerTitle,
        screenWidth: screenWidth,
        targetX: targetX,
        isAndroid: isAndroid,
      )
      ..animation = animation
      ..secondaryAnimation = secondaryAnimation;
  }

  @override
  void updateRenderObject(BuildContext context, _RenderClipTitle renderObject) {
    renderObject
      ..animation = animation
      ..secondaryAnimation = secondaryAnimation
      ..clipBoundaryX = clipBoundaryX
      ..centerTitle = centerTitle
      ..screenWidth = screenWidth
      ..targetX = targetX
      ..isAndroid = isAndroid;
  }
}

class _RenderClipTitle extends RenderProxyBox {
  _RenderClipTitle({
    required this._clipBoundaryX,
    required this._centerTitle,
    required this._screenWidth,
    required this._targetX,
    required this._isAndroid,
  });

  double _clipBoundaryX;
  set clipBoundaryX(double value) {
    if (_clipBoundaryX == value) return;
    _clipBoundaryX = value;
    markNeedsPaint();
  }

  bool? _centerTitle;
  set centerTitle(bool? value) {
    if (_centerTitle == value) return;
    _centerTitle = value;
    markNeedsPaint();
  }

  double _screenWidth;
  set screenWidth(double value) {
    if (_screenWidth == value) return;
    _screenWidth = value;
    markNeedsPaint();
  }

  double _targetX;
  set targetX(double value) {
    if (_targetX == value) return;
    _targetX = value;
    markNeedsPaint();
  }

  bool _isAndroid;
  set isAndroid(bool value) {
    if (_isAndroid == value) return;
    _isAndroid = value;
    markNeedsPaint();
  }

  Animation<double>? _animation;
  set animation(Animation<double>? value) {
    if (_animation == value) return;
    _animation?.removeListener(markNeedsPaint);
    _animation = value;
    _animation?.addListener(markNeedsPaint);
  }

  Animation<double>? _secondaryAnimation;
  set secondaryAnimation(Animation<double>? value) {
    if (_secondaryAnimation == value) return;
    _secondaryAnimation?.removeListener(markNeedsPaint);
    _secondaryAnimation = value;
    _secondaryAnimation?.addListener(markNeedsPaint);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final screenX = localToGlobal(Offset.zero).dx;
    double dx = 0.0;

    if (_centerTitle == false &&
        _animation != null &&
        _animation!.status != AnimationStatus.completed) {
      double rawProgress = _animation!.value;
      if (rawProgress > 0) {
        double progress = _isAndroid
          ? Curves.easeInOutCubicEmphasized.transform(rawProgress)
          : Curves.fastEaseInToSlowEaseOut.transform(rawProgress);

        double centerX = (_screenWidth - size.width) / 2.0;
        double renderedX = centerX + (_targetX - centerX) * progress;
        dx = renderedX - screenX;
      }
    }

    void paintCore(PaintingContext ctx, Offset off) {
      if (dx.abs() > 0.1) {
        ctx.pushTransform(
          needsCompositing,
          off,
          Matrix4.translationValues(dx, 0, 0),
          super.paint,
        );
      } else {
        super.paint(ctx, off);
      }
    }

    final clipLocalX = _clipBoundaryX - screenX;

    if (clipLocalX > 0) {
      if ((dx + size.width) <= clipLocalX) return;
      final rect = Rect.fromLTRB(
        clipLocalX,
        -100,
        size.width + dx.abs() + 100,
        size.height + 100,
      );
      context.pushClipRect(needsCompositing, offset, rect, paintCore);
    } else {
      paintCore(context, offset);
    }
  }

  @override
  void dispose() {
    _animation?.removeListener(markNeedsPaint);
    _secondaryAnimation?.removeListener(markNeedsPaint);
    super.dispose();
  }
}

class CoreAppBarListIntermediateSpace extends StatelessWidget {
  final double scale;
  final PullProgressCubit? pullProgress;

  const CoreAppBarListIntermediateSpace({
    this.scale = 0,
    this.pullProgress,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = resolvePullProgressCubit(context, pullProgress);
    return BlocBuilder<PullProgressCubit, double>(
      bloc: cubit,
      builder: (context, overscroll) {
        return SizedBox(height: overscroll * 0.4 * (1 + scale));
      },
    );
  }
}

class CoreAppBarListIntermediateTranslate extends StatelessWidget {
  final Widget child;
  final PullProgressCubit? pullProgress;

  const CoreAppBarListIntermediateTranslate({
    super.key,
    required this.child,
    this.pullProgress,
  });

  @override
  Widget build(BuildContext context) {
    final cubit = resolvePullProgressCubit(context, pullProgress);
    return BlocBuilder<PullProgressCubit, double>(
      bloc: cubit,
      builder: (context, overscroll) {
        return Transform.translate(
          offset: Offset(0, overscroll * 0.4),
          child: child,
        );
      },
    );
  }
}

/// AppBar color fading from 40% at the top to clear at the bottom.
///
/// Extends 24 logical pixels below the toolbar only when the Scaffold body
/// extends behind the app bar, without changing its layout.
/// Varies the Gaussian radius toward the top. Only the background is clipped;
/// overflowing interactive leading widgets stay visible. Both Gaussian passes
/// operate in device pixels so the clear edge preserves the original detail.
/// Skia runs the same passes on a cropped image of the page behind the bar.
class _LiquidAppBarBackground extends StatefulWidget {
  const _LiquidAppBarBackground({required this.color})
    : sigma = 6,
      blurStrength = 0.6;

  final Color color;
  final double sigma;
  final double blurStrength;

  @override
  State<_LiquidAppBarBackground> createState() =>
      _LiquidAppBarBackgroundState();
}

class _LiquidAppBarBackgroundState extends State<_LiquidAppBarBackground> {
  static const _assetName = 'shaders/appbar_backdrop.frag';
  static const _packageAssetName = 'packages/core_bloc/$_assetName';

  static Future<ui.FragmentProgram>? _programFuture;
  static ui.FragmentProgram? _program;

  ui.FragmentShader? _vertical;
  ui.FragmentShader? _horizontal;

  @override
  void initState() {
    super.initState();
    _program != null && LiquidBackdropSampler.isReady
        ? _createShaders(_program!)
        : _loadProgram().then(_onProgramLoaded, onError: _onProgramError);
  }

  void _createShaders(ui.FragmentProgram program) {
    _vertical = LiquidBackdropSampler.createShader(program);
    _horizontal = LiquidBackdropSampler.createShader(program);
  }

  void _onProgramLoaded(ui.FragmentProgram program) {
    if (!mounted) return;
    setState(() => _createShaders(program));
  }

  void _onProgramError(Object error, StackTrace stack) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stack,
        library: 'core_bloc app bar backdrop',
      ),
    );
  }

  static Future<ui.FragmentProgram> _loadProgram() async {
    await LiquidBackdropSampler.ensureLoaded();
    return _programFuture ??= ui.FragmentProgram.fromAsset(_packageAssetName)
        .onError<Exception>((_, _) => ui.FragmentProgram.fromAsset(_assetName))
        .then((program) => _program = program)
        .onError<Exception>((error, stack) {
          _programFuture = null;
          Error.throwWithStackTrace(error, stack);
        });
  }

  @override
  void dispose() {
    _vertical?.dispose();
    _horizontal?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extendsBehindAppBar =
        Scaffold.maybeOf(context)?.widget.extendBodyBehindAppBar ?? false;
    final extraHeight = extendsBehindAppBar ? 24.0 : 0.0;
    return LayoutBuilder(
      builder: (context, constraints) => OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: constraints.maxHeight + extraHeight,
        maxHeight: constraints.maxHeight + extraHeight,
        child: IgnorePointer(
          child: _vertical == null
              ? DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        widget.color.withValues(alpha: widget.color.a * 0.4),
                        widget.color.withValues(alpha: 0),
                      ],
                    ),
                  ),
                  child: const SizedBox.expand(),
                )
              : _AppbarFilter(
                  settings: (
                    vertical: _vertical!,
                    horizontal: _horizontal!,
                    color: widget.color,
                    sigma: widget.sigma,
                    blurStrength: widget.blurStrength,
                    pixelRatio: View.of(context).devicePixelRatio,
                    viewport: View.of(context).physicalSize,
                    route: ModalRoute.of(context),
                  ),
                  child: const SizedBox.expand(),
                ),
        ),
      ),
    );
  }
}

typedef _BlurSettings = ({
  ui.FragmentShader vertical,
  ui.FragmentShader horizontal,
  Color color,
  double sigma,
  double blurStrength,
  double pixelRatio,
  Size viewport,
  ModalRoute<dynamic>? route,
});

class _AppbarFilter extends SingleChildRenderObjectWidget {
  const _AppbarFilter({required this.settings, required super.child});

  final _BlurSettings settings;

  @override
  _RenderAppbarFilter createRenderObject(BuildContext context) =>
      _RenderAppbarFilter(settings);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderAppbarFilter renderObject,
  ) {
    renderObject.settings = settings;
  }
}

class _RenderAppbarFilter extends RenderProxyBox {
  _RenderAppbarFilter(this._settings);

  _BlurSettings _settings;
  final _clipLayer = LayerHandle<ClipRectLayer>();
  Rect? _lastBounds;
  ui.ImageFilter? _filter;

  // SlideTransition can move a retained route without repainting its body.
  void _listen(bool enabled) {
    final route = _settings.route;
    for (final animation in [route?.animation, route?.secondaryAnimation]) {
      if (enabled) {
        animation?.addListener(markNeedsPaint);
      } else {
        animation?.removeListener(markNeedsPaint);
      }
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _listen(true);
  }

  @override
  void detach() {
    _listen(false);
    super.detach();
  }

  set settings(_BlurSettings value) {
    if (_settings == value) return;
    final rebind = attached && _settings.route != value.route;
    if (rebind) _listen(false);
    _settings = value;
    if (rebind) _listen(true);
    _filter = null;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  /// Shader uniforms from index 2 (0 and 1 hold the input texture size).
  /// [bounds] and [viewport] are in the input texture's device pixels.
  List<double> _uniforms(Rect bounds, Size viewport, {required bool vertical}) {
    final s = _settings;
    return <double>[
      bounds.left,
      bounds.top,
      bounds.width,
      bounds.height,
      s.color.r,
      s.color.g,
      s.color.b,
      s.color.a,
      vertical ? 0 : 1,
      vertical ? 1 : 0,
      viewport.width,
      viewport.height,
      s.sigma * s.pixelRatio,
      s.blurStrength,
    ];
  }

  ui.ImageFilter _buildFilter(Rect bounds) {
    final s = _settings;
    final ratio = s.pixelRatio;
    final pixels = Rect.fromLTWH(
      bounds.left * ratio,
      bounds.top * ratio,
      bounds.width * ratio,
      bounds.height * ratio,
    );
    for (final shader in [s.vertical, s.horizontal]) {
      final values = _uniforms(
        pixels,
        s.viewport,
        vertical: shader == s.vertical,
      );
      for (var i = 0; i < values.length; i++) {
        shader.setFloat(i + 2, values[i]);
      }
    }
    // Filter along the gradient first. Horizontal samples then share a sigma.
    return ui.ImageFilter.compose(
      outer: ui.ImageFilter.shader(s.horizontal),
      inner: ui.ImageFilter.shader(s.vertical),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final bounds = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    final margin = (_settings.sigma * 3).ceilToDouble();
    if (!ui.ImageFilter.isShaderFilterSupported) {
      _paintSampled(context, offset, bounds, margin);
      return;
    }
    if (_filter == null || _lastBounds != bounds) {
      _filter = _buildFilter(bounds);
      _lastBounds = bounds;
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

  void _paintSampled(
    PaintingContext context,
    Offset offset,
    Rect bounds,
    double margin,
  ) {
    final s = _settings;
    final ratio = s.pixelRatio;
    final scaleX = bounds.width / size.width * ratio;
    final scaleY = bounds.height / size.height * ratio;
    // Start the cropped image on a whole screen pixel. At fractional pixel
    // ratios it would otherwise resample the page and leave faint stripes.
    final left = (bounds.left * ratio - margin * scaleX).floorToDouble();
    final top = (bounds.top * ratio - margin * scaleY).floorToDouble();
    final local = Rect.fromLTWH(
      bounds.left * ratio - left,
      bounds.top * ratio - top,
      bounds.width * ratio,
      bounds.height * ratio,
    );
    // The screen's far edges, measured inside the cropped image.
    final viewport = Size(s.viewport.width - left, s.viewport.height - top);
    context.addLayer(
      SampledBackdropLayer(
        prepass: (
          shader: s.vertical,
          uniforms: _uniforms(local, viewport, vertical: true),
        ),
        shader: s.horizontal,
        uniforms: _uniforms(local, viewport, vertical: false),
        bounds: Rect.fromLTRB(
          offset.dx - local.left / scaleX,
          offset.dy - local.top / scaleY,
          offset.dx + size.width + margin,
          offset.dy + size.height + margin,
        ),
        pixelsPerUnit: Offset(scaleX, scaleY),
      ),
    );
  }

  @override
  void dispose() {
    _clipLayer.layer = null;
    super.dispose();
  }
}
