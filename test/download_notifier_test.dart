import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/notifications/download_notifier_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(downloadNotificationChannel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('sends progress snapshots to the native live update', () async {
    const notifier = AndroidDownloadNotifier();
    notifier.showProgress(completed: 1, total: 4, percent: 25, failed: 0);
    notifier.complete(completed: 4, total: 4, failed: 0);
    notifier.cancel();
    await Future<void>.delayed(Duration.zero);

    expect(calls.map((call) => call.method).toList(), [
      'showProgress',
      'complete',
      'cancel',
    ]);
    expect(calls[0].arguments, {
      'completed': 1,
      'total': 4,
      'percent': 25,
      'failed': 0,
    });
    expect(calls[1].arguments, {'completed': 4, 'total': 4, 'failed': 0});
  });

  test('missing native handler is ignored', () async {
    messenger.setMockMethodCallHandler(channel, null);

    const notifier = AndroidDownloadNotifier();
    notifier.showProgress(completed: 0, total: 2, percent: 0, failed: 0);
    await Future<void>.delayed(Duration.zero);
  });
}
