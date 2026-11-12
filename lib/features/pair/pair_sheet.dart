import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../core/pairing/pairing_models.dart';
import '../../core/pairing/pairing_parser.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';

/// Manual entry for adding a camera or updating an existing one.
///
/// The sheet only collects values; saving happens in the controller so the page
/// can show validation and progress after the sheet is dismissed.
///
/// [existing] switches the sheet to re-pair mode. A new camera requires the
/// Wi-Fi password because the credentials are remembered for later connections.
Future<CameraCredentials?> showCameraPairingSheet(
  BuildContext context,
  CameraController controller, {
  PairedCamera? existing,
}) {
  return showAppSheet<CameraCredentials>(
    context,
    child: _CameraPairingSheet(controller: controller, existing: existing),
  );
}

class _CameraPairingSheet extends StatefulWidget {
  const _CameraPairingSheet({required this.controller, this.existing});

  final CameraController controller;
  final PairedCamera? existing;

  @override
  State<_CameraPairingSheet> createState() => _CameraPairingSheetState();
}

class _CameraPairingSheetState extends State<_CameraPairingSheet> {
  late final TextEditingController _ssid = TextEditingController(
    // Never pre-fill from the current Wi-Fi: the phone may be on any network,
    // and only the user knows which camera this record belongs to.
    text: widget.existing?.ssid ?? '',
  );
  late final TextEditingController _password = TextEditingController();
  bool _obscure = true;
  String? _error;

  bool get _existingHasPassword =>
      widget.existing != null &&
      widget.controller.hasSavedPasswordFor(widget.existing!);

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing == null) return;
    unawaited(
      widget.controller.ensurePasswordKnownFor(existing).then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  void dispose() {
    _ssid.dispose();
    _password.dispose();
    super.dispose();
  }

  void _submit() {
    final error = PairingParser.validateSsid(_ssid.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final password = PairingParser.normalizePassword(_password.text);
    if (password.isEmpty && !_existingHasPassword) {
      setState(() => _error = '请输入相机 Wi-Fi 密码');
      return;
    }
    Navigator.of(context).pop(
      CameraCredentials(
        ssid: PairingParser.normalizeSsid(_ssid.text),
        password: password,
        modelName: widget.existing?.modelName,
        ddUrl: widget.existing?.ddUrl,
        source: PairingSource.manual,
      ),
    );
  }

  void _scanNfc() {
    Navigator.of(context).pop();
    widget.controller.startNfcPairing();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final existing = widget.existing;
    final supportsJoin = controller.wifiJoinSupported;
    final hint = PairingParser.passwordHint(_password.text);
    final title = existing == null ? '添加相机' : '重新配对相机';
    final submitLabel = existing == null ? '保存相机' : '保存修改';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: AppColors.accentSoft,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.wifi_tethering_rounded,
                size: 21,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    existing == null
                        ? '输入相机屏幕上的 Wi-Fi 名称和密码，之后可一键连接'
                        : '修改这台相机的 Wi-Fi 信息',
                    style: const TextStyle(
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
        const SizedBox(height: 18),
        const _FieldLabel(text: '相机 Wi-Fi 名称'),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey('pairing-ssid-field'),
          controller: _ssid,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          style: const TextStyle(fontSize: 13, color: AppColors.ink),
          decoration: const InputDecoration(hintText: 'DIRECT-XXXX:ILCE-6000'),
          onChanged: (_) {
            if (_error != null) setState(() => _error = null);
          },
        ),
        const SizedBox(height: 12),
        const _FieldLabel(text: 'Wi-Fi 密码'),
        const SizedBox(height: 6),
        TextField(
          key: const ValueKey('pairing-password-field'),
          controller: _password,
          obscureText: _obscure,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.done,
          style: const TextStyle(fontSize: 13, color: AppColors.ink),
          decoration: InputDecoration(
            hintText: _existingHasPassword ? '留空则使用已保存的密码' : '相机屏幕上的 8 位密码',
            suffixIcon: IconButton(
              tooltip: _obscure ? '显示密码' : '隐藏密码',
              onPressed: () => setState(() => _obscure = !_obscure),
              icon: Icon(
                _obscure
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 19,
                color: AppColors.faint,
              ),
            ),
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _submit(),
        ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(
            hint,
            style: const TextStyle(
              fontSize: 11,
              height: 1.45,
              color: Color(0xFFB45309),
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          supportsJoin
              ? '保存后回到连接页，点「连接相机」会自动加入这台相机的 Wi-Fi。'
              : '保存后请到系统设置连接相机 Wi-Fi，再回到连接页点「连接相机」。',
          style: const TextStyle(
            fontSize: 11,
            height: 1.5,
            color: AppColors.faint,
          ),
        ),
        if (existing != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(
                _existingHasPassword
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                size: 15,
                color: _existingHasPassword ? AppColors.green : AppColors.muted,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  _existingHasPassword
                      ? '这台相机的 Wi-Fi 密码已保存在本机'
                      : '这台相机还没有保存 Wi-Fi 密码',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.4,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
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
        if (controller.nfcSupported) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('pairing-scan-nfc'),
              onPressed: _scanNfc,
              icon: const Icon(Icons.nfc_rounded, size: 18),
              label: const Text('改用 NFC 添加'),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accent,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(0, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                foregroundColor: AppColors.muted,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 44),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('取消'),
            ),
            const Spacer(),
            SizedBox(
              width: 156,
              child: PrimaryButton(
                key: const ValueKey('pairing-submit'),
                label: submitLabel,
                onPressed: _submit,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: AppColors.body,
      ),
    );
  }
}
