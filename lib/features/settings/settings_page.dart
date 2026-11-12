import 'package:flutter/material.dart';

import '../../app/app_icons.dart';
import '../../app/app_theme.dart';
import '../../core/app_config.dart';
import '../../core/pairing/pairing_models.dart';
import '../../state/app_settings.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../device/device_switcher_sheet.dart';
import '../pair/pair_sheet.dart';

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
              AppCard(
                children: [
                  for (final quality in TransferQuality.values)
                    _QualityRow(
                      label: quality.label,
                      subtitle: quality.description,
                      selected: settings.quality == quality,
                      onTap: () => controller.setQuality(quality),
                    ),
                ],
              ),
              const AppSectionHead(title: '下载'),
              AppCard(
                children: [
                  SettingRow(
                    title: '并行下载数',
                    subtitle: '同时下载的照片数量，每张照片使用独立线程',
                    trailing: _ParallelStepper(
                      value: settings.parallelDownloads,
                      onChanged: controller.setParallelDownloads,
                    ),
                  ),
                ],
              ),
              const AppSectionHead(title: '外观'),
              AppCard(
                children: [
                  SettingRow(
                    title: '渐变磨砂标题栏',
                    subtitle: '相册与设置页的标题栏对后方内容做渐变模糊',
                    trailing: AppSwitch(
                      key: const ValueKey('glass-blur-switch'),
                      value: settings.glassBlurEnabled,
                      semanticLabel: '渐变磨砂标题栏',
                      onChanged: controller.setGlassBlurEnabled,
                    ),
                  ),
                ],
              ),
              if (settings.glassBlurEnabled) ...[
                // The parameter card sits directly under the switch card; give it
                // its own breathing room, the cards have no outer margin.
                const SizedBox(height: 12),
                AppCard(
                  children: [
                    _GlassParameter(
                      sliderKey: const ValueKey('glass-sigma-slider'),
                      label: '模糊强度',
                      valueLabel: '${settings.glassBlurSigma.round()} px',
                      value: settings.glassBlurSigma,
                      min: AppSettings.minGlassBlurSigma,
                      max: AppSettings.maxGlassBlurSigma,
                      divisions: 22,
                      onChanged: (value) =>
                          controller.setGlassBlurSigma(value, persist: false),
                      onChangeEnd: controller.persistSettings,
                    ),
                    _GlassParameter(
                      sliderKey: const ValueKey('glass-scrim-slider'),
                      label: '磨砂浓度',
                      valueLabel:
                          '${(settings.glassScrimOpacity * 100).round()}%',
                      value: settings.glassScrimOpacity,
                      min: AppSettings.minGlassScrimOpacity,
                      max: AppSettings.maxGlassScrimOpacity,
                      divisions: 17,
                      onChanged: (value) => controller.setGlassScrimOpacity(
                        value,
                        persist: false,
                      ),
                      onChangeEnd: controller.persistSettings,
                    ),
                    _GlassParameter(
                      sliderKey: const ValueKey('glass-fade-slider'),
                      label: '过渡带高度',
                      valueLabel: '${settings.glassFadeHeight.round()} dp',
                      value: settings.glassFadeHeight,
                      min: AppSettings.minGlassFadeHeight,
                      max: AppSettings.maxGlassFadeHeight,
                      divisions: 24,
                      onChanged: (value) =>
                          controller.setGlassFadeHeight(value, persist: false),
                      onChangeEnd: controller.persistSettings,
                    ),
                  ],
                ),
              ],
              const AppSectionHead(title: '相机设备'),
              AppCard(
                children: [
                  if (controller.activeCamera != null) ...[
                    InfoRow(
                      label: '当前设备',
                      value: controller.activeCamera!.displayName,
                    ),
                    InfoRow(
                      label: '相机 Wi-Fi',
                      value: controller.activeCamera!.ssid,
                    ),
                    InfoRow(
                      label: 'Wi-Fi 密码',
                      value:
                          !controller.isPasswordKnownFor(
                            controller.activeCamera!,
                          )
                          ? '读取中…'
                          : controller.hasSavedPasswordFor(
                              controller.activeCamera!,
                            )
                          ? '已保存'
                          : '未保存',
                      valueStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color:
                            controller.isPasswordKnownFor(
                                  controller.activeCamera!,
                                ) &&
                                !controller.hasSavedPasswordFor(
                                  controller.activeCamera!,
                                )
                            ? AppColors.red
                            : AppColors.ink,
                      ),
                    ),
                  ],
                  SettingRow(
                    title: '设备列表',
                    subtitle: controller.hasCameras
                        ? '已添加 ${controller.cameraCount} 台 · 点按切换当前设备'
                        : '还没有添加相机',
                    trailing: const Chevron(size: 18),
                    onTap: () => showDeviceSwitcher(context, controller),
                  ),
                  SettingRow(
                    title: '添加相机',
                    subtitle: '保存相机 Wi-Fi 名称和密码，连接时自动加入',
                    trailing: const Icon(
                      Icons.add_rounded,
                      size: 21,
                      color: AppColors.accent,
                    ),
                    onTap: () => _addCamera(context, controller),
                  ),
                  if (controller.nfcSupported)
                    SettingRow(
                      title: 'NFC 添加相机',
                      subtitle: '把手机靠近相机的 NFC 标记，自动读取 Wi-Fi 信息',
                      trailing: const Icon(
                        Icons.nfc_rounded,
                        size: 21,
                        color: AppColors.accent,
                      ),
                      onTap: () => _startNfcPairing(context, controller),
                    ),
                  if (controller.activeCamera != null)
                    SettingRow(
                      title: '重新配对当前设备',
                      subtitle: '更改相机 Wi-Fi 名称或密码',
                      trailing: const Chevron(size: 18),
                      onTap: () => _repairCamera(
                        context,
                        controller,
                        controller.activeCamera!,
                      ),
                    ),
                  if (controller.activeCamera != null)
                    SettingRow(
                      title: '忘记当前设备',
                      subtitle: '删除已保存的相机信息和 Wi-Fi 密码',
                      trailing: const Icon(
                        Icons.link_off_rounded,
                        size: 19,
                        color: AppColors.muted,
                      ),
                      onTap: () => _forgetCamera(
                        context,
                        controller,
                        controller.activeCamera!,
                      ),
                    ),
                  if (controller.isPairing)
                    InfoRow(
                      label: '连接状态',
                      value: controller.pairingMessage ?? '正在连接…',
                      valueStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.accent,
                      ),
                    ),
                  if (!controller.isPairing && controller.pairingError != null)
                    InfoRow(
                      label: '连接提示',
                      value: controller.pairingError!,
                      valueStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: AppColors.red,
                      ),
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

  Future<void> _addCamera(BuildContext context, CameraController controller) =>
      _saveCamera(context, controller);

  Future<void> _repairCamera(
    BuildContext context,
    CameraController controller,
    PairedCamera camera,
  ) => _saveCamera(context, controller, existing: camera);

  Future<void> _saveCamera(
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

class _QualityRow extends StatelessWidget {
  const _QualityRow({
    required this.label,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: selected,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          splashColor: AppColors.accent.withValues(alpha: 0.045),
          highlightColor: AppColors.accent.withValues(alpha: 0.03),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            height: 1.2,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: AppColors.faint,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  AppRadio(selected: selected),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ParallelStepper extends StatelessWidget {
  const _ParallelStepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '并行下载数',
      value: '$value',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: AppColors.surfaceAlt,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _StepButton(
              key: const ValueKey('parallel-minus'),
              icon: Icons.remove_rounded,
              tooltip: '减少并行下载数',
              onPressed: value > AppSettings.minParallelDownloads
                  ? () => onChanged(value - 1)
                  : null,
            ),
            SizedBox(
              width: 28,
              child: Text(
                '$value',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                  color: AppColors.ink,
                ),
              ),
            ),
            _StepButton(
              key: const ValueKey('parallel-plus'),
              icon: Icons.add_rounded,
              tooltip: '增加并行下载数',
              onPressed: value < AppSettings.maxParallelDownloads
                  ? () => onChanged(value + 1)
                  : null,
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

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: tooltip,
      child: Tooltip(
        message: tooltip,
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: 32,
              child: Icon(
                icon,
                size: 17,
                color: enabled ? AppColors.body : AppColors.disabledFg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One row of the glass-title-bar parameter card: a label, a live value and a
/// slider. Dragging only updates the in-memory settings, so the header previews
/// the change; the value is written to disk once the gesture ends.
class _GlassParameter extends StatelessWidget {
  const _GlassParameter({
    required this.sliderKey,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Key sliderKey;
  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    height: 1.2,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Text(
                valueLabel,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                  color: AppColors.accent,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Semantics(
            label: label,
            value: valueLabel,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                activeTrackColor: AppColors.accent,
                inactiveTrackColor: AppColors.lineStrong,
                thumbColor: AppColors.accent,
                overlayColor: AppColors.accent.withValues(alpha: 0.10),
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 8,
                  elevation: 1,
                ),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                trackShape: const RoundedRectSliderTrackShape(),
                showValueIndicator: ShowValueIndicator.never,
              ),
              child: Slider(
                key: sliderKey,
                value: value.clamp(min, max).toDouble(),
                min: min,
                max: max,
                divisions: divisions,
                onChanged: onChanged,
                onChangeEnd: (_) => onChangeEnd(),
              ),
            ),
          ),
        ],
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
          style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.faint),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _controller,
          autocorrect: false,
          enableSuggestions: false,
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
              color: AppColors.red,
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            TextButton(
              onPressed: _restoreDefault,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.muted,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 40),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 13),
              ),
              child: const Text('恢复默认'),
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
              color: AppColors.surface,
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
          style: TextStyle(fontSize: 12, height: 1.4, color: AppColors.faint),
        ),
        const SizedBox(height: 16),
        const Text(
          '通过 Wi-Fi 直连 Sony 相机，浏览相机相册，并把照片保存到系统相册。',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, height: 1.65, color: AppColors.muted),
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
