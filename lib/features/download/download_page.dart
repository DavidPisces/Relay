import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_theme.dart';
import '../../core/format.dart';
import '../../state/app_settings.dart';
import '../../state/camera_controller.dart';
import '../../state/download_task.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/glass.dart';

class DownloadPage extends StatefulWidget {
  const DownloadPage({super.key, required this.controller});

  final CameraController controller;

  @override
  State<DownloadPage> createState() => _DownloadPageState();
}

class _DownloadPageState extends State<DownloadPage> {
  final Set<String> _selectedTaskIds = <String>{};
  bool _managing = false;

  CameraController get _controller => widget.controller;

  List<DownloadTask> get _orderedTasks {
    final allTasks = _controller.downloadTasks;
    return [
      ...allTasks.where((task) => task.isActive),
      ...allTasks.where((task) => !task.isActive).toList().reversed,
    ];
  }

  List<DownloadTask> get _selectedTasks => [
    for (final task in _controller.downloadTasks)
      if (_selectedTaskIds.contains(task.id)) task,
  ];

  void _toggleManaging() {
    setState(() {
      _managing = !_managing;
      if (!_managing) _selectedTaskIds.clear();
    });
  }

  void _toggleTask(DownloadTask task) {
    setState(() {
      if (!_selectedTaskIds.remove(task.id)) {
        _selectedTaskIds.add(task.id);
      }
    });
  }

  void _selectAll(List<DownloadTask> tasks) {
    setState(() {
      _selectedTaskIds
        ..clear()
        ..addAll(tasks.map((task) => task.id));
    });
  }

  void _clearSelection() {
    setState(_selectedTaskIds.clear);
  }

  void _runBatch(void Function(List<DownloadTask>) action) {
    final selected = _selectedTasks;
    if (selected.isEmpty) return;
    action(selected);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.white,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        extendBody: true,
        body: ListenableBuilder(
          listenable: _controller.transferViewChanges,
          builder: (context, _) {
            final tasks = _orderedTasks;
            final selected = _selectedTasks;
            final hasFinished = tasks.any(
              (task) =>
                  task.status == DownloadStatus.completed ||
                  task.status == DownloadStatus.failed ||
                  task.status == DownloadStatus.canceled,
            );
            final canPause = selected.any(
              (task) =>
                  task.status == DownloadStatus.queued ||
                  task.status == DownloadStatus.downloading,
            );
            final canRetry = selected.any(
              (task) =>
                  task.status.canRetry || task.status == DownloadStatus.paused,
            );
            final canCancel = selected.any(
              (task) =>
                  task.status.isActive || task.status == DownloadStatus.paused,
            );

            final media = MediaQuery.paddingOf(context);
            final contentTop =
                media.top +
                AppSizes.downloadHeaderHeight +
                AppSizes.downloadHeaderFadeHeight +
                14;
            final showBatchBar = _managing && tasks.isNotEmpty;
            final batchInset = showBatchBar
                ? AppSizes.downloadBatchBarHeight + media.bottom
                : 0.0;

            return Stack(
              children: [
                Positioned.fill(
                  child: tasks.isEmpty
                      ? _DownloadEmptyState(
                          topPadding: contentTop,
                          bottomPadding: media.bottom + 20,
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            18,
                            contentTop,
                            18,
                            batchInset + media.bottom + 24,
                          ),
                          itemCount: tasks.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final task = tasks[index];
                            return _DownloadTaskTile(
                              task: task,
                              controller: _controller,
                              managing: _managing,
                              selected: _selectedTaskIds.contains(task.id),
                              onToggle: () => _toggleTask(task),
                            );
                          },
                        ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _DownloadHeader(
                    pending: _controller.pendingDownloadCount,
                    parallelDownloads: _controller.parallelDownloads,
                    hasFinished: hasFinished,
                    managing: _managing,
                    canManage: tasks.isNotEmpty,
                    onToggleManaging: _toggleManaging,
                    onClearFinished: _controller.clearFinishedDownloads,
                  ),
                ),
                if (showBatchBar)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _BatchActionBar(
                      selectedCount: selected.length,
                      allSelected: selected.length == tasks.length,
                      canRetry: canRetry,
                      canPause: canPause,
                      canCancel: canCancel,
                      onSelectAll: () => _selectAll(tasks),
                      onClearSelection: _clearSelection,
                      onRetry: () => _runBatch(_controller.retryDownloads),
                      onPause: () => _runBatch(_controller.pauseDownloads),
                      onCancel: () => _runBatch(_controller.cancelDownloads),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DownloadHeader extends StatelessWidget {
  const _DownloadHeader({
    required this.pending,
    required this.parallelDownloads,
    required this.hasFinished,
    required this.managing,
    required this.canManage,
    required this.onToggleManaging,
    required this.onClearFinished,
  });

  final int pending;
  final int parallelDownloads;
  final bool hasFinished;
  final bool managing;
  final bool canManage;
  final VoidCallback onToggleManaging;
  final VoidCallback onClearFinished;

  @override
  Widget build(BuildContext context) {
    return GlassHeader(
      key: const ValueKey('download-header'),
      contentHeight: AppSizes.downloadHeaderHeight,
      fadeHeight: AppSizes.downloadHeaderFadeHeight,
      blurSigma: AppSizes.downloadHeaderBlurSigma,
      scrimOpacity: 0.64,
      padding: const EdgeInsets.fromLTRB(10, 12, 12, 0),
      blurKey: const ValueKey('download-header-blur'),
      scrimKey: const ValueKey('download-header-scrim'),
      child: Row(
        children: [
          CircleIconButton(
            icon: Icons.arrow_back_ios_new_rounded,
            tooltip: '返回',
            size: 36,
            frosted: true,
            backgroundColor: Colors.white.withValues(alpha: 0.52),
            foregroundColor: AppColors.ink,
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  '下载进度',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  pending > 0
                      ? '队列中 $pending 张 · 并行 $parallelDownloads 张'
                      : '下载队列空闲 · 并行 $parallelDownloads 张',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.3,
                    color: AppColors.faint,
                  ),
                ),
              ],
            ),
          ),
          if (!managing && hasFinished)
            TextButton(
              onPressed: onClearFinished,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.muted,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(fontSize: 12),
              ),
              child: const Text('清除已结束'),
            ),
          if (canManage)
            TextButton(
              key: const ValueKey('download-manage-toggle'),
              onPressed: onToggleManaging,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.accent,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 38),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(managing ? '完成' : '管理'),
            ),
        ],
      ),
    );
  }
}

class _BatchActionBar extends StatelessWidget {
  const _BatchActionBar({
    required this.selectedCount,
    required this.allSelected,
    required this.canRetry,
    required this.canPause,
    required this.canCancel,
    required this.onSelectAll,
    required this.onClearSelection,
    required this.onRetry,
    required this.onPause,
    required this.onCancel,
  });

  final int selectedCount;
  final bool allSelected;
  final bool canRetry;
  final bool canPause;
  final bool canCancel;
  final VoidCallback onSelectAll;
  final VoidCallback onClearSelection;
  final VoidCallback onRetry;
  final VoidCallback onPause;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return FrostedBar(
      key: const ValueKey('download-batch-bar'),
      blurSigma: 24,
      opacity: 0.84,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(
                  '已选 $selectedCount 项',
                  key: const ValueKey('download-selected-count'),
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: AppColors.body,
                  ),
                ),
                const Spacer(),
                TextButton(
                  key: const ValueKey('download-select-all'),
                  onPressed: allSelected ? null : onSelectAll,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accent,
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  child: const Text('全选'),
                ),
                TextButton(
                  key: const ValueKey('download-deselect-all'),
                  onPressed: selectedCount == 0 ? null : onClearSelection,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.muted,
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('全不选'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: _BatchButton(
                    key: const ValueKey('download-retry-selected'),
                    label: '重试',
                    icon: Icons.refresh_rounded,
                    onPressed: canRetry ? onRetry : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _BatchButton(
                    key: const ValueKey('download-pause-selected'),
                    label: '暂停',
                    icon: Icons.pause_rounded,
                    onPressed: canPause ? onPause : null,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _BatchButton(
                    key: const ValueKey('download-cancel-selected'),
                    label: '取消',
                    icon: Icons.stop_rounded,
                    onPressed: canCancel ? onCancel : null,
                    destructive: true,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _BatchButton extends StatelessWidget {
  const _BatchButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final color = destructive ? AppColors.red : AppColors.accent;
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(
          color: onPressed == null
              ? AppColors.lineStrong
              : color.withValues(alpha: 0.32),
        ),
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _DownloadTaskTile extends StatelessWidget {
  const _DownloadTaskTile({
    required this.task,
    required this.controller,
    required this.managing,
    required this.selected,
    required this.onToggle,
  });

  final DownloadTask task;
  final CameraController controller;
  final bool managing;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final downloading = task.status == DownloadStatus.downloading;
    final paused = task.status == DownloadStatus.paused;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: managing ? onToggle : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.accentSoft : AppColors.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.accent : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (managing) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: _TaskSelectionMark(selected: selected),
                  ),
                  const SizedBox(width: 10),
                ],
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 58,
                    height: 58,
                    child: _TaskThumb(task: task),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        task.photo.filename,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${profileDisplayName(task.res.profile)} · ${formatBytes(task.res.size)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.3,
                          color: AppColors.faint,
                        ),
                      ),
                      const SizedBox(height: 7),
                      _StatusLine(task: task),
                    ],
                  ),
                ),
                if (!managing) ...[
                  const SizedBox(width: 8),
                  _TrailingStatus(task: task, controller: controller),
                ],
              ],
            ),
            if (downloading || paused) ...[
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: paused && task.progress == null ? 0 : task.progress,
                  minHeight: 4,
                  backgroundColor: AppColors.lineStrong,
                  color: paused ? AppColors.faint : AppColors.accent,
                ),
              ),
            ],
            if (task.status == DownloadStatus.completed &&
                task.result != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 14,
                    color: AppColors.green,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '已保存到 ${task.result!.displayPath}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.4,
                        color: AppColors.green,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (task.status == DownloadStatus.failed ||
                task.status == DownloadStatus.canceled) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    task.status == DownloadStatus.canceled
                        ? Icons.cancel_outlined
                        : Icons.error_outline_rounded,
                    size: 14,
                    color: task.status == DownloadStatus.canceled
                        ? AppColors.muted
                        : AppColors.red,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      task.error ??
                          (task.status == DownloadStatus.canceled
                              ? '已取消'
                              : '下载失败，请重试。'),
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.45,
                        color: task.status == DownloadStatus.canceled
                            ? AppColors.muted
                            : AppColors.red,
                      ),
                    ),
                  ),
                  if (!managing)
                    TextButton(
                      onPressed: () => controller.retryDownload(task),
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.accent,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: const Text('重试'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TaskSelectionMark extends StatelessWidget {
  const _TaskSelectionMark({required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 23,
      height: 23,
      decoration: BoxDecoration(
        color: selected ? AppColors.accent : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? AppColors.accent : AppColors.switchOff,
          width: 1.5,
        ),
      ),
      child: selected
          ? const Icon(Icons.check_rounded, size: 15, color: Colors.white)
          : null,
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.task});

  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (task.status) {
      DownloadStatus.queued => ('排队等待下载', AppColors.muted),
      DownloadStatus.downloading => (
        task.progress == null
            ? '正在接收照片…'
            : '正在接收 ${(task.progress! * 100).round()}%',
        AppColors.accent,
      ),
      DownloadStatus.paused => ('已暂停，可继续下载', AppColors.muted),
      DownloadStatus.completed => ('下载完成', AppColors.green),
      DownloadStatus.failed => ('下载失败', AppColors.red),
      DownloadStatus.canceled => ('已取消', AppColors.muted),
    };
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w500,
        height: 1.3,
        color: color,
      ),
    );
  }
}

class _TrailingStatus extends StatelessWidget {
  const _TrailingStatus({required this.task, required this.controller});

  final DownloadTask task;
  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    if (task.status == DownloadStatus.queued) {
      return const Icon(
        Icons.schedule_rounded,
        size: 20,
        color: AppColors.faint,
      );
    }
    if (task.status == DownloadStatus.downloading) {
      return SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: task.progress,
          valueColor: const AlwaysStoppedAnimation<Color>(AppColors.accent),
          backgroundColor: AppColors.lineStrong,
        ),
      );
    }
    if (task.status == DownloadStatus.paused) {
      return IconButton(
        key: ValueKey('download-resume-${task.id}'),
        tooltip: '继续下载',
        onPressed: () => controller.resumeDownload(task),
        icon: const Icon(
          Icons.play_circle_outline_rounded,
          size: 22,
          color: AppColors.accent,
        ),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      );
    }
    if (task.status == DownloadStatus.canceled) {
      return IconButton(
        key: ValueKey('download-retry-${task.id}'),
        tooltip: '重新下载',
        onPressed: () => controller.retryDownload(task),
        icon: const Icon(
          Icons.refresh_rounded,
          size: 20,
          color: AppColors.accent,
        ),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      );
    }
    if (task.status == DownloadStatus.completed) {
      return Semantics(
        button: true,
        label: '移除这条下载记录',
        child: IconButton(
          tooltip: '移除记录',
          onPressed: () => controller.removeDownloadTask(task),
          icon: const Icon(
            Icons.check_circle_rounded,
            size: 21,
            color: AppColors.green,
          ),
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        ),
      );
    }
    return Semantics(
      button: true,
      label: '移除这条失败记录',
      child: IconButton(
        tooltip: '移除记录',
        onPressed: () => controller.removeDownloadTask(task),
        icon: const Icon(Icons.cancel_rounded, size: 20, color: AppColors.red),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      ),
    );
  }
}

class _TaskThumb extends StatelessWidget {
  const _TaskThumb({required this.task});

  final DownloadTask task;

  @override
  Widget build(BuildContext context) {
    final preview = task.photo.preview;
    if (preview == null) {
      return const ColoredBox(
        color: AppColors.thumbBackdrop,
        child: Center(
          child: Icon(
            Icons.image_not_supported_outlined,
            size: 20,
            color: Color(0xFFC4C7CE),
          ),
        ),
      );
    }
    return Image.network(
      preview.url,
      fit: BoxFit.cover,
      cacheWidth: 174,
      filterQuality: FilterQuality.medium,
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const ColoredBox(color: AppColors.thumbBackdrop);
      },
      errorBuilder: (context, error, stackTrace) {
        return const ColoredBox(
          color: AppColors.thumbBackdrop,
          child: Center(
            child: Icon(
              Icons.image_not_supported_outlined,
              size: 20,
              color: Color(0xFFC4C7CE),
            ),
          ),
        );
      },
    );
  }
}

class _DownloadEmptyState extends StatelessWidget {
  const _DownloadEmptyState({
    required this.topPadding,
    required this.bottomPadding,
  });

  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(top: topPadding, bottom: bottomPadding),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 84,
                height: 84,
                decoration: const BoxDecoration(
                  color: AppColors.surface,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.download_done_rounded,
                  size: 38,
                  color: AppColors.faint,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                '暂无下载任务',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  height: 1.3,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                '回到相册选择照片，确认后就会出现在这里并排队下载。',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.6,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: 180,
                child: PrimaryButton(
                  label: '返回',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
