import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/motion.dart';
import 'package:iem_app/app/routes.dart';

Future<void> _pumpHome(WidgetTester tester) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('home'),
              onPressed: () => Navigator.of(context).push(
                SharedAxisRoute<void>(
                  builder: (_) => const Scaffold(body: Text('route')),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('the shell steps back while the shared-axis route arrives', (
    tester,
  ) async {
    await _pumpHome(tester);
    final before = tester.getCenter(find.byKey(const ValueKey('home')));
    await tester.tap(find.byKey(const ValueKey('home')));
    await tester.pump();
    await tester.pump(Motion.move ~/ 2);
    // Mid-push, the shell has moved left (§5.4: translateX 0 → −24).
    final mid = tester.getCenter(find.byKey(const ValueKey('home')));
    expect(mid.dx, lessThan(before.dx));
    await tester.pumpAndSettle();
    expect(find.text('route'), findsOneWidget);
  });

  testWidgets('an edge swipe pops the route, a short one settles back', (
    tester,
  ) async {
    await _pumpHome(tester);
    await tester.tap(find.byKey(const ValueKey('home')));
    await tester.pumpAndSettle();

    // A short drag from the edge springs back.
    await tester.dragFrom(const Offset(4, 300), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(find.text('route'), findsOneWidget);

    // A drag that starts away from the edge is not a back gesture.
    await tester.dragFrom(const Offset(200, 300), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('route'), findsOneWidget);

    // Past 35 % of the width from the edge pops.
    await tester.dragFrom(const Offset(4, 300), const Offset(400, 0));
    await tester.pumpAndSettle();
    expect(find.text('route'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });
}
