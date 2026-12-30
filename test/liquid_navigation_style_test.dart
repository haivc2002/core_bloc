import 'dart:ui' as ui;

import 'package:core_bloc/common/sampled_backdrop_layer.dart';
import 'package:core_bloc/core_bloc.dart' hide test;
import 'package:core_bloc/overlay/touch_reactive_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

// Run with and without --enable-impeller to cover both rendering paths.
void main() {
  setUp(() => CoreUiMode.initialized(CoreUi.liquidGlass));
  tearDown(() => CoreUiMode.initialized(CoreUi.platform));

  WidgetLiquidGlass glass(WidgetTester tester) =>
      tester.widget<WidgetLiquidGlass>(find.byType(WidgetLiquidGlass));

  // Runs first: shader loads are shared statically, and one abandoned in an
  // earlier test's fake-async zone would never complete.
  testWidgets('highlightBlur blurs at rest and clears when touched', (
    tester,
  ) async {
    List<String> filters() => [
      for (final layer in tester.layers.whereType<BackdropFilterLayer>())
        '${layer.filter}',
      for (final layer in tester.layers.whereType<SampledBackdropLayer>())
        layer.blur > 0 ? 'sampled blur' : 'sampled',
    ];
    Iterable<String> blurs() => filters().where((f) => f.contains('blur'));

    await tester.pumpWidget(_app(Brightness.light, highlightBlur: 3));
    // Shaders load in several real async steps; let each one complete.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(filters(), hasLength(2)); // bar and resting highlight
    expect(blurs(), hasLength(2));

    final gesture = await tester.startGesture(
      tester.getCenter(find.byIcon(Icons.home).first),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(filters(), hasLength(2)); // bar and lens
    expect(blurs(), hasLength(1)); // the lens is clear

    await gesture.up();
    await tester.pumpAndSettle();
    expect(blurs(), hasLength(2));

    await tester.pumpWidget(_app(Brightness.light));
    await tester.pumpAndSettle();
    expect(filters(), hasLength(1)); // off by default
    expect(tester.takeException(), isNull);
  });

  testWidgets('the lens samples the bar and tracks independent page repaints', (
    tester,
  ) async {
    const dpr = 2.0;
    tester.view.devicePixelRatio = dpr;
    tester.view.physicalSize = const Size(800, 600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final page = ValueNotifier<Color>(const Color(0xFF0000FF));
    addTearDown(page.dispose);
    const marker = ValueKey('marker');
    const scene = ValueKey('scene');
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: scene,
          child: Scaffold(
            extendBody: true,
            body: RepaintBoundary(
              child: ValueListenableBuilder<Color>(
                valueListenable: page,
                builder: (_, color, _) =>
                    ColoredBox(color: color, child: const SizedBox.expand()),
              ),
            ),
            bottomNavigationBar: RepaintBoundary(
              child: WidgetBottomNavigationBar(
                glassColor: Colors.transparent,
                backgroundBlur: 0,
                highlightBlur: 4,
                onTap: (_) {},
                items: const [
                  BottomNavigationBarItem(
                    icon: ColoredBox(
                      key: marker,
                      color: Color(0xFFFF0000),
                      child: SizedBox(width: 40, height: 14),
                    ),
                  ),
                  BottomNavigationBarItem(icon: Icon(Icons.search)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(marker)),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 20; i++) {
      if (find
          .byWidgetPredicate(
            (w) => w.runtimeType.toString() == '_NavigationGlassFilter',
          )
          .evaluate()
          .isNotEmpty) {
        break;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    final center = tester.getCenter(find.byKey(marker));
    Future<void> checkFrame(int pageChannel) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(scene),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: dpr);
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          int channel(double dx, int channel) => bytes.getUint8(
            4 *
                    ((center.dy * dpr).floor() * image.width +
                        ((center.dx + dx) * dpr).floor()) +
                channel,
          );
          // At rest the marker is 40 logical pixels wide. The raised lens
          // enlarges it to ~45. Without the shader it would span ~51.
          expect(channel(21, 0), greaterThan(200));
          expect(channel(24, pageChannel), greaterThan(180));
        } finally {
          image.dispose();
        }
      });
    }

    await checkFrame(2);
    page.value = const Color(0xFF00FF00);
    await tester.pump();
    await checkFrame(1);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('default glass in both themes', (tester) async {
    await tester.pumpWidget(_app(Brightness.light));
    final surface = Theme.of(
      tester.element(find.byType(WidgetBottomNavigationBar)),
    ).colorScheme.surface;
    expect(
      glass(tester).tint,
      Color.lerp(surface, Colors.black, 0.11)!.withValues(alpha: 0.6),
    );
    expect(glass(tester).blur, 1);

    await tester.pumpWidget(_app(Brightness.dark));
    await tester.pumpAndSettle();
    expect(glass(tester).tint, const Color(0x2AD9D9D9));
    expect(glass(tester).blur, 1);
  });

  testWidgets('touch light is stronger on brighter glass', (tester) async {
    double glow() => tester
        .widget<TouchReactiveSurface>(find.byType(TouchReactiveSurface))
        .glowOpacity!;

    await tester.pumpWidget(_app(Brightness.light));
    final light = glow();
    await tester.pumpWidget(
      _app(Brightness.light, glassColor: const Color(0x80FF0000)),
    );
    final red = glow();
    await tester.pumpWidget(_app(Brightness.dark));
    await tester.pumpAndSettle();
    expect(light, greaterThan(red));
    expect(red, greaterThan(glow()));
  });

  testWidgets('glassColor and blur reach the bar glass', (tester) async {
    await tester.pumpWidget(
      _app(Brightness.light, glassColor: const Color(0x4D3F51B5), blur: 6),
    );
    expect(glass(tester).tint, const Color(0x4D3F51B5));
    expect(glass(tester).blur, 6);
  });

  testWidgets('performance role taps and drags without motion', (tester) async {
    CoreUiMode.initialized(CoreUi.liquidGlass, role: const _StillGlassRole());
    var selected = 0;
    await tester.pumpWidget(_app(Brightness.light, onTap: (i) => selected = i));
    expect(find.byType(TouchReactiveSurface), findsNothing);
    await tester.tap(find.byIcon(Icons.search).first);
    await tester.pump();
    expect(selected, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the lifted lens enlarges its content and settles back', (
    tester,
  ) async {
    await tester.pumpWidget(_app(Brightness.light));
    // Painted twice: the inactive copy outside the lens, the active one inside.
    List<Rect> icons() => [
      for (final icon in find.byIcon(Icons.home).evaluate())
        tester.getRect(find.byElementPredicate((e) => e == icon)),
    ];
    final rest = icons();
    expect(rest, hasLength(2));

    final gesture = await tester.startGesture(rest.first.center);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final lifted = icons();
    expect(lifted.last.width, greaterThan(lifted.first.width * 1.15));

    await gesture.up();
    await tester.pumpAndSettle();
    expect(icons().last.width, closeTo(rest.last.width, 0.01));
  });
}

Widget _app(
  Brightness brightness, {
  Color? glassColor,
  double? blur,
  double? highlightBlur,
  ValueChanged<int>? onTap,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  home: Scaffold(
    extendBody: true,
    body: const SizedBox.expand(),
    bottomNavigationBar: WidgetBottomNavigationBar(
      onTap: onTap ?? (_) {},
      glassColor: glassColor,
      backgroundBlur: blur ?? 1,
      highlightBlur: highlightBlur ?? 0,
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Home'),
        BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Search'),
      ],
    ),
  ),
);

class _StillGlassRole extends LiquidGlassRole {
  const _StillGlassRole();

  @override
  bool get enableTouchFeedback => false;
}
