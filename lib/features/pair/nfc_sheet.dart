import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_glyphs.dart';
import '../../app/app_theme.dart';
import '../../app/motion.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/motion_widgets.dart';

/// How the NFC sheet ended.
enum NfcSheetResult {
  /// A camera was read and saved.
  saved,

  /// The user asked for manual entry from the failure state.
  manual,
}

/// "NFC 添加" (§4.2 first use, step 3; prototype `openNfcSheet`).
///
/// A sheet titled "靠近相机的 N 标记" with the pulsing stage and a ghost
/// cancel. On a read the core turns `live` with a check, the title becomes
/// "已读取 DIRECT-…" and the lead "正在保存相机…"; 900 ms later the sheet
/// closes, the setup swaps to the saved camera and a toast confirms
/// "已通过 NFC 添加 …". A failed read stays in the sheet (danger core, the
/// reason, 重试 / 手动输入) instead of a separate dialog.
///
/// On iOS the system's own CoreNFC sheet covers this one while it scans;
/// when it closes after a read, this sheet is already showing the result.
///
/// [onManual] opens manual entry when the user picks it after a failure.
Future<void> startNfcPairingFlow(
  BuildContext context,
  CameraController controller, {
  required Future<void> Function(BuildContext context) onManual,
}) async {
  // The button that opened the sheet usually leaves with the setup guide
  // once the camera is saved, so the follow-up (toast, manual entry) runs on
  // the navigator's context, which outlives it.
  final navigator = Navigator.of(context);
  final result = await showAppSheet<NfcSheetResult>(
    context,
    child: _NfcSheet(controller: controller),
  );
  if (result == NfcSheetResult.saved) controller.acknowledgeNfcRead();
  final host = navigator.context;
  if (!host.mounted) return;
  switch (result) {
    case NfcSheetResult.saved:
      final name = controller.activeCamera?.displayName;
      showAppSnack(
        host,
        name == null ? '已通过 NFC 添加相机' : '已通过 NFC 添加 $name',
        type: AppSnackType.success,
      );
    case NfcSheetResult.manual:
      controller.dismissPairingError();
      await onManual(host);
    case null:
      // Cancelled or dismissed: stop the reader and let the guide rest.
      controller.cancelPairing();
      controller.dismissPairingError();
  }
}

class _NfcSheet extends StatefulWidget {
  const _NfcSheet({required this.controller});

  final CameraController controller;

  @override
  State<_NfcSheet> createState() => _NfcSheetState();
}

class _NfcSheetState extends State<_NfcSheet> {
  /// How long the read confirmation holds before the sheet closes.
  static const _readHold = Duration(milliseconds: 900);

  bool _closing = false;
  Timer? _closeTimer;

  /// The reader has actually started; an idle phase after this means the
  /// system scan was cancelled, not that it has yet to begin.
  bool _sawScanning = false;

  /// The stage last shown, so haptics fire on a transition only, not on
  /// every unrelated controller update.
  NfcStage _shown = NfcStage.waiting;

  CameraController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
    _start();
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    _controller.removeListener(_onChanged);
    super.dispose();
  }

  /// Closes the sheet once. A change that arrives while the sheet is already
  /// leaving (the reader reporting its cancel after 取消) must not pop the
  /// page underneath.
  void _close([NfcSheetResult? result]) {
    if (_closing) return;
    _closing = true;
    _closeTimer?.cancel();
    final route = ModalRoute.of(context);
    if (route != null && route.isCurrent) Navigator.of(context).pop(result);
  }

  void _start() {
    _sawScanning = false;
    _shown = NfcStage.waiting;
    unawaited(_controller.startNfcPairing());
  }

  NfcStage get _stage {
    if (_controller.nfcReadSsid != null) return NfcStage.read;
    if (_controller.pairingPhase == PairingPhase.error) {
      return NfcStage.failed;
    }
    return NfcStage.waiting;
  }

  void _onChanged() {
    if (!mounted || _closing) return;
    if (_controller.pairingPhase == PairingPhase.scanningNfc) {
      _sawScanning = true;
    }
    final stage = _stage;
    final changed = stage != _shown;
    _shown = stage;
    if (stage == NfcStage.read) {
      // Read and saved: confirm in place, then hand back to the page.
      unawaited(successHaptic());
      _closeTimer = Timer(_readHold, () {
        if (mounted) _close(NfcSheetResult.saved);
      });
      setState(() {});
      return;
    } else if (stage == NfcStage.failed) {
      if (changed) HapticFeedback.heavyImpact();
    } else if (_sawScanning && _controller.pairingPhase == PairingPhase.idle) {
      // The system reader was cancelled (iOS "取消" on its own sheet): there
      // is nothing left to wait for here either.
      _close();
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final stage = _stage;
    final read = _controller.nfcReadSsid;
    final (title, lead) = switch (stage) {
      NfcStage.waiting => ('靠近相机的 N 标记', '把手机背面贴在相机侧面的 NFC 标记上，保持一两秒。'),
      // The prototype shows the network name without the model suffix.
      NfcStage.read => ('已读取 ${read!.split(':').first}', '正在保存相机…'),
      NfcStage.failed => (
        '没有读到相机信息',
        _controller.pairingError ?? '请重试，或改为手动输入 Wi-Fi 信息。',
      ),
    };
    return Semantics(
      label: 'NFC 添加',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            liveRegion: true,
            child: SwapText(
              title,
              textKey: const ValueKey('nfc-sheet-title'),
              textAlign: TextAlign.center,
              style: AppText.sheetTitle,
            ),
          ),
          const SizedBox(height: 6),
          SwapText(
            lead,
            textKey: const ValueKey('nfc-sheet-lead'),
            textAlign: TextAlign.center,
            maxLines: 3,
            style: AppText.secondaryOnGlass.copyWith(height: 1.55),
          ),
          const SizedBox(height: 8),
          NfcWaves(
            key: const ValueKey('nfc-sheet-stage'),
            stage: stage,
            icon: const GlyphIcon(AppGlyph.nfc, size: 26, color: AppColors.ink),
          ),
          const SizedBox(height: 16),
          AnimatedSize(
            duration: Motion.of(context, Motion.base),
            curve: Motion.settle,
            alignment: Alignment.topCenter,
            child: switch (stage) {
              NfcStage.waiting => PrimaryButton(
                key: const ValueKey('nfc-sheet-cancel'),
                label: '取消',
                variant: ButtonVariant.ghost,
                onPressed: _close,
              ),
              // Saving: nothing to press while the confirmation holds.
              NfcStage.read => const SizedBox(
                width: double.infinity,
                height: 52,
              ),
              NfcStage.failed => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PrimaryButton(
                    key: const ValueKey('nfc-sheet-retry'),
                    label: '重试',
                    onPressed: _start,
                  ),
                  const SizedBox(height: 8),
                  PrimaryButton(
                    key: const ValueKey('nfc-sheet-manual'),
                    label: '手动输入',
                    variant: ButtonVariant.secondary,
                    onPressed: () => _close(NfcSheetResult.manual),
                  ),
                ],
              ),
            },
          ),
        ],
      ),
    );
  }
}
