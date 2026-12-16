import 'dart:async';

import 'package:core_bloc/common/color_opacity.dart';
import 'package:core_bloc/common/liquid_backdrop_sampler.dart';
import 'package:core_bloc/widget/widget_liquid_glass.dart';
import 'package:flutter/foundation.dart' show listEquals;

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

    Widget? leadingWidget = _buildLeading(
      context,
      leading: leading,
      automaticallyImplyLeading: automaticallyImplyLeading,
    );

    Widget? titleWidget = title;
    List<Widget>? actionWidgets = actions;

    if (route != null) {
      if (leadingWidget != null) {
        if (leadingTransitionTag != null) {
          leadingWidget = Hero(
            tag: leadingTransitionTag!,
            transitionOnUserGestures: true,
            createRectTween: (begin, end) => RectTween(begin: begin, end: end),
            flightShuttleBuilder: _leadingFlight,
            placeholderBuilder: (_, size, _) => SizedBox.fromSize(size: size),
            child: leadingWidget,
          );
        }
      }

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

    return BlocBuilder<PullProgressCubit, double>(
      bloc: cubit,
      builder: (context, currentPullProgress) {
        final extraHeight = currentPullProgress * 0.4;
        final currentToolbarHeight = toolbarHeight + extraHeight;

        Widget appBar;
        if (animation == null) {
          appBar = _buildAppBar(
            context,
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
                context,
                currentToolbarHeight,
                resolvedLeadingWidth,
                leadingWidget != null
                    ? _FixedPosition(
                        animation: animation,
                        secondaryAnimation: route!.secondaryAnimation!,
                        horizontalPaintOffset: dx,
                        child: leadingWidget,
                      )
                    : null,
                titleWidget,
                actionWidgets
                    ?.map((a) =>
                          Transform.translate(offset: Offset(dx, 0), child: a),
                    ).toList(),
              );
            },
          );
        }

        return OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0.0,
          maxHeight: double.infinity,
          child: appBar,
        );
      },
    );
  }

  AppBar _buildAppBar(
    BuildContext context,
    double currentToolbarHeight,
    double? resolvedLeadingWidth,
    Widget? leadingWidget,
    Widget? titleWidget,
    List<Widget>? actionWidgets,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final appBarTheme = AppBarTheme.of(context);
    // An explicit background prevents Material 3's scrolled-under fallback.
    final defaultBackground =
        theme.useMaterial3 || colors.brightness == Brightness.dark
        ? colors.surface
        : colors.primary;
    final resolvedBackground =
        backgroundColor ?? appBarTheme.backgroundColor ?? defaultBackground;
    final backdrop = _buildBackground(context, color: resolvedBackground);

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
      forceMaterialTransparency: backdrop != null || resolvedBackground.a == 0,
      clipBehavior: _type == WidgetAppbarType.liquidGlass ? Clip.none : null,
      backgroundColor: resolvedBackground,
      flexibleSpace: backdrop == null
          ? null
          : SizedBox(
              // WidgetAppbar's OverflowBox deliberately allows extra height.
              // Bound the background without clipping the leading's motion.
              height: currentToolbarHeight + MediaQuery.paddingOf(context).top,
              child: backdrop,
            ),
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

  Widget? _buildBackground(BuildContext context, {required Color color}) =>
      switch (_type) {
        WidgetAppbarType.classic => null,
        WidgetAppbarType.liquidGlass => _LiquidAppBarBackground(color: color),
      };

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
    return Center(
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
  }

  Widget _leadingContent(BuildContext context, Widget child) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        splashFactory: NoSplash.splashFactory,
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
      ),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: (IconButtonTheme.of(context).style ?? const ButtonStyle())
              .copyWith(
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                splashFactory: NoSplash.splashFactory,
              ),
        ),
        child: child,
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
    final from = (fromContext.widget as Hero).child;
    final to = (toContext.widget as Hero).child;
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

    final from = glassOf((fromContext.widget as Hero).child);
    final to = glassOf((toContext.widget as Hero).child);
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

  @override
  void paint(PaintingContext context, Offset offset) {
    // Keep the route compensation in paint so Hero measures the toolbar slot.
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
    final double opacity = _enableFadeAndBlur ? _getOpacity() : 1.0;
    final int alpha = (opacity * 255).round();
    final double sigma = _enableFadeAndBlur ? _getBlurSigma() : 0.0;
    if (alpha == 0) return;
    void paintTransform(PaintingContext ctx, Offset off) {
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
/// overflowing interactive leading widgets stay visible. A native-resolution
/// finish joins the last 3 clear pixels to the scene without a resampling seam.
/// Renderers without shader filters retain the color gradient.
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

  ui.FragmentShader? _shader;
  ui.FragmentShader? _horizontal;
  ui.FragmentShader? _resolve;

  @override
  void initState() {
    super.initState();
    if (!ui.ImageFilter.isShaderFilterSupported) return;
    _program != null && LiquidBackdropSampler.isReady
        ? _createShaders(_program!)
        : _loadProgram().then(_onProgramLoaded, onError: _onProgramError);
  }

  void _createShaders(ui.FragmentProgram program) {
    _shader = LiquidBackdropSampler.createShader(program);
    _horizontal = LiquidBackdropSampler.createShader(program);
    _resolve = LiquidBackdropSampler.createShader(program);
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
    _shader?.dispose();
    _horizontal?.dispose();
    _resolve?.dispose();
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
          child: _shader == null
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
          ) : _AppbarFilter(
            shader: _shader!,
            horizontal: _horizontal!,
            resolve: _resolve!,
            color: widget.color,
            sigma: widget.sigma,
            blurStrength: widget.blurStrength,
            pixelRatio: View.of(context).devicePixelRatio,
            viewportSize: View.of(context).physicalSize,
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
  }
}

class _AppbarFilter extends SingleChildRenderObjectWidget {
  const _AppbarFilter({
    required this.shader,
    required this.horizontal,
    required this.resolve,
    required this.color,
    required this.sigma,
    required this.blurStrength,
    required this.pixelRatio,
    required this.viewportSize,
    required super.child,
  });

  final ui.FragmentShader shader;
  final ui.FragmentShader horizontal;
  final ui.FragmentShader resolve;
  final Color color;
  final double sigma;
  final double blurStrength;
  final double pixelRatio;
  final Size viewportSize;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderAppbarFilter(
    shader,
    horizontal,
    resolve,
    color,
    sigma,
    blurStrength,
    pixelRatio,
    viewportSize,
  );

  @override
  void updateRenderObject(
      BuildContext context,
      _RenderAppbarFilter renderObject
      ) {
    renderObject.update(
      shader,
      horizontal,
      resolve,
      color,
      sigma,
      blurStrength,
      pixelRatio,
      viewportSize,
    );
  }
}

class _RenderAppbarFilter extends RenderProxyBox {
  _RenderAppbarFilter(
      this._shader,
      this._horizontal,
      this._resolve,
      this._color,
      this._sigma,
      this._blurStrength,
      this._pixelRatio,
      this._viewportSize,
      );

  ui.FragmentShader _shader;
  ui.FragmentShader _horizontal;
  ui.FragmentShader _resolve;
  Color _color;
  double _sigma;
  double _blurStrength;
  double _pixelRatio;
  Size _viewportSize;
  final _clipLayer = LayerHandle<ClipRectLayer>();
  List<double>? _lastValues;
  ui.ImageFilter? _filter;

  void update(
      ui.FragmentShader shader,
      ui.FragmentShader horizontal,
      ui.FragmentShader resolve,
      Color color,
      double sigma,
      double blurStrength,
      double pixelRatio,
      Size viewportSize,
      ) {
    if (_shader == shader &&
        _horizontal == horizontal &&
        _resolve == resolve &&
        _color == color &&
        _sigma == sigma &&
        _blurStrength == blurStrength &&
        _pixelRatio == pixelRatio &&
        _viewportSize == viewportSize) {
      return;
    }
    if (_shader != shader ||
        _horizontal != horizontal ||
        _resolve != resolve ||
        _pixelRatio != pixelRatio ||
        _viewportSize != viewportSize ||
        _sigma != sigma ||
        _blurStrength != blurStrength) {
      _filter = null;
    }
    _shader = shader;
    _horizontal = horizontal;
    _resolve = resolve;
    _color = color;
    _sigma = sigma;
    _blurStrength = blurStrength;
    _pixelRatio = pixelRatio;
    _viewportSize = viewportSize;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  BackdropFilterLayer? get layer => super.layer as BackdropFilterLayer?;

  @override
  void paint(PaintingContext context, Offset offset) {
    if (size.isEmpty) return;
    final bounds = MatrixUtils.transformRect(
      getTransformTo(null),
      Offset.zero & size,
    );
    final scale = 1 / _pixelRatio;
    final values = <double>[
      bounds.left * _pixelRatio * scale,
      bounds.top * _pixelRatio * scale,
      bounds.width * _pixelRatio * scale,
      bounds.height * _pixelRatio * scale,
      _color.r,
      _color.g,
      _color.b,
      _color.a,
    ];
    // Shader image filters snapshot their uniforms. Keep the same native
    // filter as content scrolls; refresh only for color/geometry changes.
    if (_filter == null || !listEquals(_lastValues, values)) {
      for (var i = 0; i < values.length; i++) {
        _shader.setFloat(i + 2, values[i]);
        _horizontal.setFloat(i + 2, values[i]);
      }
      _horizontal.setFloat(10, 1);
      _horizontal.setFloat(11, 0);
      _horizontal.setFloat(12, 1);
      _horizontal.setFloat(13, _viewportSize.width * scale);
      _horizontal.setFloat(14, _viewportSize.height * scale);
      _shader.setFloat(10, 0);
      _shader.setFloat(11, 1);
      _shader.setFloat(12, 1);
      _shader.setFloat(13, _viewportSize.width * scale);
      _shader.setFloat(14, _viewportSize.height * scale);
      for (final shader in [_shader, _horizontal]) {
        shader.setFloat(15, _sigma);
        shader.setFloat(16, _blurStrength);
      }
      final downsample = ui.ImageFilter.matrix(
        Matrix4.diagonal3Values(scale, scale, 1).storage,
        filterQuality: ui.FilterQuality.low,
      );
      final vertical = ui.ImageFilter.compose(
        outer: ui.ImageFilter.shader(_shader),
        inner: downsample,
      );
      final horizontal = ui.ImageFilter.compose(
        outer: ui.ImageFilter.shader(_horizontal),
        inner: vertical,
      );
      final upsample = ui.ImageFilter.compose(
        outer: ui.ImageFilter.matrix(
          (Matrix4.diagonal3Values(1 / scale, 1 / scale, 1)..setTranslationRaw(
            (1 - 1 / scale) / _pixelRatio,
            (1 - 1 / scale) / _pixelRatio,
            0,
          )).storage,
          filterQuality: ui.FilterQuality.low,
        ),
        inner: horizontal,
      );
      final resolveValues = <double>[
        bounds.left * _pixelRatio,
        bounds.top * _pixelRatio,
        bounds.width * _pixelRatio,
        bounds.height * _pixelRatio,
        _color.r,
        _color.g,
        _color.b,
        _color.a,
        0,
        0,
        _pixelRatio,
        _viewportSize.width,
        _viewportSize.height,
        _sigma,
        _blurStrength,
      ];
      for (var i = 0; i < resolveValues.length; i++) {
        _resolve.setFloat(i + 2, resolveValues[i]);
      }
      final resolve = ui.ImageFilter.shader(_resolve);
      _filter = _sigma == 0
          ? resolve
          : ui.ImageFilter.compose(outer: resolve, inner: upsample);
      _lastValues = values;
    }
    layer ??= BackdropFilterLayer();
    layer!.filter = _filter;
    layer!.blendMode = BlendMode.srcOver;
    _clipLayer.layer = context.pushClipRect(
      needsCompositing,
      offset,
      (Offset.zero & size).inflate((_sigma * 3).ceilToDouble()),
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
