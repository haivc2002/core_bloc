import 'dart:math' as math;

import 'package:core_bloc/core_bloc.dart' hide test;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() => CoreUiMode.initialized(CoreUi.liquidGlass));
  tearDown(() => CoreUiMode.initialized(CoreUi.platform));

  testWidgets('instant tap moves on frame one and survives a slow page build', (
    tester,
  ) async {
    await _mount(tester);
    final motion = _motion(tester);
    await tester.tapAt(_point(tester, 3));
    await tester.pump();
    final first = _Frame.read(motion);
    expect(first.position, greaterThan(0));
    expect(tester.widget<WidgetBottomNavigationBar>(
      find.byType(WidgetBottomNavigationBar),
    ).currentIndex, 3);
    await tester.pump(const Duration(milliseconds: 120));
    final next = _Frame.read(motion);
    expect(next.position, greaterThan(first.position));
    expect(next.position, lessThan(1));
    await _expectIdle(tester, motion, 3);
  });

  testWidgets('a quick far tap completes travel before relaxing', (
    tester,
  ) async {
    await _mount(tester);
    final motion = _motion(tester);
    final gesture = await tester.startGesture(_point(tester, 3));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.up();
    await tester.pump();

    var previous = _Frame.read(motion);
    var observedRelease = false;
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final frame = _Frame.read(motion);
      if (previous.pressure - frame.pressure > 0.005) {
        expect(frame.position, greaterThan(2.7));
        observedRelease = true;
        break;
      }
      previous = frame;
    }
    expect(observedRelease, isTrue);
    await _expectIdle(tester, motion, 3);
  });

  testWidgets('release shrinks and changes material continuously', (
    tester,
  ) async {
    await _mount(tester);
    final motion = _motion(tester);
    final gesture = await tester.startGesture(_point(tester, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_Frame.read(motion).pressure, greaterThan(0.99));
    await gesture.up();
    await tester.pump();

    var previous = _Frame.read(motion);
    var materialOverlapsShrink = false;
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      final frame = _Frame.read(motion);
      expect((frame.pressure - previous.pressure).abs(), lessThan(0.17));
      expect((frame.glass - previous.glass).abs(), lessThan(0.20));
      expect((frame.scaleX - previous.scaleX).abs(), lessThan(0.20));
      expect((frame.scaleY - previous.scaleY).abs(), lessThan(0.20));
      if (frame.glass < 0.85 && frame.pressure > 0.10) {
        materialOverlapsShrink = true;
      }
      // Only deceleration deforms the liquid; a stationary release does not.
      expect(frame.scaleX, closeTo(1, 1e-6));
      expect(frame.scaleY, closeTo(1, 1e-6));
      previous = frame;
    }
    expect(materialOverlapsShrink, isTrue);
    await _expectIdle(tester, motion, 0);
  });

  testWidgets('regrabbing and reversing preserve the current shape', (
    tester,
  ) async {
    await _mount(tester);
    final motion = _motion(tester);
    final first = await tester.startGesture(_point(tester, 0));
    await tester.pump();
    await first.moveTo(_point(tester, 3));
    await tester.pump(const Duration(milliseconds: 450));
    await first.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final before = _Frame.read(motion);

    final second = await tester.startGesture(_point(tester, 0));
    final grabbed = _Frame.read(motion);
    _expectClose(grabbed, before, tolerance: 1e-9);
    await tester.pump(const Duration(milliseconds: 16));
    final next = _Frame.read(motion);
    expect((next.position - grabbed.position).abs(), lessThan(0.5));
    expect((next.scaleX - grabbed.scaleX).abs(), lessThan(0.2));
    expect((next.scaleY - grabbed.scaleY).abs(), lessThan(0.2));
    await second.up();
    await tester.pump();
    await _expectIdle(tester, motion, 0);
  });

  testWidgets('60Hz and 120Hz produce the same motion at matching times', (
    tester,
  ) async {
    final slower = await _trace(
      tester,
      const Duration(microseconds: 16666),
      10,
    );
    final faster = await _trace(tester, const Duration(microseconds: 8333), 20);
    expect(faster.length, slower.length);
    for (var i = 0; i < slower.length; i++) {
      _expectClose(faster[i], slower[i], tolerance: 0.015);
    }
    await tester.pumpAndSettle();
  });

  testWidgets(
    'far travel stores more stretch and braking recoil than near travel',
    (tester) async {
      for (final dragging in [false, true]) {
        final near = await _heldTravel(tester, 1, dragging: dragging);
        final far = await _heldTravel(tester, 3, dragging: dragging);

        expect(far.stretch, greaterThan(near.stretch + 0.02));
        expect(far.recoil, greaterThanOrEqualTo(1.08));
        expect(far.recoil, greaterThan(near.recoil + 0.02));
        // A tap glides in, so its squash overlaps braking. A drag teleport
        // lands within ~3 frames, so its recoil necessarily follows arrival.
        if (!dragging) expect(far.recoilWhileIncoming, isTrue);
      }
    },
  );

  testWidgets(
    'retargeting during strong braking recoil keeps its current form',
    (tester) async {
      await _mount(tester);
      final motion = _motion(tester);
      motion.press();
      motion.follow(3.0);
      await tester.pump();

      var reachedRecoil = false;
      for (var i = 0; i < 50; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final before = _Frame.read(motion);
        if (before.scaleY < 1.08) continue;

        reachedRecoil = true;
        motion.follow(0.0);
        _expectClose(_Frame.read(motion), before, tolerance: 1e-9);
        await tester.pump(const Duration(milliseconds: 16));
        final next = _Frame.read(motion);
        expect((next.position - before.position).abs(), lessThan(0.5));
        expect((next.scaleX - before.scaleX).abs(), lessThan(0.2));
        expect((next.scaleY - before.scaleY).abs(), lessThan(0.2));
        break;
      }

      expect(reachedRecoil, isTrue);
      motion.release();
      await _expectIdle(tester, motion, 0);
    },
  );

  testWidgets('a hard stop squashes once and recovers without rebound', (
    tester,
  ) async {
    await _mount(tester);
    final motion = _motion(tester);
    motion.press();
    motion.follow(3.0);
    await tester.pump();

    final widths = <double>[];
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      widths.add(_Frame.read(motion).scaleX);
    }
    final squashed = widths.reduce(math.min);
    final peak = widths.indexOf(squashed);
    expect(widths.reduce(math.max), greaterThan(1.05)); // trailing edge lags
    expect(squashed, lessThan(0.9));
    expect(squashed, greaterThanOrEqualTo(0.77)); // bounded
    for (var i = peak + 1; i < widths.length; i++) {
      // Monotonic return to rest: no overshoot, no second squash.
      expect(widths[i], greaterThanOrEqualTo(widths[i - 1] - 1e-6));
      expect(widths[i], lessThanOrEqualTo(1 + 1e-4));
    }
    motion.release();
    await _expectIdle(tester, motion, 3);
  });

  for (final forward in [true, false]) {
    testWidgets(
      'braking ${forward ? 'forward' : 'backward'} moves only the trailing edge',
      (tester) async {
        await _mount(tester);
        final motion = _motion(tester);
        final from = forward ? 0.0 : 3.0;
        final to = forward ? 3.0 : 0.0;
        motion.snapTo(from);
        motion.press();
        motion.follow(to);
        await tester.pump();

        var deepest = 1.0;
        late ({double start, double end}) atDeepest;
        for (var i = 0; i < 60; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          final frame = _Frame.read(motion);
          if (frame.scaleX < deepest) {
            deepest = frame.scaleX;
            atDeepest = motion.edges as ({double start, double end});
          }
        }
        expect(deepest, lessThan(0.9));
        // Forward the start (left) edge catches up; backward the end edge.
        final leading = forward ? atDeepest.end : atDeepest.start;
        final trailing = forward ? atDeepest.start : atDeepest.end;
        expect(leading.abs(), lessThan(0.03));
        expect(trailing.abs(), greaterThan(0.08));
        expect(trailing.sign, forward ? 1 : -1);
        motion.release();
        await _expectIdle(tester, motion, to);
      },
    );
  }

  testWidgets('a gentle drag deforms far less than a fast one', (tester) async {
    Future<double> squashAfterDrag(double distance, int frames) async {
      await _mount(tester);
      final motion = _motion(tester);
      motion.press();
      var deepest = 1.0;
      for (var i = 1; i <= frames + 60; i++) {
        final t = math.min(1.0, i / frames);
        motion.follow(distance * t, dragging: true);
        await tester.pump(const Duration(milliseconds: 16));
        deepest = math.min(deepest, _Frame.read(motion).scaleX);
      }
      motion.release();
      await _expectIdle(tester, motion, distance);
      return 1 - deepest;
    }

    final gentle = await squashAfterDrag(1, 45);
    final fast = await squashAfterDrag(2, 12);
    expect(gentle, lessThan(0.06));
    expect(fast, greaterThan(0.1));
  });

  testWidgets(
    'disabled animations select immediately without a motion ticker',
    (tester) async {
      await _mount(tester, disableAnimations: true);
      final motion = _motion(tester);
      await tester.tapAt(_point(tester, 3));
      await tester.pump();
      await _expectIdle(tester, motion, 3);
    },
  );
}

Future<void> _mount(
  WidgetTester tester, {
  bool disableAnimations = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: child!,
      ),
      home: const _Host(),
    ),
  );
  await tester.pumpAndSettle();
}

class _Host extends StatefulWidget {
  const _Host();

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  var selected = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: const SizedBox.expand(),
    bottomNavigationBar: WidgetBottomNavigationBar(
      currentIndex: selected,
      onTap: (index) => setState(() => selected = index),
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.home)),
        BottomNavigationBarItem(icon: Icon(Icons.search)),
        BottomNavigationBarItem(icon: Icon(Icons.person)),
        BottomNavigationBarItem(icon: Icon(Icons.settings)),
      ],
    ),
  );
}

// Inspect the animation through its existing AnimatedBuilder, without exposing
// the private motion model as package API or depending on its spring constants.
dynamic _motion(WidgetTester tester) => tester
    .widgetList<AnimatedBuilder>(find.byType(AnimatedBuilder))
    .singleWhere(
      (builder) =>
          builder.animation.runtimeType.toString() == '_LiquidNavigationMotion',
    )
    .animation;

Offset _point(WidgetTester tester, double index) {
  final rect = tester.getRect(
    find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_LiquidNavigationSurface',
    ),
  );
  return Offset(rect.left + rect.width * (index + 0.5) / 4, rect.center.dy);
}

class _Frame {
  _Frame.read(dynamic motion)
    : position = motion.position as double,
      pressure = motion.pressure as double,
      glass = motion.glassStrength as double,
      scaleX = motion.scaleX as double,
      scaleY = motion.scaleY as double;

  final double position;
  final double pressure;
  final double glass;
  final double scaleX;
  final double scaleY;
}

void _expectClose(_Frame actual, _Frame expected, {required double tolerance}) {
  expect(actual.position, closeTo(expected.position, tolerance));
  expect(actual.pressure, closeTo(expected.pressure, tolerance));
  expect(actual.glass, closeTo(expected.glass, tolerance));
  expect(actual.scaleX, closeTo(expected.scaleX, tolerance));
  expect(actual.scaleY, closeTo(expected.scaleY, tolerance));
}

Future<void> _expectIdle(
  WidgetTester tester,
  dynamic motion,
  double position,
) async {
  await tester.pumpAndSettle();
  final idle = _Frame.read(motion);
  expect(idle.position, closeTo(position, 0.001));
  expect(idle.pressure, 0);
  expect(idle.glass, 0);
  expect(idle.scaleX, 1);
  expect(idle.scaleY, 1);
  var notifications = 0;
  void onMotion() => notifications++;
  motion.addListener(onMotion);
  await tester.pump(const Duration(seconds: 1));
  motion.removeListener(onMotion);
  expect(notifications, 0);
  expect(tester.binding.transientCallbackCount, 0);
  expect(tester.takeException(), isNull);
}

Future<List<_Frame>> _trace(
  WidgetTester tester,
  Duration step,
  int stepsPerSample,
) async {
  await _mount(tester);
  final motion = _motion(tester);
  final gesture = await tester.startGesture(_point(tester, 3));
  await tester.pump();
  await gesture.up();
  await tester.pump();
  final frames = <_Frame>[];
  for (var i = 1; i <= stepsPerSample * 6; i++) {
    await tester.pump(step);
    if (i % stepsPerSample == 0) frames.add(_Frame.read(motion));
  }
  return frames;
}

Future<_TravelPeaks> _heldTravel(
  WidgetTester tester,
  double destination, {
  bool dragging = false,
}) async {
  await _mount(tester);
  final motion = _motion(tester);
  motion.press();
  motion.follow(destination, dragging: dragging);
  await tester.pump();

  var stretch = 1.0;
  var recoil = 1.0;
  var recoilWhileIncoming = false;
  for (var i = 0; i < 50; i++) {
    await tester.pump(const Duration(milliseconds: 16));
    final frame = _Frame.read(motion);
    if (frame.scaleX > stretch) stretch = frame.scaleX;
    if (frame.scaleY > recoil) recoil = frame.scaleY;
    if (frame.position < destination - 0.02 && frame.scaleY > 1.03) {
      recoilWhileIncoming = true;
    }
  }

  motion.release();
  await _expectIdle(tester, motion, destination);
  return _TravelPeaks(stretch, recoil, recoilWhileIncoming);
}

class _TravelPeaks {
  const _TravelPeaks(this.stretch, this.recoil, this.recoilWhileIncoming);

  final double stretch;
  final double recoil;
  final bool recoilWhileIncoming;
}
