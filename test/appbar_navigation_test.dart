import 'dart:ui' as ui;

import 'package:core_bloc/ui_control/core_ui.dart';
import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:core_bloc/widget/widget_appbar.dart';
import 'package:core_bloc/widget/widget_liquid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() {
    final mode = CoreUiMode.mode;
    final role = CoreUiMode.role;
    CoreUiMode.initialized(CoreUi.liquidGlass);
    addTearDown(() => CoreUiMode.initialized(mode, role: role));
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('liquid back stays centered during push and pop on $platform', (
      tester,
    ) async {
      final nav = GlobalKey<NavigatorState>();
      const scene = ValueKey('scene');
      tester.view.devicePixelRatio = 2;
      tester.view.physicalSize = const Size(720, 640);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: ThemeData(platform: platform),
          builder: (_, child) => RepaintBoundary(key: scene, child: child),
          home: const Scaffold(backgroundColor: Colors.white),
        ),
      );
      nav.currentState!.push(_page());
      await tester.pump();
      final glass = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_GlassFilter',
      );
      final blur = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_AppbarFilter',
      );
      for (
        var i = 0;
        i < 40 && (glass.evaluate().isEmpty || blur.evaluate().isEmpty);
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(blur, findsOneWidget);

      var previousRadius = 48.0;
      Future<void> checkFrame(int ms, {bool popping = false}) async {
        await tester.pump(Duration(milliseconds: ms));
        expect(tester.getTopLeft(find.byType(WidgetAppbar)).dx, greaterThan(1));
        expect(tester.getCenter(glass).dx, closeTo(40, 0.1));
        final radius =
            (tester.getCenter(glass).dx - tester.getTopLeft(glass).dx) * 2;
        if (popping) {
          expect(radius, inExclusiveRange(0, previousRadius));
        } else {
          expect(radius, closeTo(48, .1));
        }
        previousRadius = radius;
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(scene),
        );
        final image = (await tester.runAsync(
          () => boundary.toImage(pixelRatio: 2),
        ))!;
        final bytes = (await tester.runAsync(
          () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
        ))!;
        image.dispose();
        int red(int x, int y) => bytes.getUint8(4 * (720 * y + x));
        // The shader rim must track the shrinking button on both sides.
        for (final x in [80 - radius.ceil(), 80 + radius.floor()]) {
          expect(
            [red(x - 1, 56), red(x, 56), red(x + 1, 56)],
            contains(lessThan(250)),
            reason: 'Missing rim near x=$x',
          );
        }
        // On a white scene a moving backdrop must not make a dark seam.
        final top = [for (var x = 0; x < 720; x++) red(x, 6)];
        expect(top.reduce((a, b) => a < b ? a : b), greaterThan(248));
      }

      await checkFrame(125);
      await checkFrame(60);
      await tester.pumpAndSettle();
      nav.currentState!.pop();
      await tester.pump();
      await checkFrame(40, popping: true);
      await checkFrame(30, popping: true);
      await tester.pump(
        Duration(milliseconds: platform == TargetPlatform.android ? 60 : 250),
      );
      expect(tester.getTopLeft(glass).dx, closeTo(40, .1));
      await tester.pumpAndSettle();
    }, skip: !ui.ImageFilter.isShaderFilterSupported);
  }

  testWidgets('cancelled iOS swipe restores the glass back button', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const Scaffold(appBar: WidgetAppbar()),
      ),
    );
    nav.currentState!.push(_page());
    await tester.pumpAndSettle();
    final button = find.byType(WidgetLiquidGlass);
    double radius() =>
        tester.getCenter(button).dx - tester.getTopLeft(button).dx;
    final initial = radius();
    final gesture = await tester.startGesture(const Offset(2, 280));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(180, 0));
    await tester.pump();
    final partial = radius();
    expect(partial, inExclusiveRange(0, initial));
    await gesture.moveBy(const Offset(-80, 0));
    await tester.pump();
    expect(radius(), inExclusiveRange(partial, initial));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(radius(), closeTo(initial, .1));
    expect(tester.getCenter(button).dx, closeTo(40, .1));
  });

  testWidgets('matching app bars share one stationary glass during flight', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: const Scaffold(
          appBar: WidgetAppbar(
            leading: IconButton(onPressed: null, icon: Icon(Icons.add)),
          ),
        ),
      ),
    );
    nav.currentState!.push(_page());
    await tester.pump();
    for (final push in [true, false]) {
      if (!push) {
        nav.currentState!.pop();
        await tester.pump();
      }
      await tester.pump(const Duration(milliseconds: 130));
      final lens = find.byType(WidgetLiquidGlass);
      expect(lens, findsOneWidget);
      expect(tester.getCenter(lens).dx, closeTo(40, .1));
      expect(tester.getTopLeft(lens).dx, closeTo(16, .1));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('long press hides the liquid back tooltip and tap still pops', (
    tester,
  ) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const Scaffold()),
    );
    nav.currentState!.push(_page());
    await tester.pumpAndSettle();
    final back = find.byType(BackButton);
    final gesture = await tester.startGesture(tester.getCenter(back));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Back'), findsNothing);
    await gesture.cancel();
    await tester.pumpAndSettle();
    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(nav.currentState!.canPop(), isFalse);
  });
}

MaterialPageRoute<void> _page() => MaterialPageRoute<void>(
  builder: (_) => const Scaffold(
    backgroundColor: Colors.white,
    appBar: WidgetAppbar(backgroundColor: Colors.transparent),
  ),
);
