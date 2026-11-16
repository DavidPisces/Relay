import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_glyphs.dart';
import '../../app/app_icons.dart';
import '../../app/app_theme.dart';
import '../../app/motion.dart';
import '../../core/app_config.dart';
import '../../state/app_settings.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/motion_widgets.dart';
import '../device/device_switcher_sheet.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller, this.scrollOffset});

  final CameraController controller;
  final ValueNotifier<double>? scrollOffset;

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: ListenableBuilder(
        listenable: controller.settingsViewChanges,
        builder: (context, _) {
          final settings = controller.settings;
          final addressSubtitle = controller.hasPendingAddressChange
              ? '${controller.ddUrl}\n下次连接生效'
              : controller.ddUrl;

          return ListView(
            padding: AppSizes.pagePadding.copyWith(
              // Settings sits closer to the header: the first section head
              // already carries its own top padding.
              top:
                  AppSizes.contentTopInset(context) +
                  AppSizes.settingsContentTopGap,
              // The translucent tab bar overlays the page.
              bottom: AppSizes.bottomNavInset(context) + 18,
            ),
            children: [
              const AppSectionHead(title: '传输质量'),
              // One sliding thumb instead of three radio rows (§3.8); the
              // chosen option's description crossfades underneath.
              AppSegmented<TransferQuality>(
                key: const ValueKey('settings-quality'),
                values: TransferQuality.values,
                selected: settings.quality,
                labelOf: (quality) => quality.label,
                keyOf: (quality) => ValueKey('quality-${quality.name}'),
                onChanged: controller.setQuality,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
                child: SwapText(
                  settings.quality.description,
                  textKey: const ValueKey('settings-quality-description'),
                  maxLines: 2,
                  style: AppText.secondary,
                ),
              ),
              const AppSectionHead(title: '下载'),
              AppCard(
                children: [
                  SettingRow(
                    title: '并行下载数',
                    subtitle: '同时下载的照片数量，每张照片使用独立线程',
                    trailing: _CountStepper(
                      value: settings.parallelDownloads,
                      min: AppSettings.minParallelDownloads,
                      max: AppSettings.maxParallelDownloads,
                      minusKey: 'parallel-minus',
                      plusKey: 'parallel-plus',
                      semanticLabel: '并行下载数',
                      onChanged: controller.setParallelDownloads,
                    ),
                  ),
                  SettingRow(
                    key: const ValueKey('settings-recent-limit'),
                    title: '最近拍摄张数',
                    subtitle: '首页轮播和「导入最近」使用的照片数量',
                    trailing: _CountStepper(
                      value: settings.recentPhotoLimit,
                      min: AppSettings.minRecentPhotoLimit,
                      max: AppSettings.maxRecentPhotoLimit,
                      minusKey: 'recent-limit-minus',
                      plusKey: 'recent-limit-plus',
                      semanticLabel: '最近拍摄张数',
                      onChanged: controller.setRecentPhotoLimit,
                    ),
                  ),
                ],
              ),
              const AppSectionHead(title: '相机设备'),
              AppCard(
                children: [
                  // The connect page owns the live device workspace. Settings
                  // keeps one entry into the same management sheet instead of
                  // repeating the device details and per-device actions.
                  SettingRow(
                    key: const ValueKey('settings-device-manager'),
                    title: '设备管理',
                    subtitle: controller.hasCameras
                        ? '已添加 ${controller.cameraCount} 台 · 切换、添加或管理相机'
                        : '添加相机会记住它的 Wi-Fi 和密码',
                    trailing: const Chevron(size: 18),
                    onTap: () => showDeviceSwitcher(context, controller),
                  ),
                ],
              ),
              const AppSectionHead(title: '连接'),
              AppCard(
                children: [
                  SettingRow(
                    title: '相机地址',
                    subtitle: addressSubtitle,
                    trailing: const Chevron(size: 20),
                    onTap: () => _editAddress(context, controller),
                  ),
                ],
              ),
              const AppSectionHead(title: '外观'),
              AppCard(
                children: [
                  SettingRow(
                    title: '显示底栏名称',
                    subtitle: '关闭后底部导航只显示图标',
                    trailing: AppSwitch(
                      key: const ValueKey('show-tab-labels'),
                      value: settings.showTabLabels,
                      onChanged: controller.setShowTabLabels,
                      semanticLabel: '显示底栏名称',
                    ),
                  ),
                ],
              ),
              const AppSectionHead(title: '应用信息'),
              AppCard(
                children: [
                  const InfoRow(label: '版本', value: AppConfig.version),
                  InfoRow(
                    label: '关于我们',
                    valueWidget: const Chevron(size: 18),
                    onTap: () => _showAbout(context),
                  ),
                ],
              ),
              const SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    final notifier = scrollOffset;
    if (notifier != null && notification.depth == 0) {
      final pixels = notification.metrics.pixels;
      notifier.value = pixels < 0 ? 0 : pixels;
    }
    return false;
  }

  Future<void> _editAddress(
    BuildContext context,
    CameraController controller,
  ) async {
    final result = await showAppSheet<String>(
      context,
      child: _AddressSheet(initialValue: controller.ddUrl),
    );
    if (result == null) return;
    controller.setDdUrl(result);
    if (!context.mounted) return;
    showAppSnack(
      context,
      controller.hasPendingAddressChange ? '已保存，将在下次连接时生效' : '相机地址已更新',
    );
  }

  void _showAbout(BuildContext context) {
    showAppSheet<void>(context, child: const _AboutSheet());
  }
}

class _CountStepper extends StatelessWidget {
  const _CountStepper({
    required this.value,
    required this.min,
    required this.max,
    required this.minusKey,
    required this.plusKey,
    required this.semanticLabel,
    required this.onChanged,
  });

  final int value;
  final int min;
  final int max;
  final String minusKey;
  final String plusKey;
  final String semanticLabel;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      value: '$value',
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppColors.raised2,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StepButton(
              key: ValueKey(minusKey),
              icon: AppGlyph.minus,
              tooltip: '减少$semanticLabel',
              onPressed: value > min ? () => onChanged(value - 1) : null,
            ),
            SizedBox(
              width: 28,
              child: Center(
                child: RollingCount(
                  value: value,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    height: 1.2,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ),
            _StepButton(
              key: ValueKey(plusKey),
              icon: AppGlyph.plus,
              tooltip: '增加$semanticLabel',
              onPressed: value < max ? () => onChanged(value + 1) : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final AppGlyph icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      excludeSemantics: true,
      onTap: onPressed,
      child: Tooltip(
        message: tooltip,
        excludeFromSemantics: true,
        child: Pressable(
          scale: 0.88,
          onTap: enabled
              ? () {
                  HapticFeedback.selectionClick();
                  onPressed!();
                }
              : null,
          child: AnimatedOpacity(
            opacity: enabled ? 1 : 0.3,
            duration: Motion.of(context, Motion.fast),
            child: SizedBox.square(
              dimension: 32,
              child: GlyphIcon(icon, size: 18, color: AppColors.ink),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddressSheet extends StatefulWidget {
  const _AddressSheet({required this.initialValue});

  final String initialValue;

  @override
  State<_AddressSheet> createState() => _AddressSheetState();
}

class _AddressSheetState extends State<_AddressSheet> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialValue,
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    final error = CameraController.validateDdUrl(value);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(value);
  }

  void _restoreDefault() {
    _controller.text = AppConfig.defaultDdUrl;
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          '相机地址',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            height: 1.3,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          '填写相机的 DmsDesc.xml 地址。修改后在下次连接时生效。',
          style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.ink3),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey('camera-address-field'),
          controller: _controller,
          keyboardType: TextInputType.url,
          textInputAction: TextInputAction.done,
          style: const TextStyle(fontSize: 13, color: AppColors.ink),
          decoration: const InputDecoration(hintText: AppConfig.defaultDdUrl),
          onSubmitted: (_) => _save(),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(
            _error!,
            style: const TextStyle(
              fontSize: 11,
              height: 1.4,
              color: AppColors.danger,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            AppTextButton(
              label: '恢复默认',
              color: AppColors.ink3,
              fontSize: 13,
              fontWeight: FontWeight.w400,
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: _restoreDefault,
            ),
            const Spacer(),
            SizedBox(
              width: 132,
              child: PrimaryButton(label: '保存', onPressed: _save),
            ),
          ],
        ),
      ],
    );
  }
}

class _AboutSheet extends StatelessWidget {
  const _AboutSheet();

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: const BoxDecoration(
              color: AppColors.raised,
              shape: BoxShape.circle,
            ),
            child: const Center(
              child: CameraGlyph(
                size: 34,
                variant: CameraGlyphVariant.compact,
                strokeWidth: 1.7,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          AppConfig.appName,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            height: 1.3,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          '版本 ${AppConfig.version}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.ink3),
        ),
        const SizedBox(height: 16),
        const Text(
          '通过 Wi-Fi 直连 Sony 相机，浏览相机相册，并把照片保存到系统相册。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, height: 1.65, color: AppColors.ink3),
        ),
        const SizedBox(height: 16),
        AppCard(
          children: [
            const InfoRow(label: '传输协议', value: 'DLNA ContentDirectory'),
            const InfoRow(label: '默认地址', value: '10.0.0.1:64321'),
            const InfoRow(label: '保存位置', value: '系统相册'),
          ],
        ),
        const SizedBox(height: 18),
        PrimaryButton(label: '好', onPressed: () => Navigator.of(context).pop()),
      ],
    );
  }
}
