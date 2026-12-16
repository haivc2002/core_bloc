import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:core_bloc/widget/widget_liquid_glass.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

// Run with flutter test --enable-impeller. Red/green encode the sampled X/Y,
// so these assertions check the live shader's ray direction, without blur,
// tint or reflection hiding a flat, mirrored strip.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final dpr in [1.0, 3.0]) {
    testWidgets(
      'refraction turns along straight edges toward corners at DPR $dpr',
      (tester) async {
        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = Size(480 * dpr, 360 * dpr);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final source = (await tester.runAsync(_coordinateImage))!;
        addTearDown(source.dispose);
        final clear = await _capture(tester, dpr, source);
        final smallCorners = await _capture(tester, dpr, source, radius: 15);
        final glass = await _capture(tester, dpr, source, radius: 30);

        int greenShift(Offset p, _Pixels image) =>
            image.channel(p, 1) - clear.channel(p, 1);
        int redShift(Offset p, _Pixels image) =>
            image.channel(p, 0) - clear.channel(p, 0);

        const middleLeft = Offset(95, 180);
        const upperLeft = Offset(95, 130);
        const nearerCorner = Offset(95, 116);
        const lowerLeft = Offset(95, 230);
        const topLeft = Offset(135, 85);

        // At the middle of an edge only its perpendicular direction changes.
        expect(greenShift(middleLeft, glass).abs(), lessThanOrEqualTo(1));
        expect(redShift(middleLeft, glass), greaterThan(5));

        // Both points are on a geometrically straight side, outside its arc.
        // The old SDF normal produced no vertical turn here. Curvature must
        // already be visible, then grow as the ray approaches the corner.
        expect(greenShift(upperLeft, glass), greaterThanOrEqualTo(2));
        expect(
          greenShift(nearerCorner, glass),
          greaterThan(greenShift(upperLeft, glass) + 1),
        );
        expect(greenShift(lowerLeft, glass), lessThanOrEqualTo(-2));
        expect(redShift(topLeft, glass), greaterThan(0));
        expect(
          greenShift(upperLeft, glass),
          greaterThan(greenShift(upperLeft, smallCorners)),
        );

        // The unchanged body remains registered with the background.
        for (final p in [const Offset(240, 180), const Offset(160, 145)]) {
          for (var channel = 0; channel < 3; channel++) {
            expect(glass.channel(p, channel), clear.channel(p, channel));
          }
        }

        // Square corners retain straight-strip refraction.
        final square = await _capture(tester, dpr, source, radius: 0);
        expect(greenShift(upperLeft, square).abs(), lessThanOrEqualTo(1));
        expect(redShift(upperLeft, square), greaterThan(5));
        expect(tester.takeException(), isNull);
      },
      skip: !ui.ImageFilter.isShaderFilterSupported,
    );

    testWidgets(
      'capsules and circles automatically retain outline optics at DPR $dpr',
      (tester) async {
        tester.view.devicePixelRatio = dpr;
        tester.view.physicalSize = Size(480 * dpr, 360 * dpr);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        final source = (await tester.runAsync(_coordinateImage))!;
        addTearDown(source.dispose);
        final clear = await _capture(tester, dpr, source);

        const horizontalSize = Size(300, 80);
        final horizontal = await _capture(
          tester,
          dpr,
          source,
          radius: 40,
          size: horizontalSize,
        );
        const top = Offset(135, 81);
        // A capsule's long edge stays axial, rather than using an elliptical
        // lens field. Confirm refraction is active in the perpendicular axis.
        expect(
          (horizontal.channel(top, 0) - clear.channel(top, 0)).abs(),
          lessThanOrEqualTo(1),
        );
        expect(
          horizontal.channel(top, 1) - clear.channel(top, 1),
          greaterThan(5),
        );

        final oversized = await _capture(
          tester,
          dpr,
          source,
          radius: 999,
          size: horizontalSize,
        );
        expect(listEquals(oversized.bytes, horizontal.bytes), isTrue);

        // Even a short straight segment remaining at the ends selects the
        // bent-edge optics. Both ends must be round, not only the sampled end.
        for (final radii in [
          BorderRadius.circular(39),
          const BorderRadius.horizontal(
            left: Radius.circular(40),
            right: Radius.circular(30),
          ),
        ]) {
          final partial = await _capture(
            tester,
            dpr,
            source,
            borderRadius: radii,
            size: horizontalSize,
          );
          expect(
            partial.channel(top, 0) - clear.channel(top, 0),
            greaterThan(1),
          );
        }

        final vertical = await _capture(
          tester,
          dpr,
          source,
          radius: 40,
          size: const Size(80, 240),
        );
        const left = Offset(91, 135);
        expect(
          (vertical.channel(left, 1) - clear.channel(left, 1)).abs(),
          lessThanOrEqualTo(1),
        );
        expect(
          vertical.channel(left, 0) - clear.channel(left, 0),
          greaterThan(5),
        );

        final circle = await _capture(
          tester,
          dpr,
          source,
          radius: 40,
          size: const Size(80, 80),
        );
        const diagonal = Offset(103, 93);
        final dx =
            (circle.channel(diagonal, 0) - clear.channel(diagonal, 0)) *
            479 /
            255;
        final dy =
            (circle.channel(diagonal, 1) - clear.channel(diagonal, 1)) *
            359 /
            255;
        expect(dx, greaterThan(5));
        expect(dy, closeTo(dx, 3));
        expect(tester.takeException(), isNull);
      },
      skip: !ui.ImageFilter.isShaderFilterSupported,
    );
  }
}

Future<_Pixels> _capture(
  WidgetTester tester,
  double dpr,
  ui.Image source, {
  double? radius,
  BorderRadius? borderRadius,
  Size size = const Size(300, 200),
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: const ValueKey('scene'),
        child: Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _Coordinates(source)),
            if (radius != null || borderRadius != null)
              Positioned(
                left: 90,
                top: 80,
                child: WidgetLiquidGlass(
                  borderRadius: borderRadius ?? BorderRadius.circular(radius!),
                  edgeWidth: 24,
                  refraction: 9,
                  dispersion: 0,
                  tint: Colors.transparent,
                  blur: 0,
                  lightRimIntensity: 0,
                  darkRimIntensity: 0,
                  enableTouchFeedback: false,
                  child: SizedBox(width: size.width, height: size.height),
                ),
              ),
          ],
        ),
      ),
    ),
  );
  if (radius != null || borderRadius != null) {
    for (var i = 0; i < 20; i++) {
      if (find
          .byWidgetPredicate((w) => w.runtimeType.toString() == '_GlassFilter')
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_GlassFilter'),
      findsOneWidget,
    );
  }
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('scene')),
  );
  final image = (await tester.runAsync(
    () => boundary.toImage(pixelRatio: dpr),
  ))!;
  try {
    final bytes = (await tester.runAsync(
      () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    return _Pixels(
      Uint8List.fromList(bytes.buffer.asUint8List()),
      image.width,
      dpr,
    );
  } finally {
    image.dispose();
  }
}

class _Pixels {
  const _Pixels(this.bytes, this.width, this.dpr);

  final Uint8List bytes;
  final int width;
  final double dpr;

  int channel(Offset p, int channel) =>
      bytes[((p.dy * dpr).floor() * width + (p.dx * dpr).floor()) * 4 +
          channel];
}

Future<ui.Image> _coordinateImage() {
  const width = 480;
  const height = 360;
  final pixels = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final index = (y * width + x) * 4;
      pixels[index] = (x * 255 / (width - 1)).round();
      pixels[index + 1] = (y * 255 / (height - 1)).round();
      pixels[index + 2] = 64;
      pixels[index + 3] = 255;
    }
  }
  final result = Completer<ui.Image>();
  ui.decodeImageFromPixels(
    pixels,
    width,
    height,
    ui.PixelFormat.rgba8888,
    result.complete,
  );
  return result.future;
}

class _Coordinates extends CustomPainter {
  const _Coordinates(this.image);

  final ui.Image image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawImage(
      image,
      Offset.zero,
      Paint()..filterQuality = FilterQuality.none,
    );
  }

  @override
  bool shouldRepaint(_Coordinates oldDelegate) => oldDelegate.image != image;
}
