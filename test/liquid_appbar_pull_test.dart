import 'package:core_bloc/core_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('glass toolbar follows the list on drag and spring return', (
    tester,
  ) async {
    final mode = CoreUiMode.mode;
    final role = CoreUiMode.role;
    CoreUiMode.initialized(CoreUi.liquidGlass);
    addTearDown(() => CoreUiMode.initialized(mode, role: role));
    final pull = PullProgressCubit();
    final scroll = ScrollController();
    addTearDown(pull.close);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: WidgetAppbar(title: const Text('Title'), pullProgress: pull),
          body: WidgetListView(
            controller: scroll,
            enablePullWidgetAppBar: true,
            pullProgress: pull,
            children: const [SizedBox(height: 1200)],
          ),
        ),
      ),
    );
    final title = find.text('Title');
    final initial = tester.getCenter(title).dy;
    final toolbar = tester.widget<AppBar>(find.byType(AppBar));
    final gesture = await tester.startGesture(tester.getCenter(find.byType(ListView)));
    await gesture.moveBy(const Offset(0, 160));
    expect(pull.state, greaterThan(0));
    await tester.pump();
    await gesture.up();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(tester.widget<AppBar>(find.byType(AppBar)), same(toolbar));
      expect(tester.getCenter(title).dy, closeTo(initial - scroll.offset * 0.2, 0.01));
    }
    await tester.pumpAndSettle();
    expect(pull.state, 0);
    expect(tester.getCenter(title).dy, initial);
  });
}
