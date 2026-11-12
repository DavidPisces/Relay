import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../core/format.dart';
import '../../state/album_photo.dart';
import '../../state/app_settings.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../download/download_page.dart';

/// Opens the floating download confirmation for [photos], queues them and
/// pushes the download-progress page.
Future<void> startPhotoDownloadFlow(
  BuildContext context,
  CameraController controller,
  List<AlbumPhoto> photos, {
  bool import = false,
}) async {
  if (photos.isEmpty) {
    await showAppDialog(
      context,
      title: '还没有选择照片',
      message: '在相册中长按照片，或点右上角的选择按钮，选中照片后再下载。',
    );
    return;
  }
  if (!controller.isConnected) {
    await showAppDialog(
      context,
      title: '尚未连接相机',
      message: '请先连接相机的 DIRECT-xxxx Wi-Fi，连接成功后再下载照片。',
      icon: Icons.wifi_off_rounded,
      tone: AppColors.red,
    );
    return;
  }

  final settings = controller.settings;
  final downloadable = <AlbumPhoto>[];
  var skipped = 0;
  for (final photo in photos) {
    if (photo.importResFor(settings) == null) {
      skipped++;
    } else {
      downloadable.add(photo);
    }
  }
  if (downloadable.isEmpty) {
    await showAppDialog(
      context,
      title: '无法下载照片',
      message: '所选照片没有可用的下载地址，请刷新相册后重试。',
      icon: Icons.error_outline_rounded,
      tone: AppColors.red,
    );
    return;
  }

  final confirmed = await showAppSheet<bool>(
    context,
    child: _DownloadConfirmSheet(
      photos: downloadable,
      settings: settings,
      skippedCount: skipped,
      import: import,
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final error = controller.enqueueDownloads(downloadable);
  if (error != null) {
    if (context.mounted) {
      await showAppDialog(
        context,
        title: import ? '无法开始导入' : '无法开始下载',
        message: error,
        icon: Icons.error_outline_rounded,
        tone: AppColors.red,
      );
    }
    return;
  }

  controller.exitSelectionMode();
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (routeContext) => DownloadPage(controller: controller),
    ),
  );
}

class _DownloadConfirmSheet extends StatelessWidget {
  const _DownloadConfirmSheet({
    required this.photos,
    required this.settings,
    required this.skippedCount,
    this.import = false,
  });

  final List<AlbumPhoto> photos;
  final AppSettings settings;
  final int skippedCount;
  final bool import;

  @override
  Widget build(BuildContext context) {
    final totalBytes = photos.fold<int>(0, (sum, photo) {
      return sum + (photo.importResFor(settings)?.size ?? 0);
    });
    final qualityLabel = settings.quality.label;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          import ? '导入 ${photos.length} 张照片' : '下载 ${photos.length} 张照片',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            height: 1.3,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '照片将按「$qualityLabel」保存到系统相册，同时下载 ${settings.parallelDownloads} 张。',
          style: const TextStyle(
            fontSize: 12,
            height: 1.5,
            color: AppColors.faint,
          ),
        ),
        if (skippedCount > 0) ...[
          const SizedBox(height: 6),
          Text(
            '有 $skippedCount 张照片没有可用的下载地址，将自动跳过。',
            style: const TextStyle(
              fontSize: 11,
              height: 1.5,
              color: Color(0xFFB45309),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _SelectedPreview(photos: photos),
        const SizedBox(height: 16),
        AppCard(
          children: [
            InfoRow(label: '照片数量', value: '${photos.length} 张'),
            InfoRow(label: '传输质量', value: qualityLabel),
            InfoRow(label: '预计大小', value: formatBytes(totalBytes)),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            AppTextButton(
              label: '取消',
              color: AppColors.muted,
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onPressed: () => Navigator.of(context).pop(false),
            ),
            const Spacer(),
            SizedBox(
              width: 148,
              child: PrimaryButton(
                label: import ? '开始导入' : '开始下载',
                onPressed: () => Navigator.of(context).pop(true),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _SelectedPreview extends StatelessWidget {
  const _SelectedPreview({required this.photos});

  final List<AlbumPhoto> photos;

  @override
  Widget build(BuildContext context) {
    const maxVisible = 4;
    final visible = photos.take(maxVisible).toList();
    final remaining = photos.length - visible.length;

    return Row(
      children: [
        for (var i = 0; i < visible.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 54,
              height: 54,
              child: _SheetThumb(photo: visible[i]),
            ),
          ),
        ],
        if (remaining > 0) ...[
          const SizedBox(width: 8),
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: AppColors.surfaceAlt,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Center(
              child: Text(
                '+$remaining',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _SheetThumb extends StatelessWidget {
  const _SheetThumb({required this.photo});

  final AlbumPhoto photo;

  @override
  Widget build(BuildContext context) {
    final preview = photo.preview;
    if (preview == null) {
      return const ColoredBox(
        color: AppColors.thumbBackdrop,
        child: Center(
          child: Icon(
            Icons.image_not_supported_outlined,
            size: 18,
            color: Color(0xFFC4C7CE),
          ),
        ),
      );
    }
    return Image.network(
      preview.url,
      fit: BoxFit.cover,
      cacheWidth: 162,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const ColoredBox(color: AppColors.thumbBackdrop);
      },
      errorBuilder: (context, error, stackTrace) {
        return const ColoredBox(
          color: AppColors.thumbBackdrop,
          child: Center(
            child: Icon(
              Icons.image_not_supported_outlined,
              size: 18,
              color: Color(0xFFC4C7CE),
            ),
          ),
        );
      },
    );
  }
}
