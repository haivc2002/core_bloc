import 'package:core_bloc/base/base_view_scope.dart';
import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:core_bloc/widget/widget_list_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Applies core scaffold behavior at its actual position in the widget tree.
///
/// May be nested inside Builder, WidgetLayout, SizedBox, Column or Stack.
/// Loading/error affects the body while the app bar and bottom bar stay mounted.
/// Outside BaseView it still applies UI-role and list-inset behavior.
class WidgetScaffold extends StatelessWidget {
  const WidgetScaffold({
    super.key,
    this.scaffoldKey,
    this.appBar,
    this.body,
    this.floatingActionButton,
    this.floatingActionButtonLocation,
    this.floatingActionButtonAnimator,
    this.persistentFooterButtons,
    this.persistentFooterAlignment = AlignmentDirectional.centerEnd,
    this.persistentFooterDecoration,
    this.drawer,
    this.onDrawerChanged,
    this.endDrawer,
    this.onEndDrawerChanged,
    this.bottomNavigationBar,
    this.bottomSheet,
    this.backgroundColor,
    this.resizeToAvoidBottomInset,
    this.primary = true,
    this.drawerDragStartBehavior = DragStartBehavior.start,
    this.extendBody = false,
    this.drawerBarrierDismissible = true,
    this.extendBodyBehindAppBar = false,
    this.drawerScrimColor,
    this.bottomSheetScrimBuilder,
    this.drawerEdgeDragWidth,
    this.drawerEnableOpenDragGesture = true,
    this.endDrawerEnableOpenDragGesture = true,
    this.restorationId,
  });

  /// Key for accessing the underlying native ScaffoldState.
  /// The normal widget key belongs to WidgetScaffold itself.
  final Key? scaffoldKey;
  final PreferredSizeWidget? appBar;
  final Widget? body;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation? floatingActionButtonLocation;
  final FloatingActionButtonAnimator? floatingActionButtonAnimator;
  final List<Widget>? persistentFooterButtons;
  final AlignmentDirectional persistentFooterAlignment;
  final BoxDecoration? persistentFooterDecoration;
  final Widget? drawer;
  final DrawerCallback? onDrawerChanged;
  final Widget? endDrawer;
  final DrawerCallback? onEndDrawerChanged;
  final Widget? bottomNavigationBar;
  final Widget? bottomSheet;
  final Color? backgroundColor;
  final bool? resizeToAvoidBottomInset;
  final bool primary;
  final DragStartBehavior drawerDragStartBehavior;
  final bool extendBody;
  final bool drawerBarrierDismissible;
  final bool extendBodyBehindAppBar;
  final Color? drawerScrimColor;
  final Widget? Function(BuildContext, Animation<double>)?
  bottomSheetScrimBuilder;
  final double? drawerEdgeDragWidth;
  final bool drawerEnableOpenDragGesture;
  final bool endDrawerEnableOpenDragGesture;
  final String? restorationId;

  /// Compatibility adapter for BaseViews that still return a native Scaffold.
  factory WidgetScaffold.fromScaffold(Scaffold scaffold) => WidgetScaffold(
    scaffoldKey: scaffold.key,
    appBar: scaffold.appBar,
    body: scaffold.body,
    floatingActionButton: scaffold.floatingActionButton,
    floatingActionButtonLocation: scaffold.floatingActionButtonLocation,
    floatingActionButtonAnimator: scaffold.floatingActionButtonAnimator,
    persistentFooterButtons: scaffold.persistentFooterButtons,
    persistentFooterAlignment: scaffold.persistentFooterAlignment,
    persistentFooterDecoration: scaffold.persistentFooterDecoration,
    drawer: scaffold.drawer,
    onDrawerChanged: scaffold.onDrawerChanged,
    endDrawer: scaffold.endDrawer,
    onEndDrawerChanged: scaffold.onEndDrawerChanged,
    bottomNavigationBar: scaffold.bottomNavigationBar,
    bottomSheet: scaffold.bottomSheet,
    backgroundColor: scaffold.backgroundColor,
    resizeToAvoidBottomInset: scaffold.resizeToAvoidBottomInset,
    primary: scaffold.primary,
    drawerDragStartBehavior: scaffold.drawerDragStartBehavior,
    extendBody: scaffold.extendBody,
    drawerBarrierDismissible: scaffold.drawerBarrierDismissible,
    extendBodyBehindAppBar: scaffold.extendBodyBehindAppBar,
    drawerScrimColor: scaffold.drawerScrimColor,
    bottomSheetScrimBuilder: scaffold.bottomSheetScrimBuilder,
    drawerEdgeDragWidth: scaffold.drawerEdgeDragWidth,
    drawerEnableOpenDragGesture: scaffold.drawerEnableOpenDragGesture,
    endDrawerEnableOpenDragGesture: scaffold.endDrawerEnableOpenDragGesture,
    restorationId: scaffold.restorationId,
  );

  @override
  Widget build(BuildContext context) {
    final statusView = BaseViewScope.maybeOf(context)?.statusView;
    final rawBody = body;
    final autoExtend = roleUi.canExtendScaffoldBody(rawBody);
    final effectiveExtendBody =
        extendBody || (autoExtend && roleUi.extendBodyFor(bottomNavigationBar));
    final effectiveExtendBehindAppBar =
        extendBodyBehindAppBar ||
        (autoExtend && roleUi.extendBodyBehindAppBarFor(appBar));
    final paddedBody = rawBody is WidgetListView
        ? _padListBody(
            rawBody,
            addTopInset: effectiveExtendBehindAppBar && appBar != null,
          )
        : rawBody;

    // Consume this view's status once; nested BaseViews create a fresh scope.
    return BaseViewScope(
      statusView: null,
      child: Scaffold(
        key: scaffoldKey,
        appBar: appBar,
        floatingActionButton: floatingActionButton,
        floatingActionButtonLocation: floatingActionButtonLocation,
        floatingActionButtonAnimator: floatingActionButtonAnimator,
        persistentFooterButtons: persistentFooterButtons,
        persistentFooterAlignment: persistentFooterAlignment,
        persistentFooterDecoration: persistentFooterDecoration,
        drawer: drawer,
        onDrawerChanged: onDrawerChanged,
        endDrawer: endDrawer,
        onEndDrawerChanged: onEndDrawerChanged,
        bottomNavigationBar: bottomNavigationBar,
        bottomSheet: bottomSheet,
        backgroundColor: backgroundColor,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        primary: primary,
        drawerDragStartBehavior: drawerDragStartBehavior,
        drawerBarrierDismissible: drawerBarrierDismissible,
        drawerScrimColor: drawerScrimColor,
        drawerEdgeDragWidth: drawerEdgeDragWidth,
        drawerEnableOpenDragGesture: drawerEnableOpenDragGesture,
        endDrawerEnableOpenDragGesture: endDrawerEnableOpenDragGesture,
        restorationId: restorationId,
        bottomSheetScrimBuilder:
            bottomSheetScrimBuilder ?? const Scaffold().bottomSheetScrimBuilder,
        extendBody: effectiveExtendBody,
        extendBodyBehindAppBar: effectiveExtendBehindAppBar,
        body: ScaffoldListInsets(
          avoidBottomBar:
              (effectiveExtendBody && bottomNavigationBar != null) ||
              ScaffoldListInsets.avoidBottomBarOf(context),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Visibility(
                visible: statusView == null,
                maintainState: true,
                child: paddedBody ?? const SizedBox.shrink(),
              ),
              if (statusView != null) Center(child: statusView),
            ],
          ),
        ),
      ),
    );
  }

  Widget _padListBody(WidgetListView list, {required bool addTopInset}) {
    return Builder(
      builder: (context) => list.copyWith(
        padding: (list.padding ?? defPaddingListView).add(
          EdgeInsets.only(
            top: addTopInset ? MediaQuery.paddingOf(context).top : 0,
            bottom: ScaffoldListInsets.bottomPaddingOf(context),
          ),
        ),
      ),
    );
  }
}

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