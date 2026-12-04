import 'package:core_bloc/overlay/touch_reactive_surface.dart';
import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:core_bloc/widget/widget_liquid_glass.dart';
import 'package:flutter/material.dart';

enum OverlayBottomType { classic, liquidGlass }

class OverlayBottom extends StatelessWidget {
  static const _borderRadius = BorderRadius.all(Radius.circular(30));
  final String title;
  final Widget body;
  const OverlayBottom({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.8,
      ),
      child: Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 20),
        child: _buildSurface(context, _buildContent(context)),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            Text(
              title,
              style: TextStyle(
                color: Theme.of(context).brightness == Brightness.light
                    ? Colors.black87
                    : Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          Flexible(
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: body,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSurface(BuildContext context, Widget child) {
    final theme = Theme.of(context);
    final color = theme.brightness == Brightness.dark
        ? const Color(0xFF1E1E1E)
        : const Color(0xFFE8E8E8);
    final type = roleUi.bottomSheetType;
    return TouchReactiveSurface(
      color: type == OverlayBottomType.classic ? color : Colors.transparent,
      borderRadius: _borderRadius,
      pullSensitivity: 0.25,
      clipChild: type == OverlayBottomType.classic,
      child: switch (type) {
        OverlayBottomType.classic => child,
        OverlayBottomType.liquidGlass => WidgetLiquidGlass(
          borderRadius: _borderRadius,
          tint: (theme.bottomSheetTheme.backgroundColor ?? color).withValues(
            alpha: 0.65,
          ),
          blur: 4,
          edgeWidth: 18,
          lightRimIntensity: 0.04,
          darkRimIntensity: 0.04,
          enableTouchFeedback: false,
          shadows: const [
            BoxShadow(
              color: Color(0x18000000),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
          child: child,
        ),
      },
    );
  }
}
