import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/features/connect/frosted_poster_text.dart';

/// A 1x1 transparent PNG. The frosted line only needs a provider it can resolve
/// later; every assertion here runs before that decode completes.
final Uint8List _kTransparentPng = Uint8List.fromList(const <int>[
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89,
  0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41, 0x54,
  0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00, 0x05, 0x00,
  0x01, 0x0D, 0x0A, 0x2D, 0xB4,
  0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the bundled poster serif ships with the app', () async {
    final data = await rootBundle.load('assets/fonts/Prata-Regular.ttf');
    expect(data.lengthInBytes, greaterThan(50 * 1024));
  });

  test('the font licence ships next to it', () async {
    final license = await rootBundle.loadString(
      'assets/fonts/Prata-OFL.txt',
    );
    expect(license, contains('SIL Open Font License'));
    expect(license, contains('Prata Project Authors'));
  });

  testWidgets('the frosted line keeps font features and variations', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: FrostedPosterText(
          text: '11/12',
          style: const TextStyle(
            fontFamily: 'PosterSerif',
            fontStyle: FontStyle.italic,
            fontFeatures: [FontFeature.tabularFigures()],
            fontVariations: [FontVariation('wght', 300)],
          ),
          provider: MemoryImage(_kTransparentPng),
          posterSize: const Size(600, 900),
          origin: Offset.zero,
        ),
      ),
    );

    // `_withoutColor` rebuilds the style for the shader paint. Anything it
    // forgets is dropped silently, so pin the typographic fields here.
    final style = tester.widget<Text>(find.text('11/12')).style!;
    expect(style.fontStyle, FontStyle.italic);
    expect(style.fontFeatures!.single.feature, 'tnum');
    expect(style.fontVariations!.single.axis, 'wght');
    expect(style.fontVariations!.single.value, closeTo(300, 0.001));
  });
}
