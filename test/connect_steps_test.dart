import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/features/connect/connect_page.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('the connecting steps lay out in one aligned column', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = buildTestController(
      settings: AppSettings(
        ddUrl: 'http://camera/DmsDesc.xml',
        cameras: [
          PairedCamera(
            ssid: 'DIRECT-A:ILCE-6000',
            ddUrl: 'http://camera/DmsDesc.xml',
            source: PairingSource.nfc,
            pairedAt: DateTime(2026, 11, 2),
            modelName: 'ILCE-6000',
          ),
        ],
        activeCameraSsid: 'DIRECT-A:ILCE-6000',
      ),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: ConnectPage(controller: controller)),
      ),
    );
    await tester.pumpAndSettle();

    controller.debugSeed(phase: ConnectionPhase.connecting);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    // The step rows used to need intrinsic sizing their animated detail line
    // cannot provide, so the list failed to lay out.
    expect(tester.takeException(), isNull);

    Rect row(String step) =>
        tester.getRect(find.byKey(ValueKey('connect-step-$step')));
    final wifi = row('wifi'), service = row('service'), album = row('album');
    // One column, top to bottom, sharing a left edge.
    expect(service.top, greaterThanOrEqualTo(wifi.bottom - 0.5));
    expect(album.top, greaterThanOrEqualTo(service.bottom - 0.5));
    expect(service.left, wifi.left);
    expect(album.left, wifi.left);
    // Each label starts at the same indent beside its mark.
    double labelLeft(String step) => tester
        .getRect(
          find
              .descendant(
                of: find.byKey(ValueKey('connect-step-$step')),
                matching: find.byType(Text),
              )
              .first,
        )
        .left;
    expect(labelLeft('service'), labelLeft('wifi'));
    expect(labelLeft('album'), labelLeft('wifi'));
  });
}
