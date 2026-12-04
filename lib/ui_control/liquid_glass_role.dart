import 'package:core_bloc/core_bloc.dart';
import 'package:flutter/material.dart';

class LiquidGlassRole extends CoreUiRole {
  const LiquidGlassRole();

  @override
  bool get enableTouchFeedback => true;

  @override
  OverlayDialogType get dialogType => OverlayDialogType.liquidGlass;

  @override
  OverlayBottomType get bottomSheetType => OverlayBottomType.liquidGlass;

  @override
  Widget overlaySnackBar(
    Color? backGroundColor,
    IconData? icon,
    String message,
    String? title,
    Color? contentColor,
    Duration? autoDismissAfter,
  ) {
    return OverlaySnackBar(
      backGroundColor,
      icon,
      message,
      title,
      autoDismissAfter: autoDismissAfter,
      contentColor: contentColor,
      type: OverlaySnackBarType.liquidGlass,
      enableTouchFeedback: enableTouchFeedback,
    );
  }

  @override
  WidgetAppbarType get appBarType => WidgetAppbarType.liquidGlass;

  @override
  bool extendBodyFor(Widget? bottomNavigationBar) =>
      bottomNavigationBar is WidgetBottomNavigationBar;

  @override
  WidgetBottomNavigationBarType get bottomNavigationBarType => WidgetBottomNavigationBarType.liquidGlass;

}
