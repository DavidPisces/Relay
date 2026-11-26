import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';

/// The Live Activity cannot read Flutter's theme, so `RelayTheme` repeats the
/// `AppColors` values as ARGB literals. This test keeps the two in sync
/// (DESIGN_LANGUAGE.md §7.6.7).
void main() {
  test('RelayTheme mirrors AppColors', () {
    final source = File(
      'ios/PhotoSyncWidget/RelayLiveActivityDesign.swift',
    ).readAsStringSync();
    final pattern = RegExp(
      r'static let (\w+) = Color\(argb: 0x([0-9A-Fa-f]{8})\)',
    );
    final swift = {
      for (final match in pattern.allMatches(source))
        match.group(1)!: int.parse(match.group(2)!, radix: 16),
    };

    const expected = <String, Color>{
      'canvas': AppColors.canvas,
      'raised': AppColors.raised,
      'raised2': AppColors.raised2,
      'paper': AppColors.paper,
      'ink2': AppColors.ink2,
      'ink3': AppColors.ink3,
      'ink4': AppColors.ink4,
      'line': AppColors.line,
      'line2': AppColors.line2,
      'live': AppColors.live,
      'warn': AppColors.warn,
      'danger': AppColors.danger,
    };

    for (final entry in expected.entries) {
      expect(
        swift[entry.key],
        entry.value.toARGB32(),
        reason: 'RelayTheme.${entry.key} drifted from AppColors.${entry.key}',
      );
    }
  });
}
