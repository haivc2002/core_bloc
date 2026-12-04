import 'dart:async';

import 'package:core_bloc/common/color_opacity.dart';
import 'package:core_bloc/overlay/touch_reactive_surface.dart';
import 'package:core_bloc/widget/widget_liquid_glass.dart';
import 'package:flutter/material.dart';

enum OverlaySnackBarType { classic, liquidGlass }

class OverlaySnackBar extends StatelessWidget {
  final Color? backGroundColor;
  final IconData? icon;
  final String message;
  final String? title;
  final Color? contentColor;
  final OverlaySnackBarType type;
  final bool enableTouchFeedback;

  /// Restarts after the last pointer is released; null disables this timer.
  final Duration? autoDismissAfter;

  const OverlaySnackBar(
    this.backGroundColor,
    this.icon,
    this.message,
    this.title, {
    super.key,
    this.type = OverlaySnackBarType.liquidGlass,
    this.contentColor,
    this.enableTouchFeedback = true,
    this.autoDismissAfter,
  });

  @override
  Widget build(BuildContext context) {
    return autoDismissAfter == null
        ? _handleTypeSnackBar(context)
        : _SnackBarInteractionLifetime(
            duration: autoDismissAfter!,
            child: _handleTypeSnackBar(context),
          );
  }

  Widget get _content {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: 16,
        vertical: title == null ? 15 : 6,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, color: contentColor),
            const SizedBox(width: 15),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (title != null && title!.isNotEmpty)
                  Text(
                    title!,
                    style: TextStyle(
                      color: contentColor,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                Text(message, style: TextStyle(color: contentColor)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _handleTypeSnackBar(BuildContext context) {
    final theme = Theme.of(context);
    final bgTheme =
        theme.snackBarTheme.backgroundColor ??
        theme.colorScheme.surfaceContainerHighest;
    final resultBackground = backGroundColor ?? bgTheme;

    return switch (type) {
      OverlaySnackBarType.classic => _classicSnackBar(resultBackground),
      OverlaySnackBarType.liquidGlass => WidgetLiquidGlass(
        borderRadius: BorderRadius.all(Radius.circular(30)),
        tint: resultBackground.op7,
        blur: 1,
        edgeWidth: 14,
        lightRimIntensity: 0.02,
        darkRimIntensity: 0.02,
        pressedScale: 1.05,
        pullSensitivity: 0.2,
        enableTouchFeedback: enableTouchFeedback,
        shadows: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 12,
            offset: Offset(0, 3),
          ),
        ],
        child: _content,
      ),
    };
  }

  Widget _classicSnackBar(Color color) {
    if (enableTouchFeedback) {
      return TouchReactiveSurface(
        color: color,
        borderRadius: const BorderRadius.all(Radius.circular(10)),
        glowOpacity: 0.56,
        rimOpacity: 1,
        child: _content,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.all(Radius.circular(10)),
      ),
      child: _content,
    );
  }
}

class _SnackBarInteractionLifetime extends StatefulWidget {
  const _SnackBarInteractionLifetime({
    required this.duration,
    required this.child,
  });

  final Duration duration;
  final Widget child;

  @override
  State<_SnackBarInteractionLifetime> createState() =>
      _SnackBarInteractionLifetimeState();
}

class _SnackBarInteractionLifetimeState
    extends State<_SnackBarInteractionLifetime> {
  final _pointers = <int>{};
  Animation<double>? _animation;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final animation = context
        .findAncestorWidgetOfExactType<SnackBar>()
        ?.animation;
    if (!identical(animation, _animation)) {
      _animation?.removeStatusListener(_onAnimationStatus);
      _animation = animation;
      _animation?.addStatusListener(_onAnimationStatus);
    }
    _restartTimer();
  }

  @override
  void didUpdateWidget(_SnackBarInteractionLifetime oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _restartTimer();
    }
  }

  void _onAnimationStatus(AnimationStatus status) => _restartTimer();

  void _restartTimer() {
    _timer?.cancel();
    if (_pointers.isNotEmpty ||
        (_animation != null && !_animation!.isCompleted)) {
      return;
    }
    _timer = Timer(widget.duration, () {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .hideCurrentSnackBar(reason: SnackBarClosedReason.timeout);
    });
  }

  void _release(int pointer) {
    if (_pointers.remove(pointer) && _pointers.isEmpty) {
      _restartTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _animation?.removeStatusListener(_onAnimationStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      _pointers.add(event.pointer);
      _timer?.cancel();
    },
    onPointerUp: (event) => _release(event.pointer),
    onPointerCancel: (event) => _release(event.pointer),
    child: widget.child,
  );
}
