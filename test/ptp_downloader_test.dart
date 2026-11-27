import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/ptp/ptp_registry.dart';
import 'package:iem_app/core/storage/gallery_saver_base.dart';
import 'package:iem_app/core/storage/ptp_photo_downloader.dart';

void main() {
  test('JPEG goes through the gallery saver', () async {
    final root = await Directory.systemTemp.createTemp('ptp-gallery');
    addTearDown(() => root.delete(recursive: true));
    final source = _FakeSource({
      1: <int>[1, 2, 3, 4],
    });
    PtpRegistry.activate(source);
    addTearDown(() => PtpRegistry.deactivate(source));
    final gallery = _FakeGallerySaver();

    final downloader = PtpPhotoDownloader(
      gallerySaver: gallery,
      temporaryDirectoryProvider: () async => root,
      documentsDirectoryProvider: () async => root,
    );
    final result = await downloader.download(
      const DlnaRes(
        url: 'ptp://object/1',
        protocolInfo: 'ptp-get:*:image/jpeg:*',
        size: 4,
      ),
      fileName: 'DSC_0001.JPG',
      profile: 'ORG',
    );

    expect(gallery.saved, hasLength(1));
    expect(gallery.saved.single.fileName, 'DSC_0001.JPG');
    expect(result.bytes, 4);
    expect(result.path, 'file:///fake/DSC_0001.JPG');
    expect(root.listSync(), isEmpty);
  });

  test('NEF goes to the app Nikon folder, not the gallery', () async {
    final root = await Directory.systemTemp.createTemp('ptp-raw');
    addTearDown(() => root.delete(recursive: true));
    final temp = Directory('${root.path}/tmp');
    final documents = Directory('${root.path}/documents');
    await temp.create();
    await documents.create();
    final source = _FakeSource({
      2: <int>[9, 8, 7],
    });
    PtpRegistry.activate(source);
    addTearDown(() => PtpRegistry.deactivate(source));
    final gallery = _FakeGallerySaver();

    final downloader = PtpPhotoDownloader(
      gallerySaver: gallery,
      temporaryDirectoryProvider: () async => temp,
      documentsDirectoryProvider: () async => documents,
    );
    final result = await downloader.download(
      const DlnaRes(
        url: 'ptp://object/2',
        protocolInfo: 'ptp-get:*:image/x-nikon-nef:*',
        size: 3,
      ),
      fileName: 'DSC_0001.NEF',
      profile: 'ORG',
    );

    expect(gallery.saved, isEmpty);
    final saved = File.fromUri(Uri.parse(result.path));
    expect(await saved.readAsBytes(), <int>[9, 8, 7]);
    expect(saved.path, contains('Nikon'));
    expect(result.displayPath, contains('应用文件/Nikon'));
    expect(temp.listSync(), isEmpty);
  });
}

class _FakeSource implements PtpMediaSource {
  _FakeSource(this.objects);

  final Map<int, List<int>> objects;

  @override
  Future<Uint8List> fetchObjectBytes(int handle, {int? maxBytes}) async {
    return Uint8List.fromList(objects[handle] ?? const <int>[]);
  }

  @override
  Future<Uint8List> fetchThumbnail(int handle) async {
    return Uint8List.fromList(objects[handle] ?? const <int>[]);
  }

  @override
  Future<void> downloadObject(
    int handle,
    String filePath, {
    int? size,
    void Function(int received, int? total)? onProgress,
    bool Function()? isCanceled,
  }) async {
    final bytes = objects[handle] ?? const <int>[];
    await File(filePath).writeAsBytes(bytes);
    onProgress?.call(bytes.length, bytes.length);
  }
}

class _FakeGallerySaver implements GallerySaver {
  final List<({String fileName, String path})> saved = [];

  @override
  Future<SavedPhoto> saveImage({
    required String sourcePath,
    required String fileName,
    String album = 'Relay',
  }) async {
    saved.add((fileName: fileName, path: sourcePath));
    return SavedPhoto(
      uri: 'file:///fake/$fileName',
      displayPath: '相册/Relay/$fileName',
    );
  }
}
