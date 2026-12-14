import 'package:flutter/widgets.dart';

/// Status owned by the nearest BaseView, consumed by WidgetScaffold.
class BaseViewScope extends InheritedWidget {
  const BaseViewScope({
    super.key,
    required this.statusView,
    required super.child,
  });

  final Widget? statusView;

  static BaseViewScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<BaseViewScope>();

  @override
  bool updateShouldNotify(BaseViewScope oldWidget) =>
      statusView != oldWidget.statusView;
}
