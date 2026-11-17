import '../../app/app_glyphs.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_theme.dart';
import '../../core/pairing/pairing_models.dart';
import '../../core/pairing/pairing_parser.dart';
import '../../state/camera_controller.dart';
import '../../app/motion.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/motion_widgets.dart';

/// Manual entry for adding a camera or updating an existing one.
///
/// The sheet only collects values; saving happens in the controller so the page
/// can show validation and progress after the sheet is dismissed.
///
/// [existing] switches the sheet to re-pair mode. A new camera requires the
/// Wi-Fi password because the credentials are remembered for later connections.
///
/// [onUseNfc] offers "改用 NFC 添加" when the device can read tags: the sheet
/// closes and the caller opens the NFC sheet (`startNfcPairingFlow`).
Future<CameraCredentials?> showCameraPairingSheet(
  BuildContext context,
  CameraController controller, {
  PairedCamera? existing,
  VoidCallback? onUseNfc,
}) {
  return showAppSheet<CameraCredentials>(
    context,
    child: _CameraPairingSheet(
      controller: controller,
      existing: existing,
      onUseNfc: onUseNfc,
    ),
  );
}

class _CameraPairingSheet extends StatefulWidget {
  const _CameraPairingSheet({
    required this.controller,
    this.existing,
    this.onUseNfc,
  });

  final CameraController controller;
  final PairedCamera? existing;
  final VoidCallback? onUseNfc;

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

  /// Inline validation (§4.2 step 2, §3.8 input): each field owns its own
  /// message, which expands under it with a danger ring and a shake.
  String? _ssidError;
  String? _passwordError;
  int _ssidShake = 0;
  int _passwordShake = 0;

  /// A name without the Sony `DIRECT-` prefix is unusual, not invalid: the
  /// first submit warns, a second one with the same name saves it.
  String? _acceptedOddSsid;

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
    final ssid = PairingParser.normalizeSsid(_ssid.text);
    var ssidError = PairingParser.validateSsid(_ssid.text);
    if (ssidError == null &&
        !ssid.toUpperCase().startsWith('DIRECT-') &&
        _acceptedOddSsid != ssid) {
      ssidError = 'Sony 相机的 Wi-Fi 名称通常以 DIRECT- 开头；确认无误请再点一次保存。';
      _acceptedOddSsid = ssid;
    }
    final password = PairingParser.normalizePassword(_password.text);
    String? passwordError;
    if (password.isEmpty && !_existingHasPassword) {
      passwordError = '请输入相机 Wi-Fi 密码';
    }
    if (ssidError != null || passwordError != null) {
      HapticFeedback.heavyImpact();
      setState(() {
        _ssidError = ssidError;
        _passwordError = passwordError;
        if (ssidError != null) _ssidShake++;
        if (passwordError != null) _passwordShake++;
      });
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
    widget.onUseNfc?.call();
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
                color: AppColors.raised2,
                shape: BoxShape.circle,
              ),
              child: const GlyphIcon(
                AppGlyph.wifi,
                size: 21,
                color: AppColors.paper,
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
                      color: AppColors.ink3,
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
        Shake(
          trigger: _ssidShake,
          child: TextField(
            key: const ValueKey('pairing-ssid-field'),
            controller: _ssid,
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontSize: 15, color: AppColors.ink),
            decoration: InputDecoration(
              hintText: 'DIRECT-XXXX:ILCE-6000',
              // The ring only; the message expands below on its own.
              errorText: _ssidError == null ? null : '',
              errorStyle: const TextStyle(fontSize: 0, height: 0),
            ),
            onChanged: (_) {
              if (_ssidError != null) setState(() => _ssidError = null);
            },
          ),
        ),
        _FieldError(
          key: const ValueKey('pairing-ssid-error'),
          message: _ssidError,
        ),
        const SizedBox(height: 12),
        const _FieldLabel(text: 'Wi-Fi 密码'),
        const SizedBox(height: 6),
        Shake(
          trigger: _passwordShake,
          child: TextField(
            key: const ValueKey('pairing-password-field'),
            controller: _password,
            obscureText: _obscure,
            textInputAction: TextInputAction.done,
            style: const TextStyle(fontSize: 15, color: AppColors.ink),
            decoration: InputDecoration(
              errorText: _passwordError == null ? null : '',
              errorStyle: const TextStyle(fontSize: 0, height: 0),
              hintText: _existingHasPassword ? '留空则使用已保存的密码' : '相机屏幕上的 8 位密码',
              suffixIcon: IconButton(
                tooltip: _obscure ? '显示密码' : '隐藏密码',
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: GlyphIcon(
                  _obscure ? AppGlyph.eyeOff : AppGlyph.eye,
                  size: 19,
                  color: AppColors.ink3,
                ),
              ),
            ),
            onChanged: (_) => setState(() => _passwordError = null),
            onSubmitted: (_) => _submit(),
          ),
        ),
        _FieldError(
          key: const ValueKey('pairing-password-error'),
          message: _passwordError,
        ),
        if (hint != null && _passwordError == null) ...[
          const SizedBox(height: 6),
          Text(
            hint,
            style: const TextStyle(
              fontSize: 11,
              height: 1.45,
              color: AppColors.warn,
            ),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          supportsJoin
              ? '保存后回到连接页，点「连接相机」会自动加入这台相机的 Wi-Fi。'
              : '保存后在连接页点「连接」，按提示到设置里加入相机 Wi-Fi，回来会自动连接。',
          style: const TextStyle(
            fontSize: 11,
            height: 1.5,
            color: AppColors.ink3,
          ),
        ),
        if (existing != null) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              GlyphIcon(
                _existingHasPassword ? AppGlyph.okCircle : AppGlyph.info,
                size: 15,
                color: _existingHasPassword ? AppColors.live : AppColors.ink3,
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
                    color: AppColors.ink3,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (controller.nfcSupported && widget.onUseNfc != null) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: AppTextButton(
              key: const ValueKey('pairing-scan-nfc'),
              label: '改用 NFC 添加',
              color: AppColors.paper,
              height: 38,
              fontSize: 12.5,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: _scanNfc,
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlyphIcon(AppGlyph.nfc, size: 18),
                  SizedBox(width: 4),
                  Text(
                    '改用 NFC 添加',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Row(
          children: [
            AppTextButton(
              label: '取消',
              color: AppColors.ink3,
              fontSize: 14,
              fontWeight: FontWeight.w400,
              height: 44,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onPressed: () => Navigator.of(context).pop(),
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
        color: AppColors.ink2,
      ),
    );
  }
}

/// A field's error message: expands below it (§3.8 input), 12 pt danger,
/// and collapses again when the user types.
class _FieldError extends StatelessWidget {
  const _FieldError({super.key, required this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final text = message;
    return AnimatedSize(
      duration: Motion.of(context, Motion.base),
      curve: Motion.settle,
      alignment: Alignment.topLeft,
      child: text == null
          ? const SizedBox(width: double.infinity)
          : Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  text,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.danger,
                  ),
                ),
              ),
            ),
    );
  }
}
