import 'package:flutter/widgets.dart';

/// Passes bottom-bar overlap through tab bodies and nested Scaffolds.
///
/// WidgetScaffold opts direct WidgetListView bodies into this inset. Wrapping a list
/// leaves its padding under the caller's control, just like app bar padding.
class ScaffoldListInsets extends InheritedWidget {
  const ScaffoldListInsets({
    super.key,
    required this.avoidBottomBar,
    required super.child,
  });

  final bool avoidBottomBar;

  static bool avoidBottomBarOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<ScaffoldListInsets>()
          ?.avoidBottomBar ??
      false;

  static double bottomPaddingOf(BuildContext context) =>
      avoidBottomBarOf(context) ? MediaQuery.paddingOf(context).bottom : 0;

  @override
  bool updateShouldNotify(ScaffoldListInsets oldWidget) =>
      avoidBottomBar != oldWidget.avoidBottomBar;
}
