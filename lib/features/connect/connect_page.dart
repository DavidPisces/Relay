import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_icons.dart';
import '../../app/app_theme.dart';
import '../../core/pairing/pairing_models.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../device/device_switcher_sheet.dart';
import '../pair/pair_sheet.dart';
import 'poster_page.dart';

/// The connect tab.
///
/// Once a camera is connected and its album has landed the tab becomes a
/// poster page: one photo at two thirds of the window, the newest frames as a
/// strip underneath. Everything before that point keeps the plain connection
/// copy, because there is no picture to lead with yet.
class ConnectPage extends StatelessWidget {
  const ConnectPage({super.key, required this.controller, this.onBrowseAll});

  final CameraController controller;

  /// Switches to the album tab; the poster only previews recent shots.
  final VoidCallback? onBrowseAll;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller.connectViewChanges,
      builder: (context, _) {
        if (controller.isConnected) {
          if (controller.photos.isEmpty) {
            return _AlbumLanding(controller: controller);
          }
          return PosterPage(controller: controller, onBrowseAll: onBrowseAll);
        }
        final hasCamera = controller.hasCameras;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            AppSizes.pageHorizontalPadding,
            AppSizes.contentTopInset(context) + 16,
            AppSizes.pageHorizontalPadding,
            AppSizes.bottomNavInset(context) + 20,
          ),
          children: [
            _ConnectionPanel(controller: controller),
            if (!hasCamera) ...[
              const SizedBox(height: 24),
              _PairingGuide(controller: controller),
            ],
          ],
        );
      },
    );
  }
}

/// Connected, but the album has not landed yet: keep the old rhythm so the
/// page does not jump straight into a poster with nothing in it.
class _AlbumLanding extends StatelessWidget {
  const _AlbumLanding({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final error = controller.albumError;
    return ListView(
      key: const ValueKey('album-landing'),
      padding: EdgeInsets.fromLTRB(
        AppSizes.pageHorizontalPadding,
        AppSizes.contentTopInset(context) + 16,
        AppSizes.pageHorizontalPadding,
        AppSizes.bottomNavInset(context) + 20,
      ),
      children: [
        const AppSectionHead(
          title: '最近拍摄',
          large: true,
          padding: EdgeInsets.fromLTRB(0, 4, 0, 12),
        ),
        if (controller.albumLoading)
          const _RecentLoading()
        else
          _RecentEmpty(
            message: error ?? '相机里还没有照片',
            onRetry: error == null ? null : controller.refreshAlbum,
          ),
      ],
    );
  }
}

enum _DeviceAction { switchDevice, reconnect, repair, disconnect, forget }

/// Opens the device sheet: switch camera, reconnect, re-pair, disconnect,
/// forget, and copy the camera Wi-Fi name.
Future<void> showDeviceActions(
  BuildContext context,
  CameraController controller,
  PairedCamera camera,
) async {
  final connected = controller.isConnected;
  final busy = controller.isConnecting || controller.isPairing;
  final action = await showAppSheet<_DeviceAction>(
    context,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: AppColors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: CameraGlyph(
                  size: 22,
                  color: AppColors.accent,
                  variant: CameraGlyphVariant.compact,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '设备操作',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 1.1,
                      height: 1.2,
                      color: AppColors.faint,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    camera.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    connected ? '已连接 · ${camera.ssid}' : camera.ssid,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.35,
                      color: AppColors.faint,
                    ),
                  ),
                ],
              ),
            ),
            // The card used to carry the only copy entry for the camera Wi-Fi
            // name; keep it reachable from the sheet that replaced the card.
            GestureDetector(
              key: const ValueKey('device-copy-ssid'),
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: camera.ssid));
                if (!context.mounted) return;
                showAppSnack(context, 'Wi-Fi 名称已复制');
              },
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Icon(
                  Icons.copy_rounded,
                  size: 18,
                  color: AppColors.faint,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Primary action: one obvious next step, tinted like the app's
        // primary surfaces instead of competing with four equal rows.
        _DeviceActionCard(
          background: AppColors.accentSoft.withValues(alpha: 0.55),
          border: AppColors.accent.withValues(alpha: 0.16),
          children: [
            _DeviceActionRow(
              key: const ValueKey('device-action-switch'),
              icon: Icons.swap_horiz_rounded,
              label: '切换设备',
              subtitle: controller.cameraCount > 1
                  ? '在已添加的 ${controller.cameraCount} 台相机之间切换'
                  : '管理设备列表或添加新相机',
              emphasized: true,
              showChevron: true,
              onTap: () =>
                  Navigator.of(context).pop(_DeviceAction.switchDevice),
            ),
          ],
        ),
        const SizedBox(height: 10),
        _DeviceActionCard(
          children: [
            _DeviceActionRow(
              key: const ValueKey('device-action-connection'),
              icon: connected ? Icons.link_off_rounded : Icons.wifi_rounded,
              label: busy
                  ? '正在连接…'
                  : connected
                  ? '断开连接'
                  : '连接相机',
              subtitle: busy
                  ? '请保持相机处于 Wi-Fi 发送模式'
                  : connected
                  ? '保留设备记录，下次可以直接连接'
                  : '加入相机 Wi-Fi 并重新连接',
              onTap: busy
                  ? null
                  : () => Navigator.of(context).pop(
                      connected
                          ? _DeviceAction.disconnect
                          : _DeviceAction.reconnect,
                    ),
            ),
            const Divider(
              height: 1,
              thickness: 1,
              indent: 60,
              color: AppColors.line,
            ),
            _DeviceActionRow(
              key: const ValueKey('device-action-repair'),
              icon: Icons.settings_ethernet_rounded,
              label: '重新配对',
              subtitle: '更新相机 Wi-Fi 名称或密码',
              onTap: () => Navigator.of(context).pop(_DeviceAction.repair),
            ),
          ],
        ),
        const SizedBox(height: 10),
        // Destructive action is isolated by both position and colour, so it
        // never reads as just another management row.
        _DeviceActionCard(
          background: AppColors.redSoft,
          border: AppColors.red.withValues(alpha: 0.16),
          children: [
            _DeviceActionRow(
              key: const ValueKey('device-action-forget'),
              icon: Icons.delete_outline_rounded,
              label: '忘记此设备',
              subtitle: '删除设备记录和保存的 Wi-Fi 密码',
              destructive: true,
              onTap: () => Navigator.of(context).pop(_DeviceAction.forget),
            ),
          ],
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

class _DeviceActionCard extends StatelessWidget {
  const _DeviceActionCard({
    required this.children,
    this.background,
    this.border,
  });

  final List<Widget> children;
  final Color? background;
  final Color? border;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: background ?? Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border ?? AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _DeviceActionRow extends StatelessWidget {
  const _DeviceActionRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.destructive = false,
    this.emphasized = false,
    this.showChevron = false,
  });

  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback? onTap;
  final bool destructive;
  final bool emphasized;
  final bool showChevron;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final tone = destructive
        ? AppColors.red
        : emphasized
        ? AppColors.accent
        : AppColors.body;
    final labelColor = enabled
        ? (destructive ? AppColors.red : AppColors.ink)
        : AppColors.disabledFg;
    final subtitleColor = enabled
        ? (destructive
              ? AppColors.red.withValues(alpha: 0.72)
              : AppColors.faint)
        : AppColors.disabledFg;
    final iconBackground = destructive
        ? Colors.white.withValues(alpha: 0.7)
        : emphasized
        ? Colors.white.withValues(alpha: 0.75)
        : AppColors.surface;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: Colors.transparent,
        highlightColor: enabled
            ? AppColors.accent.withValues(alpha: 0.035)
            : Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: iconBackground,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  icon,
                  size: 19,
                  color: enabled ? tone : AppColors.disabledFg,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                        height: 1.25,
                        color: labelColor,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.35,
                          color: subtitleColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (showChevron)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: enabled ? tone : AppColors.disabledFg,
                ),
            ],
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

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.line),
      ),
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
    final enabled = onPressed != null && !busy;
    final fill = !enabled
        ? AppColors.disabledBg
        : (connected ? const Color(0xFFDDF5E9) : AppColors.accent);
    final foreground = !enabled
        ? AppColors.disabledFg
        : (connected ? const Color(0xFF13764B) : Colors.white);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: Material(
        color: fill,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          splashColor: Colors.white.withValues(alpha: 0.16),
          highlightColor: Colors.white.withValues(alpha: 0.08),
          child: SizedBox(
            height: 55,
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
          ),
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


class _RecentLoading extends StatelessWidget {
  const _RecentLoading();

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('recent-syncing'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          liveRegion: true,
          label: '正在同步最近拍摄',
          excludeSemantics: true,
          child: const Row(
            children: [
              Icon(Icons.sync_rounded, size: 16, color: AppColors.accent),
              SizedBox(width: 7),
              Expanded(
                child: Text(
                  '正在同步最近拍摄…',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const _RecentSkeleton(),
      ],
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
