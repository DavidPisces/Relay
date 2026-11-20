import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../app/app_glyphs.dart';
import '../app/app_theme.dart';
import '../app/motion.dart';
import '../state/camera_controller.dart';
import '../state/download_task.dart';
import 'glass_pill.dart';
import 'motion_widgets.dart';

enum _PillPhase { idle, running, paused, failed, done }

/// The header's single entry to Downloads. The glyph and label change in
/// place while transfers are active, without adding an overlay to the page.
class TransferPill extends StatefulWidget {
  const TransferPill({
    super.key,
    required this.controller,
    required this.onOpen,
    this.onFailed,
  });

  final CameraController controller;
  final VoidCallback onOpen;

  /// Called once when a running batch ends with failures, with the number
  /// left unfinished; the shell answers with an error toast that offers
  /// "查看" (§4.2 Transfers: one toast with an action when the user is not
  /// looking at the item).
  final ValueChanged<int>? onFailed;

  @override
  State<TransferPill> createState() => _TransferPillState();
}

class _TransferPillState extends State<TransferPill>
    with SingleTickerProviderStateMixin {
  /// Briefly shows the checkmark before restoring the normal entry.
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  _PillPhase _phase = _PillPhase.idle;
  bool _held = false;

  @override
  void initState() {
    super.initState();
    widget.controller.transferViewChanges.addListener(_sync);
    _hold.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _held = false);
      }
    });
    _phase = _phaseOf(_tasks);
  }

  @override
  void didUpdateWidget(TransferPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.transferViewChanges.removeListener(_sync);
      widget.controller.transferViewChanges.addListener(_sync);
      _hold.stop();
      _held = false;
      _phase = _phaseOf(_tasks);
    }
  }

  @override
  void dispose() {
    widget.controller.transferViewChanges.removeListener(_sync);
    _hold.dispose();
    super.dispose();
  }

  List<DownloadTask> get _tasks => widget.controller.downloadTasks;

  _PillPhase _phaseOf(List<DownloadTask> tasks) {
    if (tasks.any((task) => task.status.isActive)) return _PillPhase.running;
    if (tasks.any((task) => task.status == DownloadStatus.paused)) {
      return _PillPhase.paused;
    }
    if (tasks.any((task) => task.status == DownloadStatus.failed)) {
      return _PillPhase.failed;
    }
    return tasks.any((task) => task.status == DownloadStatus.completed)
        ? _PillPhase.done
        : _PillPhase.idle;
  }

  void _sync() {
    if (!mounted) return;
    final tasks = _tasks;
    final next = _phaseOf(tasks);
    final previous = _phase;
    if (next == previous) {
      setState(() {});
      return;
    }
    setState(() => _phase = next);
    if (next == _PillPhase.done && previous == _PillPhase.running) {
      _held = true;
      _hold.forward(from: 0);
      unawaited(successHaptic());
      _announce('照片已保存到相册');
    } else if (next != _PillPhase.done) {
      _hold.stop();
      _held = false;
    }
    if (next == _PillPhase.failed && previous == _PillPhase.running) {
      final failed = tasks
          .where((task) => task.status == DownloadStatus.failed)
          .length;
      _announce('$failed 张照片未能保存');
      widget.onFailed?.call(failed);
    }
  }

  void _announce(String message) {
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );
  }

  double _progress(List<DownloadTask> tasks) {
    var received = 0, total = 0;
    var unknown = 0.0;
    for (final task in tasks) {
      final size = task.total ?? task.res.size ?? 0;
      if (size > 0) {
        total += size;
        received += task.status == DownloadStatus.completed
            ? size
            : task.received.clamp(0, size);
      } else {
        unknown += task.status == DownloadStatus.completed
            ? 1
            : (task.progress ?? 0);
      }
    }
    if (total > 0) return received / total;
    return tasks.isEmpty ? 0 : unknown / tasks.length;
  }

  @override
  Widget build(BuildContext context) {
    final tasks = _tasks;
    final pending = widget.controller.selectedCount;
    final phase = _phase == _PillPhase.done && !_held
        ? _PillPhase.idle
        : _phase;
    final done = tasks
        .where((task) => task.status == DownloadStatus.completed)
        .length;
    final (label, meta, glyph) = switch (phase) {
      _PillPhase.running => (
        '下载中',
        '$done/${tasks.length}',
        ProgressRing(value: _progress(tasks), size: 16, stroke: 1.8),
      ),
      _PillPhase.paused => (
        '已暂停',
        '',
        const GlyphIcon(AppGlyph.pause, size: 16, color: AppColors.ink3),
      ),
      _PillPhase.failed => (
        '下载失败',
        '',
        const GlyphIcon(AppGlyph.alert, size: 16, color: AppColors.danger),
      ),
      _PillPhase.done => (
        '已完成',
        '',
        const GlyphIcon(AppGlyph.check, size: 16, color: AppColors.live),
      ),
      _PillPhase.idle => (
        pending > 0 ? '待下载' : '',
        pending > 0 ? '$pending' : '',
        const GlyphIcon(AppGlyph.downloadQueue, size: 16, color: AppColors.ink),
      ),
    };
    final semanticLabel = phase == _PillPhase.idle
        ? (pending > 0 ? '下载，$pending 张待下载照片' : '下载')
        : '下载，$label${meta.isEmpty ? '' : '，$meta'}'
              '${pending == 0 ? '' : '，另有 $pending 张待下载照片'}';
    final reduced = Motion.reduced(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: GlassPill(
        key: const ValueKey('header-downloads'),
        semanticLabel: semanticLabel,
        padding: const EdgeInsets.symmetric(
          // Leave 1 dp on either side for the glass border.
          horizontal: (AppSizes.transferPillHeight - 16) / 2 - 1,
        ),
        onTap: widget.onOpen,
        child: AnimatedSize(
          duration: reduced ? Duration.zero : Motion.base,
          curve: Motion.settle,
          alignment: Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 16,
                child: AnimatedSwitcher(
                  duration: Motion.of(context, Motion.confirm),
                  switchInCurve: Motion.settle,
                  switchOutCurve: Motion.exit,
                  transitionBuilder: (child, animation) => FadeTransition(
                    opacity: animation,
                    child: reduced
                        ? child
                        : ScaleTransition(
                            scale: animation.drive(
                              Tween(begin: 0.88, end: 1.0),
                            ),
                            child: child,
                          ),
                  ),
                  child: KeyedSubtree(key: ValueKey(phase), child: glyph),
                ),
              ),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 6),
                SwapText(label, style: GlassPill.labelStyle),
              ],
              if (meta.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(meta, style: GlassPill.countStyle),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
