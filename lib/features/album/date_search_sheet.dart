import 'package:flutter/material.dart';

import '../../app/app_theme.dart';
import '../../core/format.dart';
import '../../state/album_photo.dart';
import '../../state/camera_controller.dart';
import '../../widgets/glass.dart';

/// Opens the "browse by date" selector for the camera album.
///
/// The selector is useful before the full album has loaded: dates appear as
/// soon as the camera's `Date` folder has been read, and choosing one starts
/// loading exactly that day's folder.
Future<void> showAlbumDateSearch(
  BuildContext context,
  CameraController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (routeContext) => _DateSearchSheet(controller: controller),
  );
}

class _DateSearchSheet extends StatelessWidget {
  const _DateSearchSheet({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return GlassPanel(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
      blurSigma: 26,
      opacity: 0.86,
      borderColor: Colors.white.withValues(alpha: 0.72),
      boxShadow: const [
        BoxShadow(
          color: Color(0x33000000),
          blurRadius: 40,
          offset: Offset(0, -8),
        ),
      ],
      child: Container(
        key: const ValueKey('album-date-sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.76,
        ),
        padding: EdgeInsets.only(bottom: bottomInset + 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 14),
                decoration: BoxDecoration(
                  color: AppColors.lineStrong,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: const BoxDecoration(
                      color: AppColors.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.calendar_month_rounded,
                      size: 18,
                      color: AppColors.accent,
                    ),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '按日期查看',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            color: AppColors.ink,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          '选择相机里的日期文件夹，只加载这一天的照片',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.35,
                            color: AppColors.faint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Flexible(
              child: ListenableBuilder(
                listenable: controller.albumViewChanges,
                builder: (context, _) => _buildBody(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final dates = controller.albumDates;
    if (dates.isEmpty) {
      if (controller.albumLoading ||
          controller.phase == ConnectionPhase.connecting) {
        return const _SheetMessage(
          icon: Icons.downloading_rounded,
          title: '正在读取相机日期',
          message: '日期一出现就可以先打开这一天的照片。',
          busy: true,
        );
      }
      if (controller.albumError != null) {
        return _SheetMessage(
          icon: Icons.error_outline_rounded,
          title: '日期读取失败',
          message: controller.albumError!,
          actionLabel: '重新读取',
          onAction: controller.refreshAlbum,
        );
      }
      return const _SheetMessage(
        icon: Icons.calendar_today_outlined,
        title: '相机里还没有可选的日期',
        message: '拍摄后刷新相册，日期会出现在这里。',
      );
    }

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      children: [
        _DateOption(
          key: const ValueKey('date-option-all'),
          label: '全部日期',
          subtitle: '显示相机里所有日期的照片',
          icon: Icons.photo_library_outlined,
          selected: !controller.hasDateFilter,
          onTap: () {
            controller.clearAlbumDateFilter();
            Navigator.of(context).pop();
          },
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(10, 14, 10, 6),
          child: Text(
            '相机日期',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: AppColors.faint,
            ),
          ),
        ),
        for (final group in dates)
          _DateOption(
            key: ValueKey('date-option-${_dateKey(group.date)}'),
            label: formatDate(group.date),
            subtitle: _dateSubtitle(group),
            icon: Icons.calendar_today_rounded,
            selected:
                controller.selectedDate != null &&
                _sameDay(controller.selectedDate!, group.date),
            busy: !group.loaded && controller.albumLoading,
            onTap: () {
              controller.selectAlbumDate(group.date);
              Navigator.of(context).pop();
            },
          ),
        if (controller.dateFilterError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 15,
                  color: Color(0xFFD97706),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    controller.dateFilterError!,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.4,
                      color: Color(0xFFB45309),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: controller.retrySelectedDate,
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB45309),
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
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
          ),
        if (controller.failedBuckets > 0 && controller.dateFilterError == null)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 0),
            child: Text(
              '有 ${controller.failedBuckets} 个日期没有读取成功，选择对应日期可再次尝试。',
              style: const TextStyle(
                fontSize: 11,
                height: 1.45,
                color: AppColors.faint,
              ),
            ),
          ),
      ],
    );
  }

  String _dateSubtitle(AlbumDateGroup group) {
    if (!group.loaded) {
      if (controller.albumLoading || controller.dateFilterLoading) {
        return '正在读取这一天的照片…';
      }
      return '尚未读取';
    }
    if (group.photoCount == 0) return '这一天没有照片';
    return '${group.photoCount} 张照片';
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static String _dateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';
}

class _DateOption extends StatelessWidget {
  const _DateOption({
    super.key,
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
    this.busy = false,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? AppColors.accentSoft : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: selected ? Colors.white : AppColors.surfaceAlt,
                    shape: BoxShape.circle,
                  ),
                  child: busy
                      ? const Padding(
                          padding: EdgeInsets.all(9),
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accent,
                          ),
                        )
                      : Icon(
                          icon,
                          size: 17,
                          color: selected ? AppColors.accent : AppColors.muted,
                        ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          height: 1.3,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          fontSize: 11,
                          height: 1.3,
                          color: AppColors.faint,
                        ),
                      ),
                    ],
                  ),
                ),
                if (selected)
                  const Icon(
                    Icons.check_circle_rounded,
                    size: 19,
                    color: AppColors.accent,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetMessage extends StatelessWidget {
  const _SheetMessage({
    required this.icon,
    required this.title,
    required this.message,
    this.busy = false,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final bool busy;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: const BoxDecoration(
              color: AppColors.surfaceAlt,
              shape: BoxShape.circle,
            ),
            child: busy
                ? const Padding(
                    padding: EdgeInsets.all(13),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.accent,
                    ),
                  )
                : Icon(icon, size: 21, color: AppColors.muted),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 12,
              height: 1.5,
              color: AppColors.faint,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(foregroundColor: AppColors.accent),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}
