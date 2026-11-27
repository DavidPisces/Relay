import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../dlna/models.dart';
import '../ptp/ptp_ip.dart';
import '../ptp/ptp_registry.dart';
import 'gallery_saver.dart';
import 'photo_downloader_base.dart';

/// Downloads a JPEG or NEF from the connected Nikon PTP/IP session.
///
/// PTP sockets cannot be shared with the isolate-based HTTP downloader, so this
/// implementation stays on the main isolate and lets the session serialize its
/// own transactions. JPEG goes to the system photo library; NEF/NRW stays in
/// the app's `Nikon` document folder because photo libraries do not index RAW.
class PtpPhotoDownloader implements PhotoDownloader {
  PtpPhotoDownloader({
    GallerySaver? gallerySaver,
    Future<Directory> Function()? temporaryDirectoryProvider,
    Future<Directory> Function()? documentsDirectoryProvider,
  }) : _gallerySaver = gallerySaver ?? createGallerySaver(),
       _temporaryDirectoryProvider =
           temporaryDirectoryProvider ?? getTemporaryDirectory,
       _documentsDirectoryProvider =
           documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  final GallerySaver _gallerySaver;
  final Future<Directory> Function() _temporaryDirectoryProvider;
  final Future<Directory> Function() _documentsDirectoryProvider;

  @override
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    DownloadTicket? ticket,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  }) async {
    if (cancellation?.isCanceled ?? false) {
      throw const DownloadCanceledException();
    }
    final source = PtpRegistry.active;
    if (source == null) {
      throw const PhotoDownloadException('尼康相机未连接，请重新连接后重试。');
    }
    final handle = PtpRegistry.handleFromUrl(res.url);
    final safeName = sanitizePhotoFileName(fileName);
    final temporaryDirectory = await _temporaryDirectoryProvider();
    final temporary = File(
      '${temporaryDirectory.path}${Platform.pathSeparator}'
      'ptp-${DateTime.now().microsecondsSinceEpoch}-$safeName',
    );

    try {
      await source.downloadObject(
        handle,
        temporary.path,
        size: res.size,
        onProgress: onProgress,
        isCanceled: () => cancellation?.isCanceled ?? false,
      );
      if (cancellation?.isCanceled ?? false) {
        throw const DownloadCanceledException();
      }
      final bytes = await temporary.length();
      if (!_isGalleryImage(safeName)) {
        return await _publishFile(
          temporary,
          safeName: safeName,
          profile: profile,
          bytes: bytes,
        );
      }

      final saved = await _gallerySaver.saveImage(
        sourcePath: temporary.path,
        fileName: safeName,
        album: 'Relay',
      );
      return DownloadResult(
        path: saved.uri,
        displayPath: saved.displayPath,
        bytes: bytes,
        fileName: safeName,
        profile: profile,
      );
    } on PtpIpCanceledException {
      throw const DownloadCanceledException();
    } on PtpIpException catch (error) {
      throw PhotoDownloadException(error.message);
    } on GallerySaveException catch (error) {
      throw PhotoDownloadException(error.message);
    } finally {
      if (await temporary.exists()) {
        try {
          await temporary.delete();
        } catch (_) {
          // The staging file is best-effort cleanup.
        }
      }
    }
  }

  Future<DownloadResult> _publishFile(
    File temporary, {
    required String safeName,
    required String profile,
    required int bytes,
  }) async {
    final documents = await _documentsDirectoryProvider();
    final directory = Directory(
      '${documents.path}${Platform.pathSeparator}Nikon',
    );
    await directory.create(recursive: true);
    final target = await _uniqueFile(directory, safeName);
    try {
      await temporary.rename(target.path);
    } on FileSystemException {
      await temporary.copy(target.path);
    }
    return DownloadResult(
      path: target.uri.toString(),
      displayPath: '应用文件/Nikon/${target.uri.pathSegments.last}',
      bytes: bytes,
      fileName: safeName,
      profile: profile,
    );
  }

  Future<File> _uniqueFile(Directory directory, String fileName) async {
    var candidate = File('${directory.path}${Platform.pathSeparator}$fileName');
    if (!await candidate.exists()) return candidate;
    final dot = fileName.lastIndexOf('.');
    final stem = dot > 0 ? fileName.substring(0, dot) : fileName;
    final extension = dot > 0 ? fileName.substring(dot) : '';
    for (var index = 1; index < 1000; index++) {
      candidate = File(
        '${directory.path}${Platform.pathSeparator}$stem-$index$extension',
      );
      if (!await candidate.exists()) return candidate;
    }
    return candidate;
  }

  /// Photo libraries index JPEG/HEIF; RAW and TIFF stay in the app folder so
  /// the user can still export or hand them to a desktop editor.
  static bool _isGalleryImage(String fileName) {
    final lower = fileName.toLowerCase();
    return lower.endsWith('.jpg') || lower.endsWith('.jpeg');
  }

  @override
  Future<void> dispose() async {}
}
