import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/format.dart';

void main() {
  test('formatSpeed picks a unit and keeps one decimal below ten', () {
    expect(formatSpeed(null), '0 B/s');
    expect(formatSpeed(0), '0 B/s');
    expect(formatSpeed(-2048), '0 B/s');
    expect(formatSpeed(420), '420 B/s');
    expect(formatSpeed(1024), '1.0 KB/s');
    expect(formatSpeed(24 * 1024), '24 KB/s');
    expect(formatSpeed(1.5 * 1024 * 1024), '1.5 MB/s');
    expect(formatSpeed(20 * 1024 * 1024), '20 MB/s');
  });
}
