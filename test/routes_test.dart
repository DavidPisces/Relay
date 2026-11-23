import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/motion.dart';
import 'package:iem_app/app/routes.dart';
import 'package:iem_app/widgets/app_widgets.dart';

const _open = ValueKey('open-route');
const _sheet = ValueKey('open-sheet');

Future<void> _pumpHome(WidgetTester tester, {bool reduced = false}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(platform: TargetPlatform.iOS),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: Scaffold(
        body: Column(
          children: [
            const SizedBox(height: 100),
            FocusOrigin(
              builder: (context) => TextButton(
                key: _open,
                onPressed: () => Navigator.of(context).push(
                  FocusPullRoute<void>(
                    context: context,
                    builder: (_) => const Scaffold(body: Text('route')),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
            Builder(
              builder: (context) => TextButton(
                key: _sheet,
                onPressed: () => showAppSheet<void>(
                  context,
                  child: const Text('sheet contents'),
                ),
                child: const Text('sheet'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

Iterable<SnapshotWidget> _snapshots(WidgetTester tester) =>
    tester.widgetList<SnapshotWidget>(find.byType(SnapshotWidget));

void main() {
  testWidgets('a focus pull snapshots the parent and returns to the trigger', (
    tester,
  ) async {
    await _pumpHome(tester);
    final trigger = find.byKey(_open);
    final origin = tester.getRect(trigger);
    await tester.tap(trigger);
    await tester.pump();
    await tester.pump(Motion.fast ~/ 2);
    expect(
      _snapshots(tester).any((s) => s.controller.allowSnapshotting),
      isTrue,
    );
    expect(
      tester
          .widget<Opacity>(
            find.ancestor(of: trigger, matching: find.byType(Opacity)).first,
          )
          .opacity,
      0,
    );
    await tester.pumpAndSettle();
    expect(find.text('route'), findsOneWidget);
    expect(
      _snapshots(tester).any((s) => s.controller.allowSnapshotting),
      isFalse,
    );
    Navigator.of(tester.element(find.text('route'))).pop();
    await tester.pumpAndSettle();
    expect(tester.getRect(trigger), origin);
    expect(trigger.hitTestable(), findsOneWidget);
  });

  testWidgets('edge progress is direct and short drags spring back', (
    tester,
  ) async {
    await _pumpHome(tester);
    await tester.tap(find.byKey(_open));
    await tester.pumpAndSettle();
    final route = ModalRoute.of(tester.element(find.text('route')))!;
    final finger = await tester.startGesture(const Offset(4, 300));
    await finger.moveBy(const Offset(100, 0));
    await tester.pump(const Duration(milliseconds: 80));
    expect(route.animation!.value, closeTo(.875, .03));
    expect(
      _snapshots(tester).any((s) => s.controller.allowSnapshotting),
      isTrue,
    );
    await finger.up();
    await tester.pumpAndSettle();
    expect(route.animation!.value, 1);
    await tester.dragFrom(const Offset(200, 300), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('route'), findsOneWidget);
    await tester.dragFrom(const Offset(4, 300), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('route'), findsNothing);
    expect(find.byKey(_open).hitTestable(), findsOneWidget);
  });

  testWidgets(
    'modals defocus once; Reduce Motion replaces movement with a fade',
    (tester) async {
      await _pumpHome(tester);
      await tester.tap(find.byKey(_sheet));
      await tester.pumpAndSettle();
      expect(
        _snapshots(tester).where((s) => s.controller.allowSnapshotting),
        hasLength(1),
      );
      expect(find.byType(BackdropFilter), findsNothing);
      await tester.tapAt(const Offset(40, 40));
      await tester.pumpAndSettle();
      expect(find.text('sheet contents'), findsNothing);

      await _pumpHome(tester, reduced: true);
      await tester.tap(find.byKey(_sheet));
      await tester.pump();
      await tester.pump(Motion.reducedFade ~/ 2);
      final position = tester.getTopLeft(find.text('sheet contents'));
      expect(
        _snapshots(tester).any((s) => s.controller.allowSnapshotting),
        isFalse,
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('sheet contents')), position);
    },
  );
}
