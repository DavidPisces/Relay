import '../app/app_glyphs.dart';
import 'dart:async';

import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../app/app_theme.dart';
import '../app/motion.dart';
import '../state/camera_controller.dart';
import '../state/download_task.dart';
import 'motion_widgets.dart';

/// Hand-off between the control that started a transfer and the pill that
/// tracks it (§4.1, §6.2 "control → pill morph").
abstract final class TransferLaunch {
  /// Global rect of the control the user pressed ("导入最近", "下载 N 张").
  /// The pill grows out of it the next time it appears.
  static final ValueNotifier<Rect?> origin = ValueNotifier<Rect?>(null);

  /// Whether the pill is on screen, so toasts can stack above it.
  static final ValueNotifier<bool> pillVisible = ValueNotifier<bool>(false);

  /// Records [context]'s on-screen rect as the next morph origin.
  static void from(BuildContext context) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    origin.value = box.localToGlobal(Offset.zero) & box.size;
  }
}

enum _PillPhase { hidden, running, paused, failed, done }

/// The queue's persistent, glanceable state (§4.2 Transfers): a glass pill
/// above the tab bar with a progress ring, "导入中 4/11". When everything has
/// landed the ring becomes a check, holds for 2.4 s and the pill leaves. A
/// failure keeps it on screen with a danger ring. Tapping opens Transfers.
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
    with TickerProviderStateMixin {
  /// Holds the finished state on screen before the pill leaves. A ticker,
  /// not a timer, so widget tests can settle it.
  late final AnimationController _hold = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  /// The FLIP from the pressed control into the pill.
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: Motion.shared,
    value: 1,
  );

  final GlobalKey _pillKey = GlobalKey();
  Rect? _morphFrom;
  _PillPhase _phase = _PillPhase.hidden;
  bool _held = false;

  @override
  void initState() {
    super.initState();
    widget.controller.transferViewChanges.addListener(_sync);
    TransferLaunch.origin.addListener(_onOrigin);
    _hold.addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _held = false);
        _publishVisibility();
      }
    });
    _sync();
  }

  @override
  void didUpdateWidget(TransferPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      oldWidget.controller.transferViewChanges.removeListener(_sync);
      widget.controller.transferViewChanges.addListener(_sync);
      _sync();
    }
  }

  @override
  void dispose() {
    widget.controller.transferViewChanges.removeListener(_sync);
    TransferLaunch.origin.removeListener(_onOrigin);
    // The hand-off is static: a disposed pill must not leave toasts lifted
    // or a stale morph origin for the next shell.
    TransferLaunch.pillVisible.value = false;
    TransferLaunch.origin.value = null;
    _hold.dispose();
    _morph.dispose();
    super.dispose();
  }

  void _onOrigin() {
    final origin = TransferLaunch.origin.value;
    if (origin == null) return;
    _morphFrom = origin;
    TransferLaunch.origin.value = null;
    if (Motion.reduced(context)) {
      _morph.value = 1;
      return;
    }
    // Start on the next frame, once the pill has laid out at its own rect.
    _morph.value = 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _morph.forward(from: 0);
    });
  }

  List<DownloadTask> get _tasks => widget.controller.downloadTasks;

  _PillPhase _phaseOf(List<DownloadTask> tasks) {
    if (tasks.isEmpty) return _PillPhase.hidden;
    if (tasks.any((task) => task.status.isActive)) return _PillPhase.running;
    if (tasks.any((task) => task.status == DownloadStatus.paused)) {
      return _PillPhase.paused;
    }
    if (tasks.any((task) => task.status.canRetry)) return _PillPhase.failed;
    return _PillPhase.done;
  }

  void _sync() {
    if (!mounted) return;
    final next = _phaseOf(_tasks);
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
      _announce('${_tasks.length} 张照片已保存到相册');
    } else if (next != _PillPhase.done) {
      _hold.stop();
      _held = false;
    }
    if (next == _PillPhase.failed && previous == _PillPhase.running) {
      final failed = _tasks.where((task) => task.status.canRetry).length;
      _announce('$failed 张照片未能保存');
      widget.onFailed?.call(failed);
    }
    _publishVisibility();
  }

  void _announce(String message) {
    SemanticsService.sendAnnouncement(
      View.of(context),
      message,
      Directionality.of(context),
    );
  }

  bool get _visible => switch (_phase) {
    _PillPhase.hidden => false,
    _PillPhase.done => _held,
    _ => true,
  };

  void _publishVisibility() {
    final visible = _visible;
    if (TransferLaunch.pillVisible.value != visible) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        TransferLaunch.pillVisible.value = visible;
      });
    }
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
    final visible = _visible;
    final reduced = Motion.reduced(context);
    final done = tasks
        .where((task) => task.status == DownloadStatus.completed)
        .length;
    final failed = tasks.where((task) => task.status.canRetry).length;
    final (label, meta, ringColor) = switch (_phase) {
      _PillPhase.running => ('导入中', '$done/${tasks.length}', AppColors.paper),
      _PillPhase.paused => ('已暂停', '$done/${tasks.length}', AppColors.ink3),
      _PillPhase.failed => ('$failed 张未完成', '', AppColors.danger),
      _PillPhase.done => ('已导入 ${tasks.length} 张', '', AppColors.live),
      _PillPhase.hidden => ('', '', AppColors.paper),
    };

    final pill = Semantics(
      button: true,
      label: '传输进度：$label${meta.isEmpty ? '' : '，$meta'}',
      excludeSemantics: true,
      onTap: visible ? widget.onOpen : null,
      child: Pressable(
        key: const ValueKey('transfer-pill'),
        onTap: visible ? widget.onOpen : null,
        scale: 0.96,
        child: ClipRRect(
          key: _pillKey,
          borderRadius: BorderRadius.circular(AppSizes.transferPillHeight / 2),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              height: AppSizes.transferPillHeight,
              padding: const EdgeInsets.fromLTRB(10, 0, 16, 0),
              decoration: BoxDecoration(
                color: AppColors.glass,
                borderRadius: BorderRadius.circular(
                  AppSizes.transferPillHeight / 2,
                ),
                border: Border.all(color: AppColors.ink.withValues(alpha: 0.1)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 22,
                    child: AnimatedSwitcher(
                      duration: Motion.of(context, Motion.confirm),
                      switchInCurve: Motion.pop,
                      transitionBuilder: (child, animation) => reduced
                          ? FadeTransition(opacity: animation, child: child)
                          : ScaleTransition(scale: animation, child: child),
                      child: _phase == _PillPhase.done
                          ? const GlyphIcon(
                              AppGlyph.check,
                              key: ValueKey('done'),
                              size: 18,
                              color: AppColors.live,
                            )
                          : ProgressRing(
                              key: const ValueKey('ring'),
                              value: _progress(tasks),
                              color: ringColor,
                            ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SwapText(
                    label,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: AppColors.ink,
                      fontFeatures: AppText.tabular,
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      meta,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: AppColors.ink3,
                        fontFeatures: AppText.tabular,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: Motion.of(context, Motion.base),
        curve: visible ? Motion.settle : Motion.exit,
        child: AnimatedSlide(
          offset: visible || reduced ? Offset.zero : const Offset(0, 0.25),
          duration: Motion.base,
          curve: visible ? Motion.settle : Motion.exit,
          child: AnimatedScale(
            scale: visible || reduced ? 1 : 0.94,
            duration: Motion.base,
            curve: visible ? Motion.settle : Motion.exit,
            child: AnimatedBuilder(
              animation: _morph,
              child: pill,
              builder: (context, child) => _flip(child!),
            ),
          ),
        ),
      ),
    );
  }

  /// Maps the pill onto the pressed control's rect and lets it settle into
  /// its own: one continuous object instead of a button vanishing and a pill
  /// appearing.
  Widget _flip(Widget child) {
    final from = _morphFrom;
    final t = Motion.emph.transform(_morph.value);
    if (from == null || t >= 1) return child;
    final box = _pillKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) {
      return Opacity(opacity: 0, child: child);
    }
    final to = box.localToGlobal(Offset.zero) & box.size;
    final sx = from.width / to.width;
    final sy = from.height / to.height;
    final scaleX = sx + (1 - sx) * t;
    final scaleY = sy + (1 - sy) * t;
    final dx = (from.center.dx - to.center.dx) * (1 - t);
    final dy = (from.center.dy - to.center.dy) * (1 - t);
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..translateByDouble(dx, dy, 0, 1)
        ..scaleByDouble(scaleX, scaleY, 1, 1),
      child: Opacity(opacity: (0.4 + 0.6 * t).clamp(0.0, 1.0), child: child),
    );
  }
}
