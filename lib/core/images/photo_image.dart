import 'package:flutter/painting.dart';

import '../../state/album_photo.dart';
import 'ptp_object_image.dart';
import 'thumb_image.dart';

/// Chooses the full-screen preview provider for one camera photo.
///
/// DLNA cameras expose the original as an HTTP URL. PTP/IP cameras expose the
/// original as a handle; JPEG can be fetched, but RAW cannot be decoded by
/// Flutter, so RAW previews fall back to the camera's embedded JPEG thumbnail.
ImageProvider<Object>? photoPreviewImage(AlbumPhoto photo) {
  final preview = photo.preview;
  final original = photo.original;
  if (original == null) {
    return preview == null
        ? null
        : thumbImageFor(
            id: photo.id,
            profile: preview.profile,
            url: preview.url,
          );
  }
  if (original.url.startsWith('ptp://')) {
    if (_isRaw(photo.filename) || (original.size ?? 0) > 24 * 1024 * 1024) {
      return preview == null
          ? null
          : thumbImageFor(
              id: photo.id,
              profile: preview.profile,
              url: preview.url,
            );
    }
    return PtpObjectImage(
      url: original.url,
      cacheKey: '${photo.id}|ORG',
    );
  }
  return NetworkImage(original.url);
}

bool _isRaw(String filename) {
  final lower = filename.toLowerCase();
  return lower.endsWith('.nef') || lower.endsWith('.nrw');
}
