import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/main.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';
import 'package:iem_app/widgets/motion_widgets.dart';

import 'test_helpers.dart';

/// A tag reader the test answers by hand, so the waiting stage can be seen.
class _GatedPairing extends FakePairingService {
  Completer<NfcTagPayload?> gate = Completer();
  bool cancelled = false;

  @override
  Future<NfcTagPayload?> readNfcTag() {
    nfcRead = true;
    return gate.future;
  }

  @override
  Future<void> cancelNfcRead() async {
    cancelled = true;
    if (!gate.isCompleted) gate.complete(null);
  }
}

Future<(CameraController, _GatedPairing)> _open(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final pairing = _GatedPairing();
  final controller = CameraController(
    settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
    settingsStore: MemorySettingsStore(),
    downloader: NoopDownloader(),
    clientFactory: (_) => FakeDlnaClient(),
    wifiNameService: const NoopWifiNameService(),
    pairingService: pairing,
  );
  addTearDown(controller.dispose);
  await tester.pumpWidget(IemApp(controller: controller));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('pairing-nfc')));
  // The sheet rises while the waves loop, so it never settles: pump through
  // the entrance instead.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  return (controller, pairing);
}

String _title(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const ValueKey('nfc-sheet-title'))).data!;

NfcStage _stage(WidgetTester tester) => tester
    .widget<NfcWaves>(find.byKey(const ValueKey('nfc-sheet-stage')))
    .stage;

void main() {
  testWidgets('NFC 添加 opens the sheet, confirms the read, then saves', (
    tester,
  ) async {
    final (controller, pairing) = await _open(tester);

    // Waiting: the prototype's sheet, not an inline row.
    expect(_title(tester), '靠近相机的 N 标记');
    expect(find.text('把手机背面贴在相机侧面的 NFC 标记上，保持一两秒。'), findsOneWidget);
    expect(_stage(tester), NfcStage.waiting);
    expect(find.byKey(const ValueKey('nfc-sheet-cancel')), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-busy')), findsNothing);

    pairing.gate.complete(
      const NfcTagPayload(
        text: 'SSID\nDIRECT-7A2B:ILCE-6000\nPassword\nA1B2C3D4',
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Read: live core with a check; the title names the network without the
    // model suffix, the lead says it is saving.
    expect(_stage(tester), NfcStage.read);
    expect(_title(tester), '已读取 DIRECT-7A2B');
    expect(find.text('正在保存相机…'), findsOneWidget);
    expect(find.byKey(const ValueKey('nfc-sheet-cancel')), findsNothing);

    // The confirmation holds, then the sheet closes and a toast confirms.
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nfc-sheet-stage')), findsNothing);
    expect(controller.isPaired, isTrue);
    expect(controller.nfcReadSsid, isNull);
    expect(find.text('已通过 NFC 添加 ILCE-6000'), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-guide')), findsNothing);
  });

  testWidgets('a failed read stays in the sheet with retry and manual entry', (
    tester,
  ) async {
    final (controller, pairing) = await _open(tester);

    pairing.gate.complete(const NfcTagPayload(text: 'not a camera'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(_stage(tester), NfcStage.failed);
    expect(_title(tester), '没有读到相机信息');
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(controller.pairingError!),
      ),
      findsOneWidget,
    );
    // No separate dialog for a recoverable failure.
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byKey(const ValueKey('nfc-sheet-retry')), findsOneWidget);

    // Retry goes back to waiting in the same sheet.
    pairing.gate = Completer();
    await tester.tap(find.byKey(const ValueKey('nfc-sheet-retry')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_stage(tester), NfcStage.waiting);
    expect(_title(tester), '靠近相机的 N 标记');

    // A second failure, then manual entry swaps to the form.
    pairing.gate.complete(const NfcTagPayload(text: 'still not a camera'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.byKey(const ValueKey('nfc-sheet-manual')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nfc-sheet-stage')), findsNothing);
    expect(find.byKey(const ValueKey('pairing-ssid-field')), findsOneWidget);
    // The failure was seen in the sheet; the guide does not repeat it.
    expect(controller.pairingPhase, isNot(PairingPhase.error));
    expect(find.byKey(const ValueKey('pairing-error')), findsNothing);
  });

  testWidgets('cancel stops the reader and returns to the guide', (
    tester,
  ) async {
    final (controller, pairing) = await _open(tester);

    await tester.tap(find.byKey(const ValueKey('nfc-sheet-cancel')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('nfc-sheet-stage')), findsNothing);
    expect(pairing.cancelled, isTrue);
    expect(controller.pairingPhase, PairingPhase.idle);
    expect(controller.isPaired, isFalse);
    expect(find.byKey(const ValueKey('pairing-nfc')), findsOneWidget);
  });

  testWidgets('the system reader being cancelled closes the sheet too', (
    tester,
  ) async {
    final (controller, pairing) = await _open(tester);

    // iOS: the user taps 取消 on the CoreNFC sheet; the reader returns null.
    pairing.gate.complete(null);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('nfc-sheet-stage')), findsNothing);
    expect(controller.isPaired, isFalse);
    expect(find.byKey(const ValueKey('pairing-nfc')), findsOneWidget);
  });
}
