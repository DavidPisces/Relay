import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import '../cache/thumb_cache.dart';
import 'thumb_bytes.dart';

export 'thumb_bytes.dart';

/// An [ImageProvider] that reads the camera's JPEG thumbnail through the
/// on-disk [thumbCache] first and only then from the camera.
///
/// The cache key is the photo's DLNA object id plus the resource profile, so a
/// Sony URL whose token changes between sessions still hits the same file.
class ThumbImage extends ImageProvider<ThumbImage> {
  const ThumbImage({
    required this.url,
    required this.cacheKey,
    this.scale = 1.0,
  });

  final String url;
  final String cacheKey;
  final double scale;

  @override
  Future<ThumbImage> obtainKey(ImageConfiguration configuration) {
    return SynchronousFuture<ThumbImage>(this);
  }

  @override
  ImageStreamCompleter loadImage(ThumbImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _loadAsync(key, decode),
      scale: key.scale,
      debugLabel: key.url,
      informationCollector: () => <DiagnosticsNode>[
        DiagnosticsProperty<ImageProvider>('Image provider', this),
        DiagnosticsProperty<ThumbImage>('Image key', key),
      ],
    );
  }

  Future<ui.Codec> _loadAsync(
    ThumbImage key,
    ImageDecoderCallback decode,
  ) async {
    try {
      final cached = await thumbCache.read(key.cacheKey);
      final Uint8List bytes;
      if (cached != null && cached.isNotEmpty) {
        bytes = cached;
      } else {
        final downloaded = await loadThumbBytes(
          cacheKey: key.cacheKey,
          url: key.url,
        );
        if (downloaded.isEmpty) {
          throw StateError('缩略图为空：${key.url}');
        }
        // Persist in the background; the frame should not wait on the disk.
        unawaited(thumbCache.write(key.cacheKey, downloaded));
        bytes = downloaded;
      }
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (error) {
      // Give the image cache a chance to drop the failed key before the error
      // reaches the errorBuilder.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(key));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) {
    if (other.runtimeType != runtimeType) return false;
    return other is ThumbImage &&
        other.url == url &&
        other.cacheKey == cacheKey &&
        other.scale == scale;
  }

  @override
  int get hashCode => Object.hash(url, cacheKey, scale);

  @override
  String toString() => '${objectRuntimeType(this, 'ThumbImage')}("$url")';
}

/// Decode width shared by the album grid and the connect page's recent shots.
///
/// A 172dp tile at 3x needs ~516px and the camera's `JPEG_SM` resource is
/// 640px wide, so 560 keeps the tile sharp while cutting the decoded bitmap
/// (and the image cache) roughly in half compared with decoding at 640.
const int kThumbDecodeWidth = 560;

/// Decode width for the full-bleed poster. A 560px thumbnail stretched over a
/// 412x915 frame is a 2.4x upscale, which reads as mush; the poster asks for a
/// larger decode of the *same* cached bytes, so nothing extra is downloaded.
const int kPosterDecodeWidth = 1280;

/// The poster's copy of the thumbnail pipeline: same URL, same on-disk cache
/// entry, larger decode.
ImageProvider<Object> posterImageFor({
  required String id,
  required String profile,
  required String url,
}) {
  return ResizeImage(
    ThumbImage(url: url, cacheKey: '$id|$profile'),
    width: kPosterDecodeWidth,
    policy: ResizeImagePolicy.fit,
  );
}

/// Builds the provider for one camera thumbnail.
///
/// The key is `objectId|profile`, so the same photo reuses one disk entry and
/// one in-memory decode across the album and the connect page.
ImageProvider<Object> thumbImageFor({
  required String id,
  required String profile,
  required String url,
}) {
  return ResizeImage(
    ThumbImage(url: url, cacheKey: '$id|$profile'),
    width: kThumbDecodeWidth,
    policy: ResizeImagePolicy.fit,
  );
}
