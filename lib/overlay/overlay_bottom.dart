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
    final isLight = Theme.of(context).brightness == Brightness.light;
    final foreground = isLight ? Colors.black87 : Colors.white;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 10, 15),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: title.isEmpty
                    ? const SizedBox.shrink()
                    : Text(
                        title,
                        style: TextStyle(
                          color: foreground,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              IconButton(
                padding: const EdgeInsets.all(10),
                constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(
                  Icons.close_rounded,
                  size: 21,
                  color: foreground.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
          Flexible(
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.only(top: 4, right: 10, bottom: 4),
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
    final isDark = theme.brightness == Brightness.dark;
    final color = isDark
        ? const Color(0xFF1E1E1E)
        : const Color(0xFFE8E8E8);
    final type = roleUi.bottomSheetType;
    final resolvedColor = theme.bottomSheetTheme.backgroundColor ?? color;
    return TouchReactiveSurface(
      color: type == OverlayBottomType.classic ? resolvedColor : null,
      borderRadius: _borderRadius,
      pullSensitivity: 0.25,
      clipChild: type == OverlayBottomType.classic,
      child: switch (type) {
        OverlayBottomType.classic => child,
        OverlayBottomType.liquidGlass => WidgetLiquidGlass(
          borderRadius: _borderRadius,
          tint: resolvedColor.withValues(alpha: 0.6),
          blur: 5,
          edgeWidth: 35,
          lightRimIntensity: isDark ? 0.01 : 0.07,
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
