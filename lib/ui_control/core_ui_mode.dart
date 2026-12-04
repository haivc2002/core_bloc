import 'dart:io';

import 'package:core_bloc/core_bloc.dart';
import 'package:flutter/material.dart';

/// Active [CoreUiRole] for the current [CoreUiMode].
CoreUiRole get roleUi => CoreUiMode.role;

/// Configure once in main, before runApp. Defaults to [CoreUi.platform].
abstract final class CoreUiMode {
  static CoreUi _mode = CoreUi.platform;

  static CoreUiRole _role = CoreUi.platform.defaultRole;

  static CoreUi get mode => _mode;

  static CoreUiRole get role => _role;

  static void initialized(CoreUi mode, {CoreUiRole? role}) {
    _mode = mode;
    _role = role ?? mode.defaultRole;
  }
}

/// Abstraction for UI metrics and behavior per UI mode.
///
/// Extend this class to introduce new UI roles or override specific tokens
/// without modifying existing consumers or role classes (Open-Closed Principle).
abstract class CoreUiRole {
  const CoreUiRole();

  /// Runtime OS information, overridable by platform adapters and tests.
  String get operatingSystem => Platform.operatingSystem;

  String get operatingSystemVersion => Platform.operatingSystemVersion;

  bool get usesLiquidGlass {
    if (operatingSystem != 'ios') return false;
    final match = RegExp(
      r'(?:Version|iOS|iPhone OS)\s+(\d+)|^(\d+)(?:\.|$)',
      caseSensitive: false,
    ).firstMatch(operatingSystemVersion.trim());
    final major = int.tryParse(match?.group(1) ?? match?.group(2) ?? '');
    return major != null && major >= 26;
  }

  /// ROLE MANAGER
  /// ========================================================================

  /// Touch lighting, press scale, dragging and release motion.
  bool get enableTouchFeedback;

  Widget overlaySnackBar(
    Color? backGroundColor,
    IconData? icon,
    String message,
    String? title,
    Color? contentColor,
    Duration? autoDismissAfter,
  );

  WidgetAppbarType get appBarType => WidgetAppbarType.classic;

  OverlayDialogType get dialogType => OverlayDialogType.classic;

  OverlayBottomType get bottomSheetType => OverlayBottomType.classic;

  WidgetBottomNavigationBarType get bottomNavigationBarType;

  /// Automatic body extension requires a directly supplied vertical scroll view.
  /// Override to support additional scrollable widgets without changing BaseView.
  bool canExtendScaffoldBody(Widget? body) => switch (body) {
    WidgetListView() || ListWheelScrollView() => true,
    ScrollView(:final scrollDirection) ||
    SingleChildScrollView(:final scrollDirection) ||
    NestedScrollView(:final scrollDirection) ||
    PageView(:final scrollDirection) ||
    ReorderableListView(:final scrollDirection) ||
    ReorderableList(:final scrollDirection) ||
    AnimatedList(:final scrollDirection) ||
    AnimatedGrid(:final scrollDirection) => scrollDirection == Axis.vertical,
    Scrollable(:final axisDirection) =>
      axisDirection == AxisDirection.up || axisDirection == AxisDirection.down,
    _ => false,
  };

  /// Whether this bottom bar paints over the Scaffold body.
  bool extendBodyFor(Widget? bottomNavigationBar) => false;

  /// Whether this app bar paints over the Scaffold body.
  bool extendBodyBehindAppBarFor(PreferredSizeWidget? appBar) =>
      appBar is WidgetAppbar &&
      appBarType == WidgetAppbarType.liquidGlass;
}
