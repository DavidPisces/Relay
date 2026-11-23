import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/app/motion.dart';
import 'package:iem_app/state/download_task.dart';
import 'package:iem_app/widgets/transfer_pill.dart';
import 'package:iem_app/widgets/app_widgets.dart';

import 'test_helpers.dart';

void main() {
  // DESIGN_LANGUAGE.md §3.4 / §3.6: contrast is measured against a white
  // photo *after* the material filter, and ink2 is the floor on translucent
  // surfaces. The tints themselves stay translucent (≤ 72 %).
  Color throughMatrix(Color c, List<double> m) {
    double ch(int row) =>
        (m[row * 5] * c.r +
                m[row * 5 + 1] * c.g +
                m[row * 5 + 2] * c.b +
                m[row * 5 + 4] / 255)
            .clamp(0.0, 1.0);
    return Color.from(alpha: 1, red: ch(0), green: ch(1), blue: ch(2));
  }

  double contrast(Color text, Color background) {
    final a = text.computeLuminance(), b = background.computeLuminance();
    return (math.max(a, b) + .05) / (math.min(a, b) + .05);
  }

  test('translucent surfaces stay translucent and ink2 stays readable', () {
    expect(AppColors.glass.a, lessThanOrEqualTo(.72));
    expect(AppColors.modalFill.a, lessThanOrEqualTo(.72));
    final glassBackdrop = throughMatrix(Colors.white, AppColors.materialMatrix);
    for (final (tint, backdrop) in [
      (AppColors.glass, glassBackdrop),
      (AppColors.glassSolid, Colors.white),
      (AppColors.modalFill, Color.alphaBlend(AppColors.scrim, Colors.white)),
      (
        AppColors.modalFillSolid,
        Color.alphaBlend(AppColors.scrim, Colors.white),
      ),
    ]) {
      final surface = Color.alphaBlend(tint, backdrop);
      expect(
        contrast(Color.alphaBlend(AppColors.ink2, surface), surface),
        greaterThanOrEqualTo(4.5),
        reason: 'ink2 on $tint',
      );
    }
  });

  test('the material keeps colour: saturation up, brightness down', () {
    const red = Color(0xFFC04040);
    final out = throughMatrix(red, AppColors.materialMatrix);
    expect(out.computeLuminance(), lessThan(red.computeLuminance()));
    double spread(Color c) =>
        math.max(c.r, math.max(c.g, c.b)) - math.min(c.r, math.min(c.g, c.b));
    expect(spread(out) / out.r, greaterThan(spread(red) / red.r));
  });

  testWidgets('the primary action can be activated from the keyboard', (
    tester,
  ) async {
    var activations = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Center(
            child: PrimaryButton(label: '保存', onPressed: () => activations++),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(activations, 1);
  });

  testWidgets('quick transfers skip busy; visible progress does not flash', (
    tester,
  ) async {
    final controller = buildTestController();
    addTearDown(controller.dispose);
    final photo = testPhoto();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransferPill(controller: controller, onOpen: () {}),
        ),
      ),
    );
    const running = '下载中';
    void change(DownloadStatus status) => controller.debugSeedDownloadTasks([
      DownloadTask(id: 'task', photo: photo, res: photo.original!)
        ..status = status,
    ]);
    change(DownloadStatus.downloading);
    await tester.pump(Motion.busyDelay ~/ 2);
    expect(find.text(running), findsNothing);
    change(DownloadStatus.completed);
    await tester.pump();
    await tester.pump(Motion.enter);
    expect(find.text(running), findsNothing);
    expect(find.text('已完成'), findsOneWidget);

    change(DownloadStatus.downloading);
    await tester.pump(Motion.busyDelay);
    expect(find.text(running), findsOneWidget);
    change(DownloadStatus.completed);
    await tester.pump(Motion.busyMinimum ~/ 2);
    expect(find.text(running), findsOneWidget);
    await tester.pump(Motion.busyMinimum ~/ 2 + Motion.fast);
    expect(find.text('已完成'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
