import 'dart:async';

import '../dlna/models.dart';

class DownloadResult {
  const DownloadResult({
    required this.path,
    required this.displayPath,
    required this.bytes,
    required this.fileName,
    required this.profile,
  });

  /// Platform locator for the saved photo (content URI, Photos identifier or
  /// file URI), not a path inside the app sandbox.
  final String path;

  /// Human-readable album location shown in the download list.
  final String displayPath;
  final int bytes;
  final String fileName;
  final String profile;
}

/// A user-facing download failure raised by a downloader implementation.
class PhotoDownloadException implements Exception {
  const PhotoDownloadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Raised when the caller (pause/cancel) aborts a transfer. This is normal
/// control flow, not a camera error, so the queue keeps the task's paused or
/// canceled state instead of showing a failure.
class DownloadCanceledException implements Exception {
  const DownloadCanceledException();

  @override
  String toString() => '下载已取消';
}

/// One-shot signal used by the queue to abort a running transfer. Downloader
/// implementations listen to [whenCanceled] and stop their HTTP work.
class DownloadCancellation {
  final Completer<void> _canceled = Completer<void>();

  bool get isCanceled => _canceled.isCompleted;

  Future<void> get whenCanceled => _canceled.future;

  void cancel() {
    if (!_canceled.isCompleted) _canceled.complete();
  }
}

abstract class PhotoDownloader {
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  });

  Future<void> dispose();
}

String sanitizePhotoFileName(String raw) {
  var name = raw.trim();
  name = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_');
  name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (name.isEmpty) name = 'photo';
  if (!name.contains('.')) name = '$name.jpg';
  if (name.length > 120) {
    final dot = name.lastIndexOf('.');
    final extension = dot > 0 ? name.substring(dot) : '';
    name = name.substring(0, 120 - extension.length) + extension;
  }
  return name;
}
