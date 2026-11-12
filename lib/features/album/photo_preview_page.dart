
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:flutter/services.dart';

import '../../state/album_photo.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import 'download_flow.dart';

/// Full-screen viewer for the camera's original image resource.
class PhotoPreviewPage extends StatefulWidget {
  const PhotoPreviewPage({
    super.key,
    required this.photo,
    required this.controller,
  });

  final AlbumPhoto photo;
  final CameraController controller;

  @override
  State<PhotoPreviewPage> createState() => _PhotoPreviewPageState();
}

class _PhotoPreviewPageState extends State<PhotoPreviewPage> {
  var _attempt = 0;

  @override
  Widget build(BuildContext context) {
    final photo = widget.photo;
    final original = photo.original;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.black,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(
            children: [
              _PreviewTopBar(
                photo: photo,
                canDownload: original != null,
                onDownload: () =>
                    startPhotoDownloadFlow(context, widget.controller, [photo]),
              ),
              Expanded(
                child: original == null
                    ? _PreviewUnavailable(
                        message: '这张照片没有可预览的原图地址。',
                        onRetry: null,
                      )
                    : InteractiveViewer(
                        minScale: 1,
                        maxScale: 4,
                        boundaryMargin: const EdgeInsets.all(60),
                        child: SizedBox.expand(
                          child: Image.network(
                            original.url,
                            key: ValueKey('original-${photo.id}-$_attempt'),
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.medium,
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) return child;
                              final total = progress.expectedTotalBytes;
                              final value = total != null && total > 0
                                  ? progress.cumulativeBytesLoaded / total
                                  : null;
                              return _PreviewLoading(progress: value);
                            },
                            errorBuilder: (context, error, stackTrace) {
                              return _PreviewUnavailable(
                                message: '原图加载失败，请检查相机连接后重试。',
                                onRetry: () => setState(() => _attempt += 1),
                              );
                            },
                          ),
                        ),
                      ),
              ),
              _PreviewInfoBar(photo: photo),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewTopBar extends StatelessWidget {
  const _PreviewTopBar({
    required this.photo,
    required this.canDownload,
    required this.onDownload,
  });

  final AlbumPhoto photo;
  final bool canDownload;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 56,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ClipRect(
            child: ProgressiveBlur(
              maxSigma: 18,
              direction: ProgressiveBlurDirection.topToBottom,
              falloff: 1.2,
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x99000000),
                  Color(0x4D000000),
                  Colors.transparent,
                ],
              ),
            ),
          ),
          SizedBox(
            height: 56,
            child: Row(
              children: [
                Tooltip(
                  message: '关闭预览',
                  child: GlassIconButton(
                    semanticLabel: '关闭预览',
                    onPressed: () => Navigator.of(context).maybePop(),
                    size: 38,
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 23,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: Text(
                    photo.filename,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: Colors.white,
                    ),
                  ),
                ),
                Tooltip(
                  message: '下载这张照片',
                  child: GlassIconButton(
                    semanticLabel: '下载这张照片',
                    onPressed: canDownload ? onDownload : null,
                    size: 38,
                    icon: Icon(
                      Icons.download_rounded,
                      size: 22,
                      color: canDownload ? Colors.white : Colors.white38,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewInfoBar extends StatelessWidget {
  const _PreviewInfoBar({required this.photo});

  final AlbumPhoto photo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.transparent, Color(0x99000000)],
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text(
              '原图',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.white,
                height: 1.2,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${photo.dateLabel} · ${photo.resolutionLabel} · ${photo.sizeLabel}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                height: 1.3,
                color: Colors.white70,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewLoading extends StatelessWidget {
  const _PreviewLoading({required this.progress});

  final double? progress;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 34,
            height: 34,
            child: CircularProgressIndicator(
              strokeWidth: 2.4,
              value: progress,
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              backgroundColor: Colors.white24,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            progress == null
                ? '正在加载原图…'
                : '正在加载原图 ${(progress! * 100).round()}%',
            style: const TextStyle(
              fontSize: 12,
              height: 1.4,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewUnavailable extends StatelessWidget {
  const _PreviewUnavailable({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.broken_image_outlined,
              size: 42,
              color: Colors.white54,
            ),
            const SizedBox(height: 14),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                height: 1.6,
                color: Colors.white70,
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 18),
              AppTextButton(
                label: '重新加载',
                color: Colors.white,
                fontSize: 13,
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 22),
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
