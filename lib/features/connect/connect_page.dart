import 'package:flutter/material.dart';

import '../../app/app_icons.dart';
import '../../app/app_theme.dart';
import '../../core/format.dart';
import '../../core/pairing/pairing_models.dart';
import '../../core/images/thumb_image.dart';
import '../../state/album_photo.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../album/photo_preview_page.dart';
import '../device/device_switcher_sheet.dart';
import '../download/download_page.dart';
import '../pair/pair_sheet.dart';

class ConnectPage extends StatelessWidget {
  const ConnectPage({super.key, required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.connectViewChanges,
      builder: (context, _) {
        return ListView(
          padding: AppSizes.pagePadding.copyWith(
            // All tabs share the same large-title header and content gap.
            top: AppSizes.contentTopInset(context) + AppSizes.contentTopGap,
            // The bottom tab bar is translucent and overlays the page.
            bottom: AppSizes.bottomNavInset(context) + 20,
          ),
          children: [
            _CameraPanel(controller: controller),
            if (!controller.isConnected) ...[
              if (controller.hasCameras)
                _ActiveCameraCard(controller: controller)
              else
                _PairingGuide(controller: controller),
            ],
            if (controller.isConnected) ...[
              _RecentShots(controller: controller),
              const AppSectionHead(title: '设备信息'),
              AppCard(
                children: [
                  InfoRow(label: '设备名称', value: controller.cameraTitle),
                  const InfoRow(label: '连接方式', value: 'Wi-Fi'),
                  InfoRow(
                    label: '设备状态',
                    valueWidget: _DeviceStatePill(phase: controller.phase),
                  ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _CameraPanel extends StatelessWidget {
  const _CameraPanel({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final phase = controller.phase;
    final hasCamera = controller.hasCameras;
    final connected = phase == ConnectionPhase.connected;
    final connecting = phase == ConnectionPhase.connecting;
    final pairing = controller.pairingPhase;
    final pairingBusy = pairing.isBusy;
    final manual = pairing == PairingPhase.manual;
    final lost = controller.connectionLost;

    final statusText = pairingBusy
        ? controller.pairingMessage ?? '正在连接相机…'
        : manual
        ? controller.pairingMessage ?? '请先在系统设置连接相机 Wi-Fi'
        : lost
        ? '连接已断开，请重新连接'
        : switch (phase) {
            ConnectionPhase.idle => '等待连接设备',
            ConnectionPhase.connecting => '正在连接相机…',
            ConnectionPhase.connected => '设备已连接',
            ConnectionPhase.error => '连接失败，请重试',
          };
    final statusColor =
        lost || pairing == PairingPhase.error || phase == ConnectionPhase.error
        ? AppColors.red
        : pairingBusy || connecting
        ? AppColors.accent
        : connected
        ? AppColors.green
        : AppColors.muted;
    final buttonLabel = pairingBusy || connecting
        ? '正在连接…'
        : connected
        ? '断开连接'
        : lost
        ? '重新连接'
        : hasCamera
        ? '连接相机'
        : '添加相机';
    final title = controller.deviceDisplayName;
    final titleSize = title.length > 26
        ? 22.0
        : title.length > 19
        ? 25.0
        : 28.0;
    final errorText = manual || lost
        ? null
        : controller.pairingError ?? controller.connectionError;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const SonyCameraGlyph(size: 104),
        const SizedBox(height: 24),
        Text(
          title,
          key: const ValueKey('connect-camera-title'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: titleSize,
            fontWeight: FontWeight.w700,
            height: 1.25,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (pairingBusy || connecting)
              const SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  valueColor: AlwaysStoppedAnimation<Color>(AppColors.accent),
                ),
              )
            else
              StatusDot(color: statusColor),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                statusText,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.3, color: statusColor),
              ),
            ),
          ],
        ),
        if (!connected) ...[
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(
              key: const ValueKey('connect-primary'),
              label: buttonLabel,
              busy: connecting || pairingBusy,
              onPressed: pairingBusy || connecting
                  ? null
                  : connected
                  ? controller.disconnect
                  : hasCamera
                  ? () => controller.connectCamera()
                  : () => _openPairing(context, controller),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          hasCamera ? '通过 Wi-Fi 与相机建立无线连接' : '首次使用需要先添加相机',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 12,
            height: 1.4,
            color: AppColors.faint,
          ),
        ),
        if (errorText != null && !pairingBusy) ...[
          const SizedBox(height: 10),
          Text(
            errorText,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.red,
            ),
          ),
        ],
        if (manual && !pairingBusy) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TextButton(
                key: const ValueKey('connect-open-wifi-settings'),
                onPressed: controller.openWifiSettings,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accent,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: const Text('打开系统 Wi-Fi 设置'),
              ),
              TextButton(
                key: const ValueKey('connect-manual-confirm'),
                onPressed: () => controller.connectCamera(force: true),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.muted,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(fontSize: 12),
                ),
                child: const Text('我已连接'),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _PairingGuide extends StatelessWidget {
  const _PairingGuide({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final pairing = controller.pairingPhase;
    final busy = pairing.isBusy;
    final supportsNfc = controller.nfcSupported;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AppSectionHead(title: '添加相机'),
        Container(
          key: const ValueKey('pairing-guide'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 21,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '还没有添加相机',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            height: 1.25,
                            color: AppColors.ink,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          '添加时会保存相机 Wi-Fi 和密码，连接时自动加入。',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.4,
                            color: AppColors.faint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const _PairingStep(
                index: 1,
                text: '在相机上打开「发送到智能手机」，让相机显示 Wi-Fi 信息。',
              ),
              const SizedBox(height: 8),
              const _PairingStep(index: 2, text: '找到 DIRECT-XXXX 网络名称和 8 位密码。'),
              const SizedBox(height: 8),
              _PairingStep(
                index: 3,
                text: supportsNfc
                    ? '把手机靠近相机的 NFC 标记，或手动输入 Wi-Fi 名称和密码。'
                    : '手动输入相机屏幕上的 Wi-Fi 名称和密码。',
              ),
              if (busy) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: AppColors.accent,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Text(
                          controller.pairingMessage ?? '正在配对相机…',
                          key: const ValueKey('pairing-progress-message'),
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: AppColors.body,
                          ),
                        ),
                      ),
                      TextButton(
                        key: const ValueKey('pairing-cancel'),
                        onPressed: controller.cancelPairing,
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.muted,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(fontSize: 12),
                        ),
                        child: const Text('取消'),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: PrimaryButton(
                        key: const ValueKey('pairing-nfc'),
                        label: supportsNfc ? 'NFC 添加' : 'NFC 不可用',
                        leading: Icon(
                          Icons.nfc_rounded,
                          size: 18,
                          color: supportsNfc
                              ? Colors.white
                              : AppColors.disabledFg,
                        ),
                        height: 44,
                        onPressed: supportsNfc
                            ? () => _startNfcPairing(context, controller)
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: PrimaryButton(
                        key: const ValueKey('pairing-manual'),
                        label: '手动添加',
                        secondary: true,
                        height: 44,
                        onPressed: () => _openPairing(context, controller),
                      ),
                    ),
                  ],
                ),
              ],
              if (!supportsNfc) ...[
                const SizedBox(height: 8),
                const Text(
                  '这台设备不支持 NFC，请手动输入相机屏幕上的 Wi-Fi 名称和密码。',
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.45,
                    color: AppColors.faint,
                  ),
                ),
              ],
              if (controller.pairingError != null &&
                  pairing == PairingPhase.error) ...[
                const SizedBox(height: 10),
                Text(
                  controller.pairingError!,
                  key: const ValueKey('pairing-error'),
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.5,
                    color: AppColors.red,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PairingStep extends StatelessWidget {
  const _PairingStep({required this.index, required this.text});

  final int index;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 20,
          height: 20,
          alignment: Alignment.center,
          decoration: const BoxDecoration(
            color: AppColors.accentSoft,
            shape: BoxShape.circle,
          ),
          child: Text(
            '$index',
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w700,
              height: 1,
              color: AppColors.accent,
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              text,
              style: const TextStyle(
                fontSize: 12,
                height: 1.5,
                color: AppColors.muted,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ActiveCameraCard extends StatelessWidget {
  const _ActiveCameraCard({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final camera = controller.activeCamera;
    if (camera == null) return const SizedBox.shrink();
    final passwordKnown = controller.isPasswordKnownFor(camera);
    final passwordSaved = controller.hasSavedPasswordFor(camera);
    final passwordLabel = !passwordKnown
        ? '读取中…'
        : passwordSaved
        ? '已保存'
        : '未保存';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHead(
          title: '当前设备',
          trailing: TextButton(
            key: const ValueKey('device-list'),
            onPressed: () => showDeviceSwitcher(context, controller),
            style: TextButton.styleFrom(
              foregroundColor: AppColors.accent,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: const Text('设备列表'),
          ),
        ),
        AppCard(
          children: [
            InfoRow(
              label: '设备',
              valueWidget: Text(
                camera.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                ),
              ),
            ),
            InfoRow(label: '相机 Wi-Fi', value: camera.ssid),
            InfoRow(
              label: 'Wi-Fi 密码',
              value: passwordLabel,
              valueStyle: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: passwordKnown && !passwordSaved
                    ? AppColors.red
                    : AppColors.ink,
              ),
            ),
            InfoRow(label: '配对方式', value: camera.source.label),
            InfoRow(
              label: '配对时间',
              value: camera.pairedAt.millisecondsSinceEpoch == 0
                  ? '—'
                  : formatDate(camera.pairedAt),
            ),
          ],
        ),
        if (passwordKnown && !passwordSaved) ...[
          const SizedBox(height: 8),
          const Text(
            '这台相机还没有保存 Wi-Fi 密码。请重新配对后再连接相机。',
            style: TextStyle(fontSize: 11, height: 1.5, color: AppColors.red),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: [
            TextButton.icon(
              key: const ValueKey('pairing-repair'),
              onPressed: () =>
                  _openPairing(context, controller, existing: camera),
              icon: const Icon(Icons.settings_backup_restore_rounded, size: 16),
              label: const Text('重新配对'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accent,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (!controller.wifiJoinSupported)
              TextButton.icon(
                onPressed: controller.openWifiSettings,
                icon: const Icon(Icons.wifi_rounded, size: 16),
                label: const Text('系统 Wi-Fi'),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.muted,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  minimumSize: const Size(0, 36),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(fontSize: 12),
                ),
              ),
            const Spacer(),
            TextButton.icon(
              key: const ValueKey('pairing-forget'),
              onPressed: () => _forgetCamera(context, controller, camera),
              icon: const Icon(Icons.link_off_rounded, size: 16),
              label: const Text('忘记设备'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.muted,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 36),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

Future<void> _startNfcPairing(
  BuildContext context,
  CameraController controller,
) async {
  await controller.startNfcPairing();
  if (!context.mounted) return;
  final error = controller.pairingError;
  if (controller.pairingPhase == PairingPhase.error && error != null) {
    await showAppDialog(
      context,
      title: 'NFC 添加失败',
      message: error,
      icon: Icons.nfc_rounded,
      tone: AppColors.red,
    );
  } else if (controller.pairingPhase == PairingPhase.paired) {
    showAppSnack(context, '已添加相机，点「连接相机」连接相机 Wi-Fi');
  }
}

Future<void> _openPairing(
  BuildContext context,
  CameraController controller, {
  PairedCamera? existing,
}) async {
  final credentials = await showCameraPairingSheet(
    context,
    controller,
    existing: existing,
  );
  if (credentials == null || !context.mounted) return;
  final error = await controller.addCamera(credentials, replacing: existing);
  if (!context.mounted) return;
  if (error != null) {
    await showAppDialog(
      context,
      title: existing == null ? '添加相机失败' : '更新相机失败',
      message: error,
      icon: Icons.wifi_off_rounded,
      tone: AppColors.red,
    );
  } else {
    showAppSnack(
      context,
      existing == null ? '已保存相机，点「连接相机」连接相机 Wi-Fi' : '已更新相机信息',
    );
  }
}

Future<void> _forgetCamera(
  BuildContext context,
  CameraController controller,
  PairedCamera camera,
) async {
  final confirmed = await showAppConfirmDialog(
    context,
    title: '忘记这台相机？',
    message: '将删除「${camera.displayName}」和保存的 Wi-Fi 密码，下次使用需要重新添加。',
    confirmLabel: '忘记',
    destructive: true,
    icon: Icons.link_off_rounded,
  );
  if (!confirmed || !context.mounted) return;
  await controller.forgetCamera(camera);
  if (!context.mounted) return;
  showAppSnack(context, '已忘记 ${camera.displayName}');
}

class _RecentShots extends StatelessWidget {
  const _RecentShots({required this.controller});

  static const int _limit = 6;

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final photos = controller.photos.take(_limit).toList(growable: false);
    final loading = controller.albumLoading && photos.isEmpty;
    final queued =
        photos.isNotEmpty &&
        photos.every(
          (photo) => controller.taskFor(photo.id)?.isActive ?? false,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHead(
          title: '相机照片',
          trailing: _RecentSyncButton(
            busy: queued,
            onPressed: photos.isEmpty || queued
                ? null
                : () => _sync(context, photos),
          ),
        ),
        if (loading)
          const _RecentSkeleton()
        else if (photos.isEmpty)
          _RecentEmpty(
            message: controller.albumError ?? '相机里还没有照片',
            onRetry: controller.albumError == null
                ? null
                : () => controller.refreshAlbum(),
          )
        else
          _RecentGrid(controller: controller, photos: photos),
      ],
    );
  }

  Future<void> _sync(BuildContext context, List<AlbumPhoto> photos) async {
    final error = controller.enqueueDownloads(photos);
    if (!context.mounted) return;
    if (error != null) {
      await showAppDialog(
        context,
        title: '无法开始同步',
        message: error,
        icon: Icons.error_outline_rounded,
        tone: AppColors.red,
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DownloadPage(controller: controller),
      ),
    );
  }
}

class _RecentSyncButton extends StatelessWidget {
  const _RecentSyncButton({required this.busy, this.onPressed});

  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final color = busy || onPressed != null
        ? AppColors.accent
        : AppColors.faint;
    return TextButton(
      key: const ValueKey('recent-sync'),
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: color,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            SizedBox(
              width: 13,
              height: 13,
              child: CircularProgressIndicator(
                strokeWidth: 1.6,
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            )
          else
            Icon(Icons.sync_rounded, size: 16, color: color),
          const SizedBox(width: 4),
          Text(busy ? '同步中…' : '一键同步'),
        ],
      ),
    );
  }
}

class _RecentGrid extends StatelessWidget {
  const _RecentGrid({required this.controller, required this.photos});

  final CameraController controller;
  final List<AlbumPhoto> photos;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      key: const ValueKey('recent-grid'),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: photos.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemBuilder: (context, index) {
        final photo = photos[index];
        return _RecentPhotoTile(
          key: ValueKey('recent-photo-$index'),
          photo: photo,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  PhotoPreviewPage(photo: photo, controller: controller),
            ),
          ),
        );
      },
    );
  }
}

class _RecentSkeleton extends StatelessWidget {
  const _RecentSkeleton();

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      itemCount: _RecentShots._limit,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemBuilder: (context, index) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}

class _RecentPhotoTile extends StatelessWidget {
  const _RecentPhotoTile({super.key, required this.photo, required this.onTap});

  final AlbumPhoto photo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = photo.preview;
    return Semantics(
      button: true,
      label: '照片 ${photo.filename}，点按预览',
      child: GestureDetector(
        onTap: onTap,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: preview == null
              ? const _RecentThumbPlaceholder()
              : Image(
                  image: thumbImageFor(
                    id: photo.id,
                    profile: preview.profile,
                    url: preview.url,
                  ),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.low,
                  loadingBuilder: (context, child, progress) {
                    if (progress == null) return child;
                    return const _RecentThumbPlaceholder();
                  },
                  errorBuilder: (context, error, stackTrace) =>
                      const _RecentThumbPlaceholder(),
                ),
        ),
      ),
    );
  }
}

class _RecentThumbPlaceholder extends StatelessWidget {
  const _RecentThumbPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.surfaceAlt,
      child: Center(
        child: Icon(Icons.image_outlined, size: 20, color: AppColors.chevron),
      ),
    );
  }
}

class _RecentEmpty extends StatelessWidget {
  const _RecentEmpty({required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.muted,
            ),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 4),
            TextButton(
              key: const ValueKey('recent-retry'),
              onPressed: onRetry,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accent,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: const Text('重新读取'),
            ),
          ],
        ],
      ),
    );
  }
}

class _DeviceStatePill extends StatelessWidget {
  const _DeviceStatePill({required this.phase});

  final ConnectionPhase phase;

  @override
  Widget build(BuildContext context) {
    return switch (phase) {
      ConnectionPhase.idle => const StatusPill(
        text: '未连接',
        tone: PillTone.neutral,
      ),
      ConnectionPhase.connecting => const StatusPill(
        text: '连接中',
        tone: PillTone.pending,
      ),
      ConnectionPhase.connected => const StatusPill(
        text: '在线',
        tone: PillTone.online,
      ),
      ConnectionPhase.error => const StatusPill(
        text: '连接失败',
        tone: PillTone.error,
      ),
    };
  }
}
