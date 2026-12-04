import 'package:core_bloc/overlay/overlay_snack_bar.dart';
import 'package:core_bloc/widget/widget_bottom_navigation_bar.dart';
import 'package:flutter/material.dart';
import 'package:core_bloc/ui_control/core_ui_mode.dart';

class ThoroughbredRole extends CoreUiRole {
  const ThoroughbredRole();

  @override
  bool get enableTouchFeedback => true;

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
      type: OverlaySnackBarType.classic,
      enableTouchFeedback: enableTouchFeedback,
    );
  }

  @override
  WidgetBottomNavigationBarType get bottomNavigationBarType => WidgetBottomNavigationBarType.classic;
}
