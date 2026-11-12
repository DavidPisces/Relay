import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../app/app_icons.dart';
import '../../app/app_theme.dart';
import '../../core/pairing/pairing_models.dart';
import '../../core/images/thumb_image.dart';
import '../../state/album_photo.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../album/download_flow.dart';
import '../device/device_switcher_sheet.dart';
import '../pair/pair_sheet.dart';

class ConnectPage extends StatelessWidget {
  const ConnectPage({super.key, required this.controller, this.onBrowseAll});

  final CameraController controller;

  /// Switches to the album tab; the workbench only previews recent shots.
  final VoidCallback? onBrowseAll;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.connectViewChanges,
      builder: (context, _) {
        final hasCamera = controller.hasCameras;
        final connected = controller.isConnected;
        final photos = controller.photos.take(6).toList(growable: false);
        final showImport = connected && photos.isNotEmpty;
        return Stack(
          children: [
            ListView(
              padding: EdgeInsets.fromLTRB(
                22,
                AppSizes.contentTopInset(context) + 16,
                22,
                AppSizes.bottomNavInset(context) + (showImport ? 104 : 20),
              ),
              children: [
                if (hasCamera) _DeviceSection(controller: controller),
                if (!connected) ...[
                  SizedBox(height: hasCamera ? 20 : 0),
                  _ConnectionPanel(controller: controller),
                ],
                if (connected) ...[
                  const SizedBox(height: 24),
                  _CameraWorkbench(
                    controller: controller,
                    onBrowseAll: onBrowseAll,
                  ),
                ],
                if (!hasCamera) ...[
                  const SizedBox(height: 24),
                  _PairingGuide(controller: controller),
                ],
              ],
            ),
            if (showImport)
              Positioned(
                left: 22,
                right: 22,
                bottom: AppSizes.bottomNavInset(context) + 8,
                child: _StickyImportBar(controller: controller, photos: photos),
              ),
          ],
        );
      },
    );
  }
}

/// Saved-camera summary: identity, status and the joined Wi-Fi network.
class _DeviceSection extends StatelessWidget {
  const _DeviceSection({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final camera = controller.activeCamera;
    if (camera == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _DeviceCaption(controller: controller),
        _DeviceCard(controller: controller, camera: camera),
      ],
    );
  }
}

class _DeviceCaption extends StatelessWidget {
  const _DeviceCaption({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          const Text(
            '当前设备',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: AppColors.muted,
            ),
          ),
          const Spacer(),
          AppTextButton(
            key: const ValueKey('device-list'),
            label: '切换设备',
            color: AppColors.accent,
            flat: true,
            height: 28,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            onPressed: () => showDeviceSwitcher(context, controller),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '切换设备',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
                SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 14),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({required this.controller, required this.camera});

  final CameraController controller;
  final PairedCamera camera;

  (String, Color, String?) _status() {
    final pairing = controller.pairingPhase;
    if (controller.connectionLost ||
        pairing == PairingPhase.error ||
        controller.phase == ConnectionPhase.error) {
      return ('连接已断开', AppColors.red, null);
    }
    if (controller.phase == ConnectionPhase.connecting || pairing.isBusy) {
      return (controller.pairingMessage ?? '正在连接…', AppColors.accent, null);
    }
    if (controller.isConnected) {
      return ('已连接', AppColors.green, '可以浏览照片');
    }
    return ('已保存', const Color(0xFFD99A28), '尚未连接');
  }

  Future<void> _copySsid(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: camera.ssid));
    if (!context.mounted) return;
    showAppSnack(context, 'Wi-Fi 名称已复制');
  }

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor, statusSuffix) = _status();
    return GlassContainer.card(
      surfaceStyle: GlassSurfaceStyle.solid,
      color: AppColors.surface,
      shape: const LiquidRoundedSuperellipse(borderRadius: 22),
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(17),
                ),
                child: const Center(
                  child: CameraGlyph(size: 33, color: AppColors.ink),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      camera.displayName,
                      key: const ValueKey('connect-camera-title'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.5,
                        height: 1.15,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: statusColor.withValues(alpha: 0.16),
                                spreadRadius: 4,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: statusLabel,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: statusColor,
                                  ),
                                ),
                                if (statusSuffix != null)
                                  TextSpan(
                                    text: ' · $statusSuffix',
                                    style: const TextStyle(
                                      color: Color(0xFF737B85),
                                    ),
                                  ),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, height: 1.25),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              GestureDetector(
                key: const ValueKey('device-more'),
                behavior: HitTestBehavior.opaque,
                onTap: () => _showDeviceActions(context, controller, camera),
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(
                    Icons.more_horiz_rounded,
                    size: 23,
                    color: Color(0xFF8D939B),
                  ),
                ),
              ),
            ],
          ),
          Container(
            margin: const EdgeInsets.only(top: 11),
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Color(0xFFE6E8EB))),
            ),
            child: Row(
              children: [
                const Text(
                  '相机 Wi-Fi',
                  style: TextStyle(fontSize: 13, color: AppColors.muted),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    camera.ssid,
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
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _copySsid(context),
                  child: const Padding(
                    padding: EdgeInsets.fromLTRB(10, 6, 4, 6),
                    child: Text(
                      '复制',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum _DeviceAction { switchDevice, reconnect, repair, disconnect, forget }

Future<void> _showDeviceActions(
  BuildContext context,
  CameraController controller,
  PairedCamera camera,
) async {
  final action = await showAppSheet<_DeviceAction>(
    context,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '设备操作',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 4),
        _DeviceActionRow(
          label: '切换设备',
          onTap: () => Navigator.of(context).pop(_DeviceAction.switchDevice),
        ),
        _DeviceActionRow(
          label: '重新连接',
          onTap: () => Navigator.of(context).pop(_DeviceAction.reconnect),
        ),
        _DeviceActionRow(
          label: '重新配对',
          onTap: () => Navigator.of(context).pop(_DeviceAction.repair),
        ),
        _DeviceActionRow(
          label: '断开连接',
          onTap: () => Navigator.of(context).pop(_DeviceAction.disconnect),
        ),
        _DeviceActionRow(
          label: '忘记此设备',
          destructive: true,
          onTap: () => Navigator.of(context).pop(_DeviceAction.forget),
        ),
        const SizedBox(height: 14),
        const Text(
          '断开连接不会删除设备；忘记设备后需要重新添加。',
          style: TextStyle(fontSize: 12, height: 1.6, color: AppColors.muted),
        ),
      ],
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case _DeviceAction.switchDevice:
      await showDeviceSwitcher(context, controller);
    case _DeviceAction.reconnect:
      await controller.connectCamera();
    case _DeviceAction.repair:
      await _openPairing(context, controller, existing: camera);
    case _DeviceAction.disconnect:
      final confirmed = await showAppConfirmDialog(
        context,
        title: '断开连接？',
        message: '断开后仍会保留这台设备，下次可以重新连接。',
        confirmLabel: '断开',
        icon: Icons.link_off_rounded,
      );
      if (confirmed) controller.disconnect();
    case _DeviceAction.forget:
      await _forgetCamera(context, controller, camera);
  }
}

class _DeviceActionRow extends StatelessWidget {
  const _DeviceActionRow({
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 4),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppColors.line)),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: destructive ? AppColors.red : AppColors.ink,
          ),
        ),
      ),
    );
  }
}

class _ConnectionPanel extends StatelessWidget {
  const _ConnectionPanel({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final connected = controller.isConnected;
    final busy =
        controller.phase == ConnectionPhase.connecting ||
        controller.pairingPhase.isBusy;
    final lost = controller.connectionLost;
    final hasCamera = controller.hasCameras;
    final name = controller.deviceDisplayName;

    final String title;
    final String message;
    final String label;
    final VoidCallback? onPressed;
    if (busy) {
      title = '正在连接相机';
      message = '请保持相机处于 Wi-Fi 发送模式。';
      label = '正在连接…';
      onPressed = null;
    } else if (connected) {
      title = '相机已连接';
      message = '手机与 $name 的 Wi-Fi 已连接，可以浏览并导入照片。';
      label = '断开连接';
      onPressed = controller.disconnect;
    } else if (lost) {
      title = '连接已断开';
      message = '请确认相机仍处于发送模式，然后重新连接。';
      label = '重新连接';
      onPressed = () => controller.connectCamera();
    } else if (hasCamera) {
      title = '连接相机';
      message = '连接相机 Wi-Fi 后即可浏览照片。';
      label = '连接 $name';
      onPressed = () => controller.connectCamera();
    } else {
      title = '添加相机';
      message = '添加相机后即可浏览照片。';
      label = '添加相机';
      onPressed = () => _openPairing(context, controller);
    }

    return GlassContainer.card(
      surfaceStyle: GlassSurfaceStyle.solid,
      color: AppColors.surface,
      shape: const LiquidRoundedSuperellipse(borderRadius: 22),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      child: Column(
        children: [
          _ConnectionVisual(connected: connected),
          const SizedBox(height: 8),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              height: 1.3,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 7),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 280),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12,
                height: 1.65,
                color: AppColors.muted,
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: _ConnectionButton(
              key: const ValueKey('connect-primary'),
              label: label,
              busy: busy,
              connected: connected,
              onPressed: onPressed,
            ),
          ),
          const SizedBox(height: 5),
          Semantics(
            button: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _showConnectionHelp(context),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Text(
                  '连接遇到问题？查看帮助',
                  style: TextStyle(fontSize: 12, color: Color(0xFF9298A1)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ConnectionVisual extends StatelessWidget {
  const _ConnectionVisual({required this.connected});

  final bool connected;

  @override
  Widget build(BuildContext context) {
    final tint = connected ? AppColors.green : const Color(0xFF333942);
    return SizedBox(
      height: 64,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.photo_camera_outlined, size: 36, color: tint),
          const SizedBox(width: 18),
          SizedBox(
            width: 40,
            height: 24,
            child: CustomPaint(
              painter: _DashedLinkPainter(color: const Color(0xFFAEB5BF)),
            ),
          ),
          const SizedBox(width: 18),
          Icon(Icons.smartphone_outlined, size: 36, color: tint),
        ],
      ),
    );
  }
}

class _DashedLinkPainter extends CustomPainter {
  const _DashedLinkPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    final y = size.height / 2;
    final lineEnd = size.width - 9;
    var x = 0.0;
    while (x < lineEnd) {
      final end = (x + 3).clamp(0.0, lineEnd);
      canvas.drawLine(Offset(x, y), Offset(end, y), paint);
      x += 8;
    }
    final tip = Offset(size.width - 1, y);
    canvas.drawLine(tip, Offset(size.width - 9, y - 6), paint);
    canvas.drawLine(tip, Offset(size.width - 9, y + 6), paint);
  }

  @override
  bool shouldRepaint(covariant _DashedLinkPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _ConnectionButton extends StatelessWidget {
  const _ConnectionButton({
    super.key,
    required this.label,
    required this.busy,
    required this.connected,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final bool connected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final fill = connected ? const Color(0xFFDDF5E9) : AppColors.accent;
    final foreground = connected ? const Color(0xFF13764B) : Colors.white;
    final enabled = onPressed != null && !busy;

    return GlassButton.custom(
      height: 55,
      enabled: enabled,
      onTap: enabled ? onPressed! : () {},
      label: label,
      shape: const LiquidRoundedSuperellipse(borderRadius: 17),
      settings: LiquidGlassSettings(thickness: 0, blur: 0, glassColor: fill),
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation<Color>(foreground),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showConnectionHelp(BuildContext context) {
  return showAppSheet<void>(
    context,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '连接帮助',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '按下面三步检查相机与手机的连接。',
          style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.muted),
        ),
        const SizedBox(height: 14),
        const _PairingStep(index: 1, text: '在相机菜单中开启 Wi-Fi / 智能手机连接功能。'),
        const SizedBox(height: 8),
        const _PairingStep(
          index: 2,
          text: '在手机的 Wi-Fi 设置里选择相机的 DIRECT-XXXX 网络。',
        ),
        const SizedBox(height: 8),
        const _PairingStep(index: 3, text: '回到 App 后再次点击连接；仍失败就检查系统权限或重启相机。'),
        const SizedBox(height: 16),
        PrimaryButton(
          label: '我知道了',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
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
                      AppTextButton(
                        key: const ValueKey('pairing-cancel'),
                        label: '取消',
                        color: AppColors.muted,
                        fontWeight: FontWeight.w400,
                        height: 30,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        onPressed: controller.cancelPairing,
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

class _CameraWorkbench extends StatelessWidget {
  const _CameraWorkbench({required this.controller, this.onBrowseAll});

  static const int _limit = 6;

  final CameraController controller;
  final VoidCallback? onBrowseAll;

  @override
  Widget build(BuildContext context) {
    final photos = controller.photos.take(_limit).toList(growable: false);
    final loading = controller.albumLoading && photos.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHead(
          title: '最近拍摄',
          large: true,
          trailing: AppTextButton(
            key: const ValueKey('workbench-browse-all'),
            label: '查看全部',
            color: AppColors.accent,
            flat: true,
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onPressed: onBrowseAll,
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '查看全部',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                SizedBox(width: 2),
                Icon(Icons.chevron_right_rounded, size: 16),
              ],
            ),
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
        else ...[
          _RecentGrid(controller: controller, photos: photos),
        ],
      ],
    );
  }
}

/// Floating one-tap import CTA, anchored above the tab bar.
class _StickyImportBar extends StatelessWidget {
  const _StickyImportBar({required this.controller, required this.photos});

  final CameraController controller;
  final List<AlbumPhoto> photos;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 9, 9, 9),
      decoration: BoxDecoration(
        color: const Color(0xF7FFFFFF),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE9EBEF)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x14182238),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.accentSoft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.arrow_downward_rounded,
              size: 18,
              color: AppColors.accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '导入最近 ${photos.length} 张',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  '自动保存到手机相册',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 38,
            child: GlassButton.custom(
              key: const ValueKey('workbench-import'),
              height: 38,
              label: '一键导入',
              shape: const LiquidRoundedSuperellipse(borderRadius: 11),
              settings: const LiquidGlassSettings(
                thickness: 0,
                blur: 0,
                glassColor: AppColors.accent,
              ),
              onTap: () => startPhotoDownloadFlow(
                context,
                controller,
                photos,
                import: true,
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 13),
                child: Text(
                  '一键导入',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Lightweight photo preview sheet with a shortcut to the one-tap import.
Future<bool?> _showPhotoPreview(
  BuildContext context,
  List<AlbumPhoto> photos,
  int index,
) {
  final photo = photos[index];
  final preview = photo.preview;
  return showAppSheet<bool>(
    context,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '最近拍摄 · ${index + 1}/${photos.length}',
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: ColoredBox(
            color: const Color(0xFFF4F4F4),
            child: SizedBox(
              height: 260,
              width: double.infinity,
              child: preview == null
                  ? const _RecentThumbPlaceholder()
                  : Image.network(
                      preview.url,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const _RecentThumbPlaceholder(),
                    ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            const Text(
              '相机原片',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const Spacer(),
            AppTextButton(
              label: '导入最近 ${photos.length} 张',
              color: AppColors.accent,
              flat: true,
              height: 30,
              onPressed: () => Navigator.of(context).pop(true),
            ),
          ],
        ),
      ],
    ),
  );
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
          onTap: () async {
            final import = await _showPhotoPreview(context, photos, index);
            if (import == true && context.mounted) {
              await startPhotoDownloadFlow(
                context,
                controller,
                photos,
                import: true,
              );
            }
          },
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
      itemCount: 6,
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
          borderRadius: BorderRadius.circular(14),
          child: Stack(
            fit: StackFit.expand,
            children: [
              const _RecentThumbPlaceholder(),
              if (preview != null)
                Image(
                  image: thumbImageFor(
                    id: photo.id,
                    profile: preview.profile,
                    url: preview.url,
                  ),
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.low,
                  errorBuilder: (context, error, stackTrace) =>
                      const SizedBox.shrink(),
                ),
            ],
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
      color: Color(0xFFEDEFF3),
      child: Center(
        child: Icon(Icons.image_outlined, size: 20, color: Color(0xFFB8BEC7)),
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
            AppTextButton(
              key: const ValueKey('recent-retry'),
              label: '重新读取',
              onPressed: onRetry,
            ),
          ],
        ],
      ),
    );
  }
}
