import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/diagnostics/ptp_diagnostics_io.dart';

void main() {
  test('writes, reads and clears the transport log', () async {
    final root = await Directory.systemTemp.createTemp('relay-ptp-log');
    addTearDown(() => root.delete(recursive: true));
    final log = FilePtpDiagnostics(directory: root);

    log.log('ptp', 'hello');
    log.log('index', '图库索引不可用（0x2005），改用遍历');
    await log.flush();

    final text = await log.read();
    expect(text, contains('[ptp] hello'));
    expect(text, contains('[index] 图库索引不可用'));

    await log.clear();
    expect((await log.read()).trim(), isEmpty);
  });

  test('rotates an oversized log into one backup file', () async {
    final root = await Directory.systemTemp.createTemp('relay-ptp-log-rotate');
    addTearDown(() => root.delete(recursive: true));
    final log = FilePtpDiagnostics(directory: root);

    // The queue is capped at 500 lines, so the file has to be grown in
    // batches; a few batches take it past the 512 KiB rotation threshold.
    var line = 0;
    for (var batch = 0; batch < 40; batch++) {
      for (var index = 0; index < 500; index++) {
        log.log('chunk', '第 ${line++} 块 offset=${line * 1048576}');
      }
      await log.flush();
    }
    log.log('ptp', 'after rotation');
    await log.flush();

    final current = File('${root.path}/ptp.log');
    final backup = File('${root.path}/ptp.log.1');
    expect(await backup.exists(), isTrue);
    expect(await backup.length(), greaterThan(480 * 1024));
    // The rotation check runs before a batch is appended, so the live file can
    // overshoot the cap by one flush.
    expect(await current.length(), lessThan(600 * 1024));
    expect(await current.readAsString(), contains('after rotation'));
  });
}
