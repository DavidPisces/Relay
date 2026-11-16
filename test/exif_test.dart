import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/exif/exif.dart';
import 'package:iem_app/core/exif/exif_summary.dart';

/// A real ILCE-6000 `JPEG_SM` preview: the exact bytes the camera serves for
/// the poster, including the EXIF block of the original.
Uint8List _preview() => File('test/fixtures/DSC03235_sm.jpg').readAsBytesSync();

void main() {
  test('reads the camera settings recorded in a preview JPEG', () {
    final exif = readPhotoExif(_preview());

    expect(exif, isNotNull);
    expect(exif!.takenAt, DateTime(2026, 11, 2, 21, 19, 13));
    expect(exif.iso, 400);
    expect(exif.aperture, 5.6);
    expect(exif.shutterSeconds, closeTo(1 / 80, 1e-9));
    expect(exif.focalMillimeters, 50);
    expect(exif.lensModel, 'E PZ 16-50mm F3.5-5.6 OSS');
    expect(exif.cameraModel, 'ILCE-6000');
    expect(photoExifCameraLine(exif), '21:19 ISO400 F5.6 1/80 50mm');
    expect(photoExifLensLine(exif), 'E PZ 16-50mm F3.5-5.6 OSS');
  });

  test('a preview without EXIF, or a truncated one, reads as null', () {
    expect(readPhotoExif(Uint8List(0)), isNull);
    expect(readPhotoExif(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9])), isNull);
    expect(readPhotoExif(Uint8List.fromList('not a jpeg'.codeUnits)), isNull);

    // Cut the APP1 segment in the middle: the reader must stop, not throw.
    final bytes = _preview();
    expect(readPhotoExif(Uint8List.sublistView(bytes, 0, 128)), isNull);
  });

  test('the camera line keeps the fields a photo actually has', () {
    expect(photoExifCameraLine(null), isNull);
    expect(photoExifCameraLine(const PhotoExif()), isNull);
    expect(photoExifLensLine(null), isNull);
    expect(photoExifLensLine(const PhotoExif()), isNull);

    final timeOnly = PhotoExif(takenAt: DateTime(2026, 1, 2, 3, 4, 5));
    expect(photoExifCameraLine(timeOnly), '03:04');

    final noLens = PhotoExif(
      iso: 160,
      aperture: 5,
      shutterSeconds: 1 / 60,
      focalMillimeters: 34,
    );
    expect(photoExifCameraLine(noLens), 'ISO160 F5.0 1/60 34mm');
    expect(photoExifLensLine(noLens), isNull);

    final lensOnly = PhotoExif(lensModel: 'FE 55mm F1.8 ZA');
    expect(photoExifCameraLine(lensOnly), isNull);
    expect(photoExifLensLine(lensOnly), 'FE 55mm F1.8 ZA');
  });

  test('shutter speeds read as fractions below one second', () {
    expect(formatShutter(1 / 80), '1/80');
    expect(formatShutter(1 / 60), '1/60');
    expect(formatShutter(0.5), '1/2');
    expect(formatShutter(2), '2s');
    expect(formatShutter(2.5), '2.5s');
    expect(formatShutter(0.3), '0.3s');
    expect(formatShutter(null), isNull);
    expect(formatShutter(0), isNull);
  });
}
