import 'package:core_bloc/widget/widget_appbar.dart';
import 'package:core_bloc/overlay/overlay_dialog.dart';
import 'package:core_bloc/overlay/overlay_bottom.dart';
import 'package:core_bloc/ui_control/thoroughbred_role.dart';
import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:core_bloc/ui_control/liquid_glass_role.dart';
import 'package:core_bloc/widget/widget_bottom_navigation_bar.dart';
import 'package:flutter/material.dart';

class PlatformRole extends CoreUiRole {
  const PlatformRole();

  @override
  bool get enableTouchFeedback => true;

  @override
  OverlayDialogType get dialogType =>
      (usesLiquidGlass ? const LiquidGlassRole() : const ThoroughbredRole())
          .dialogType;

  @override
  OverlayBottomType get bottomSheetType =>
      (usesLiquidGlass ? const LiquidGlassRole() : const ThoroughbredRole())
          .bottomSheetType;

  @override
  Widget overlaySnackBar(
    Color? backGroundColor,
    IconData? icon,
    String message,
    String? title,
    Color? contentColor,
    Duration? autoDismissAfter,
  ) {
    return (usesLiquidGlass
            ? const LiquidGlassRole()
            : const ThoroughbredRole())
        .overlaySnackBar(
          backGroundColor,
          icon,
          message,
          title,
          contentColor,
          autoDismissAfter,
        );
  }

  @override
  WidgetAppbarType get appBarType =>
      (usesLiquidGlass ? const LiquidGlassRole() : const ThoroughbredRole())
          .appBarType;

  @override
  bool extendBodyFor(Widget? bottomNavigationBar) => usesLiquidGlass
      ? const LiquidGlassRole().extendBodyFor(bottomNavigationBar)
      : super.extendBodyFor(bottomNavigationBar);

  @override
  WidgetBottomNavigationBarType get bottomNavigationBarType => usesLiquidGlass
      ? LiquidGlassRole().bottomNavigationBarType
      : ThoroughbredRole().bottomNavigationBarType;


}
