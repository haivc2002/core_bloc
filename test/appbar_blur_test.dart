import 'dart:ui' as ui;

import 'package:core_bloc/ui_control/core_ui_mode.dart';
import 'package:core_bloc/ui_control/core_ui.dart';
import 'package:core_bloc/widget/widget_appbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

// Run with flutter test --enable-impeller. The toolbar is 56 logical pixels
// tall and its glass extends 24 pixels over the body.
void main() {
  for (final dpr in [2.0, 2.625, 3.0, 4.0]) {
    testWidgets('light app bar blur suppresses fine stripes at DPR $dpr', (
      tester,
    ) async {
      final previousMode = CoreUiMode.mode;
      final previousRole = CoreUiMode.role;
      CoreUiMode.initialized(CoreUi.liquidGlass);
      addTearDown(
        () => CoreUiMode.initialized(previousMode, role: previousRole),
      );
      tester.view.devicePixelRatio = dpr;
      tester.view.physicalSize = Size(240 * dpr, 144 * dpr);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const key = ValueKey('scene');
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: key,
            child: Scaffold(
              extendBodyBehindAppBar: true,
              appBar: const WidgetAppbar(
                backgroundColor: Colors.transparent,
                automaticallyImplyLeading: false,
              ),
              body: CustomPaint(size: Size.infinite, painter: _Stripes(dpr)),
            ),
          ),
        ),
      );
      final filter = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_AppbarFilter',
      );
      for (var i = 0; i < 40 && filter.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(filter, findsOneWidget);
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      final image = (await tester.runAsync(
        () => boundary.toImage(pixelRatio: dpr),
      ))!;
      addTearDown(image.dispose);
      final bytes = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      int red(int x, int y) => bytes.getUint8(4 * (y * image.width + x));
      final x0 = (104 * dpr).round();
      final x1 = (152 * dpr).round();
      double stripeContrast(int y) {
        var sum = 0.0;
        for (var x = x0; x < x1; x++) {
          sum += (red(x, y) - 127.5).abs();
        }
        return sum / (x1 - x0);
      }

      // Both axes should recover contrast together, without a step at y=80.
      var previous = stripeContrast((69 * dpr).round());
      expect(previous, lessThan(8));
      for (int y = (69 * dpr).round(); y < (81 * dpr).round(); y++) {
        final contrast = stripeContrast(y);
        final horizontal = (red((184 * dpr).round(), y) - 127.5).abs();
        expect(horizontal, closeTo(contrast, 5));
        expect(contrast - previous, inInclusiveRange(-3, 35));
        previous = contrast;
        expect(red(image.width - 1, y), greaterThan(245));
        // Integrating a blurred black-to-white step measures its displacement.
        var shift = 0.0;
        for (var x = (38 * dpr).round(); x < (58 * dpr).round(); x++) {
          shift += (x < 48 * dpr ? 0 : 1) - red(x, y) / 255;
        }
        expect(shift.abs(), lessThan(.5));
      }
      expect(stripeContrast((77 * dpr).round()), greaterThan(120));
      // Compare text crossing the clear edge against its unfiltered copy.
      var darkest = 255;
      for (var y = (78 * dpr).round(); y < (82 * dpr).round(); y++) {
        for (var x = (61 * dpr).round(); x < (94 * dpr).round(); x++) {
          final value = red(x, y);
          if (value < darkest) darkest = value;
          expect(value, closeTo(red(x, y + (32 * dpr).round()), 6));
        }
      }
      expect(darkest, lessThan(32));
    }, skip: !ui.ImageFilter.isShaderFilterSupported);
  }
}

class _Stripes extends CustomPainter {
  _Stripes(this.dpr);
  final double dpr;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..isAntiAlias = false;
    canvas.drawColor(Colors.white, BlendMode.src);
    canvas.drawRect(Rect.fromLTWH(0, 0, 48, size.height), p);
    final label = TextPainter(
      text: const TextSpan(
        text: 'Kinh',
        style: TextStyle(fontSize: 7, color: Colors.black),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, const Offset(64, 76));
    label.paint(canvas, const Offset(64, 108));
    label.dispose();
    for (int x = (96 * dpr).round(); x < 160 * dpr; x += 2) {
      canvas.drawRect(Rect.fromLTWH(x / dpr, 0, 1 / dpr, size.height), p);
    }
    for (int y = 0; y < size.height * dpr; y += 2) {
      canvas.drawRect(Rect.fromLTWH(160, y / dpr, 48, 1 / dpr), p);
    }
  }

  @override
  bool shouldRepaint(_Stripes oldDelegate) => oldDelegate.dpr != dpr;
}
