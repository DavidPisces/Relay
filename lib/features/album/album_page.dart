import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_icons.dart';
import '../../app/app_theme.dart';
import '../../core/format.dart';
import '../../core/images/thumb_image.dart';
import '../../state/album_photo.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import 'date_search_sheet.dart';
import 'photo_preview_page.dart';

class AlbumPage extends StatefulWidget {
  const AlbumPage({
    super.key,
    required this.controller,
    required this.onConnectRequested,
    this.scrollOffset,
    this.active = true,
  });

  final CameraController controller;
  final VoidCallback onConnectRequested;
  final ValueNotifier<double>? scrollOffset;

  /// Whether the album tab is currently the visible one. The slow-load hint is
  /// only shown while the user can see the album.
  final bool active;

  @override
  State<AlbumPage> createState() => _AlbumPageState();
}

class _AlbumPageState extends State<AlbumPage> {
  final _scrollController = ScrollController();
  DateTime? _lastSelectedDate;
  bool _slowHintPending = false;

  /// Live tile rectangles for the drag gesture. Only mounted tiles have a
  /// context, so a paint run can never select a thumbnail that is not on
  /// screen.
  final Map<String, GlobalKey> _tileKeys = {};

  /// Pointer positions are recorded from the raw pointer stream: once a long
  /// press wins the arena, the tile's own callbacks stop reporting moves, but
  /// the page-level [Listener] keeps seeing every sample of that pointer.
  final Map<int, Offset> _pointerPositions = {};

  /// The run being painted, or null when the finger is not dragging a
  /// selection. [_paintSelected] is the value applied to every tile crossed.
  bool? _paintSelected;
  int? _paintPointer;
  Offset? _paintLastPoint;
  Timer? _paintAutoScroll;

  /// Identity of [CameraController.photos] backing [_photosById], so a drag
  /// does not rebuild the id lookup on every move event.
  List<AlbumPhoto>? _photosSource;
  Map<String, AlbumPhoto>? _photosById;

  /// Speed cap of the edge auto-scroll, in logical pixels per tick.
  static const double _paintScrollSpeed = 16;
  static const double _paintScrollZone = 64;

  @override
  void initState() {
    super.initState();
    _lastSelectedDate = widget.controller.selectedDate;
    widget.controller.addListener(_handleControllerChange);
  }

  @override
  void didUpdateWidget(covariant AlbumPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _maybeShowSlowHint();
      _fillViewportIfNeeded();
    }
  }

  /// Switching back to a tab whose content is shorter than the viewport does
  /// not emit new scroll metrics, so check once after the frame.
  void _fillViewportIfNeeded() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.active || !_scrollController.hasClients) return;
      _requestMore(_scrollController.position);
    });
  }

  @override
  void dispose() {
    _endPaint();
    widget.controller.removeListener(_handleControllerChange);
    _scrollController.dispose();
    super.dispose();
  }

  void _handleControllerChange() {
    final notifier = widget.scrollOffset;
    if (notifier != null &&
        !widget.controller.isConnected &&
        notifier.value != 0) {
      // The scrolled grid is replaced by the disconnected empty list, which
      // starts at the top; do not leave the compact title stranded.
      notifier.value = 0;
    }

    final selectedDate = widget.controller.selectedDate;
    if (selectedDate != _lastSelectedDate) {
      _lastSelectedDate = selectedDate;
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    }

    if (widget.controller.albumSlow) _slowHintPending = true;
    if (widget.active) _maybeShowSlowHint();
  }

  void _maybeShowSlowHint() {
    if (!mounted || !widget.active || !_slowHintPending) return;
    if (!widget.controller.consumeAlbumSlowHint()) {
      _slowHintPending = false;
      return;
    }
    _slowHintPending = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showAppSnack(
        context,
        '照片不全？试试按日期搜索',
        icon: const Icon(Icons.search_rounded, size: 18, color: Colors.white),
        duration: const Duration(seconds: 8),
        actionLabel: '按日期搜索',
        onAction: () => showAlbumDateSearch(context, widget.controller),
      );
    });
  }

  void _handlePhotoTap(AlbumPhoto photo) {
    final controller = widget.controller;
    if (controller.selectionMode) {
      controller.togglePhotoSelection(photo);
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) =>
            PhotoPreviewPage(photo: photo, controller: controller),
      ),
    );
  }

  void _handlePhotoLongPress(AlbumPhoto photo) {
    final controller = widget.controller;
    final wasSelecting = controller.selectionMode;
    final wasSelected = controller.isPhotoSelected(photo.id);
    if (wasSelecting) {
      // Long-pressing again inside selection mode starts a paint run: a
      // selected tile wipes the run, an unselected one fills it.
      controller.setPhotosSelection([photo], selected: !wasSelected);
    } else {
      controller.enterSelectionMode(photo);
    }
    final pointer = _pointerPositions.isEmpty
        ? null
        : _pointerPositions.keys.last;
    _beginPaint(pointer, selected: wasSelecting ? !wasSelected : true);
  }

  GlobalKey _tileKey(String photoId) =>
      _tileKeys.putIfAbsent(photoId, () => GlobalKey(debugLabel: photoId));

  void _handlePointerDown(PointerDownEvent event) {
    _pointerPositions[event.pointer] = event.position;
  }

  void _handlePointerMove(PointerMoveEvent event) {
    _pointerPositions[event.pointer] = event.position;
    if (event.pointer != _paintPointer) return;
    _paintAt(event.position);
  }

  void _handlePointerEnd(PointerEvent event) {
    _pointerPositions.remove(event.pointer);
    if (event.pointer == _paintPointer) _endPaint();
  }

  /// Starts welding the tile under the long press to the finger until it is
  /// lifted. [pointer] may be null when the press arrived outside the page's
  /// pointer stream; the selection made by the long press still stands.
  void _beginPaint(int? pointer, {required bool selected}) {
    _endPaint();
    _paintSelected = selected;
    _paintPointer = pointer;
    _paintLastPoint = pointer == null ? null : _pointerPositions[pointer];
    if (pointer == null) return;
    _paintAutoScroll = Timer.periodic(
      const Duration(milliseconds: 16),
      (_) => _autoScrollForPaint(),
    );
  }

  void _endPaint() {
    _paintAutoScroll?.cancel();
    _paintAutoScroll = null;
    _paintSelected = null;
    _paintPointer = null;
    _paintLastPoint = null;
  }

  /// Paints every tile crossed between the previous sample and [global].
  ///
  /// Samples are interpolated because a fast swipe emits far fewer move
  /// events than the finger crosses thumbnails.
  void _paintAt(Offset global) {
    final selected = _paintSelected;
    if (selected == null || !mounted) return;
    final controller = widget.controller;
    if (!controller.selectionMode) return;

    final targets = _mountedTiles(controller);
    final previous = _paintLastPoint;
    final samples = <Offset>[];
    if (previous != null && previous != global) {
      final steps = ((global - previous).distance / 12).ceil().clamp(1, 96);
      for (var step = 1; step <= steps; step++) {
        samples.add(Offset.lerp(previous, global, step / steps)!);
      }
    } else {
      // Standing still (or the first sample): re-check the tile under the
      // finger, so auto-scrolling keeps painting what slides beneath it.
      samples.add(global);
    }

    final hits = <AlbumPhoto>[];
    for (final sample in samples) {
      for (final target in targets) {
        if (!target.rect.contains(sample)) continue;
        if (hits.any((photo) => photo.id == target.photo.id)) continue;
        hits.add(target.photo);
      }
    }
    if (hits.isNotEmpty) {
      controller.setPhotosSelection(hits, selected: selected);
    }
    _paintLastPoint = global;
  }

  List<_PaintTarget> _mountedTiles(CameraController controller) {
    final photosById = _photoLookup(controller);
    final targets = <_PaintTarget>[];
    for (final entry in _tileKeys.entries) {
      final photo = photosById[entry.key];
      if (photo == null) continue;
      final context = entry.value.currentContext;
      if (context == null) continue;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize) continue;
      targets.add(
        _PaintTarget(photo, box.localToGlobal(Offset.zero) & box.size),
      );
    }
    return targets;
  }

  /// Id lookup for the current grid. The album replaces `photos` wholesale on
  /// load and filter changes but keeps the same list while selection changes,
  /// so the map survives a whole drag.
  Map<String, AlbumPhoto> _photoLookup(CameraController controller) {
    final photos = controller.photos;
    final cached = _photosById;
    if (cached != null && identical(photos, _photosSource)) return cached;
    _photosSource = photos;
    return _photosById = {for (final photo in photos) photo.id: photo};
  }

  /// Scrolls the grid while the finger rests near the top or bottom edge of
  /// the visible area, then paints whatever slid under it.
  void _autoScrollForPaint() {
    if (!mounted || _paintSelected == null || !_scrollController.hasClients) {
      return;
    }
    final pointer = _paintPointer;
    if (pointer == null) return;
    final position = _pointerPositions[pointer];
    if (position == null) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;

    final local = box.globalToLocal(position);
    final top = AppSizes.contentTopInset(context);
    final bottom = box.size.height - AppSizes.bottomNavInset(context);
    double delta = 0;
    if (local.dy < top + _paintScrollZone) {
      delta =
          -_paintScrollSpeed *
          ((top + _paintScrollZone - local.dy) / _paintScrollZone).clamp(
            0.0,
            1.0,
          );
    } else if (local.dy > bottom - _paintScrollZone) {
      delta =
          _paintScrollSpeed *
          ((local.dy - (bottom - _paintScrollZone)) / _paintScrollZone).clamp(
            0.0,
            1.0,
          );
    }
    if (delta == 0) return;

    final metrics = _scrollController.position;
    final target = (metrics.pixels + delta).clamp(
      metrics.minScrollExtent,
      metrics.maxScrollExtent,
    );
    if (target == metrics.pixels) return;
    _scrollController.jumpTo(target);
    _paintAt(position);
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) _requestMore(notification.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: _handleScrollNotification,
        child: ListenableBuilder(
          listenable: widget.controller.albumViewChanges,
          builder: (context, _) {
            final controller = widget.controller;
            // The header is overlaid on the page, so content starts at
            // `contentTopInset`; each leading sliver adds [AppSizes.albumContentTopGap] so
            // the first row keeps a little breathing room below the title bar.
            final topInset = AppSizes.contentTopInset(context);
            if (!controller.isConnected) {
              return ListView(
                padding: AppSizes.pagePadding.copyWith(
                  top: topInset + AppSizes.albumContentTopGap,
                  bottom: AppSizes.bottomNavInset(context) + 16,
                ),
                children: [
                  _AlbumEmptyState(
                    title: '尚未连接相机',
                    message: '让手机加入相机的 DIRECT-xxxx Wi-Fi，连接后即可浏览最近拍摄的照片。',
                    actionLabel: '去连接',
                    onAction: widget.onConnectRequested,
                    hint: '手机提示「无互联网连接」时，请选择保持连接。',
                  ),
                  const SizedBox(height: 16),
                ],
              );
            }

            // A raw pointer listener sits above the scroll view so a
            // press-and-drag that begins on a thumbnail can keep painting
            // selection across the grid; the tiles' own gesture callbacks
            // stop at the long press.
            return Listener(
              onPointerDown: _handlePointerDown,
              onPointerMove: _handlePointerMove,
              onPointerUp: _handlePointerEnd,
              onPointerCancel: _handlePointerEnd,
              child: RefreshIndicator(
                color: AppColors.accent,
                backgroundColor: Colors.white,
                edgeOffset: topInset,
                onRefresh: controller.refreshAlbum,
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const AlwaysScrollableScrollPhysics(
                    parent: BouncingScrollPhysics(),
                  ),
                  slivers: [
                    SliverToBoxAdapter(child: SizedBox(height: topInset)),
                    if (controller.selectionMode)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          18,
                          AppSizes.albumContentTopGap,
                          18,
                          0,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: _SelectionBar(controller: controller),
                        ),
                      ),
                    if (controller.hasDateFilter)
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          controller.selectionMode
                              ? 10
                              : AppSizes.albumContentTopGap,
                          18,
                          0,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: _DateFilterBar(controller: controller),
                        ),
                      ),
                    if (controller.photos.isEmpty &&
                        (controller.albumLoading ||
                            controller.dateFilterLoading))
                      _skeletonGrid(compact: controller.hasDateFilter),
                    if (controller.photos.isEmpty &&
                        !controller.albumLoading &&
                        !controller.dateFilterLoading)
                      _emptySliver(controller),
                    if (controller.photos.isNotEmpty) _gridSliver(controller),
                    if (controller.dateFilterError != null &&
                        controller.photos.isNotEmpty)
                      _dateWarningSliver(controller),
                    if (controller.failedBuckets > 0 &&
                        !controller.albumLoading &&
                        controller.photos.isNotEmpty)
                      _warningSliver(controller),
                    if (controller.albumHasMore &&
                        !controller.hasDateFilter &&
                        controller.photos.isNotEmpty)
                      SliverToBoxAdapter(
                        child: _LoadMoreFooter(
                          loading: controller.loadingMoreBuckets,
                          onPressed: controller.loadMoreBuckets,
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: AppSizes.bottomNavInset(context) + 24,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    final notifier = widget.scrollOffset;
    if (notifier != null && notification.depth == 0) {
      final pixels = notification.metrics.pixels;
      notifier.value = pixels < 0 ? 0 : pixels;
    }
    if (notification.depth == 0) _requestMore(notification.metrics);
    return false;
  }

  /// Loads the next page of date folders slightly before the end of the grid.
  /// `extentAfter` is also 0 when the content is shorter than the viewport, so
  /// a card with only a few photos keeps filling itself.
  void _requestMore(ScrollMetrics metrics) {
    // Paging only while the grid is visible: an inactive tab in the
    // IndexedStack must not drain the camera in the background.
    if (!widget.active) return;
    final controller = widget.controller;
    if (!controller.isConnected ||
        controller.hasDateFilter ||
        controller.photos.isEmpty ||
        !controller.albumHasMore ||
        controller.albumLoading ||
        controller.loadingMoreBuckets) {
      return;
    }
    if (metrics.extentAfter > 600) return;
    unawaited(controller.loadMoreBuckets());
  }

  Widget _gridSliver(CameraController controller) {
    final compactTop = controller.selectionMode || controller.hasDateFilter;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        18,
        compactTop ? 10 : AppSizes.albumContentTopGap,
        18,
        0,
      ),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          const spacing = 12.0;
          final itemWidth = (constraints.crossAxisExtent - spacing) / 2;
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: spacing,
              mainAxisExtent: itemWidth + 48,
            ),
            delegate: SliverChildBuilderDelegate((context, index) {
              final photo = controller.photos[index];
              return KeyedSubtree(
                key: _tileKey(photo.id),
                child: _PhotoTile(
                  photo: photo,
                  selectionMode: controller.selectionMode,
                  selected: controller.isPhotoSelected(photo.id),
                  onTap: () => _handlePhotoTap(photo),
                  onLongPress: () => _handlePhotoLongPress(photo),
                ),
              );
            }, childCount: controller.photos.length),
          );
        },
      ),
    );
  }

  Widget _skeletonGrid({bool compact = false}) {
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        18,
        compact ? 10 : AppSizes.albumContentTopGap,
        18,
        0,
      ),
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          const spacing = 12.0;
          final itemWidth = (constraints.crossAxisExtent - spacing) / 2;
          return SliverGrid(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 14,
              crossAxisSpacing: spacing,
              mainAxisExtent: itemWidth + 48,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, index) => const _SkeletonTile(),
              childCount: 4,
            ),
          );
        },
      ),
    );
  }

  Widget _emptySliver(CameraController controller) {
    if (controller.hasDateFilter) {
      final date = formatDate(controller.selectedDate!);
      final failure = controller.dateFilterError;
      return SliverPadding(
        padding: const EdgeInsets.fromLTRB(
          18,
          AppSizes.albumContentTopGap,
          18,
          0,
        ),
        sliver: SliverToBoxAdapter(
          child: _AlbumEmptyState(
            title: failure != null ? '这一天读取失败' : '$date 没有照片',
            message: failure ?? '这一天的照片可能还没读取完，或相机里这一天没有照片。可以换一个日期，或查看全部日期。',
            actionLabel: failure != null ? '重试' : '查看全部日期',
            onAction: failure != null
                ? controller.retrySelectedDate
                : controller.clearAlbumDateFilter,
            hint: '点右上角日历可以切换日期。',
          ),
        ),
      );
    }

    final failure = controller.albumError;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        18,
        AppSizes.albumContentTopGap,
        18,
        0,
      ),
      sliver: SliverToBoxAdapter(
        child: _AlbumEmptyState(
          title: failure != null ? '相册读取失败' : '相机里还没有照片',
          message: failure ?? '拍摄后回到这里下拉刷新，就能看到相机里的照片。',
          actionLabel: failure != null ? '重新读取' : '刷新相册',
          onAction: controller.refreshAlbum,
          hint: controller.isConnected ? '照片很多时，可以点右上角日历按日期查看。' : null,
        ),
      ),
    );
  }

  Widget _dateWarningSliver(CameraController controller) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
      sliver: SliverToBoxAdapter(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 16,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  controller.dateFilterError!,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: Color(0xFFB45309),
                  ),
                ),
              ),
              AppTextButton(
                label: '重试',
                color: const Color(0xFFB45309),
                onPressed: controller.retrySelectedDate,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _warningSliver(CameraController controller) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 0),
      sliver: SliverToBoxAdapter(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
          decoration: BoxDecoration(
            color: const Color(0xFFFFFBEB),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 16,
                color: Color(0xFFD97706),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '有 ${controller.failedBuckets} 个日期没有读取成功',
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: Color(0xFFB45309),
                  ),
                ),
              ),
              AppTextButton(
                label: '重试',
                color: const Color(0xFFB45309),
                onPressed: controller.refreshAlbum,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One on-screen thumbnail and its global bounds, sampled by the drag gesture.
class _PaintTarget {
  const _PaintTarget(this.photo, this.rect);

  final AlbumPhoto photo;
  final Rect rect;
}

class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final allSelected =
        controller.photos.isNotEmpty &&
        controller.selectedCount == controller.photos.length;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F111111),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(
            Icons.checklist_rounded,
            size: 17,
            color: AppColors.accent,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              controller.selectedCount == 0
                  ? '点按照片，或按住拖动多选'
                  : '已选择 ${controller.selectedCount} 张',
              style: const TextStyle(
                fontSize: 12,
                height: 1.3,
                color: AppColors.body,
              ),
            ),
          ),
          AppTextButton(
            label: allSelected ? '取消全选' : '全选',
            color: AppColors.accent,
            onPressed: allSelected
                ? controller.clearPhotoSelection
                : controller.selectAllPhotos,
          ),
        ],
      ),
    );
  }
}

class _DateFilterBar extends StatelessWidget {
  const _DateFilterBar({required this.controller});

  final CameraController controller;

  @override
  Widget build(BuildContext context) {
    final date = controller.selectedDate!;
    final loading = controller.dateFilterLoading;
    return Container(
      key: const ValueKey('album-date-filter-bar'),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F111111),
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          const Icon(
            Icons.calendar_month_rounded,
            size: 16,
            color: AppColors.accent,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '仅看 ${formatDate(date)} · ${controller.photos.length} 张',
              key: const ValueKey('album-date-filter-label'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                height: 1.3,
                fontWeight: FontWeight.w600,
                color: AppColors.accent,
              ),
            ),
          ),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6),
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: AppColors.accent,
                ),
              ),
            ),
          AppTextButton(
            key: const ValueKey('album-date-filter-change'),
            label: '换日期',
            color: AppColors.accent,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            onPressed: () => showAlbumDateSearch(context, controller),
          ),
          CircleIconButton(
            key: const ValueKey('album-date-filter-clear'),
            icon: Icons.close_rounded,
            tooltip: '查看全部日期',
            onPressed: controller.clearAlbumDateFilter,
            size: 30,
            iconSize: 16,
            foregroundColor: AppColors.accent,
            backgroundColor: Colors.transparent,
            borderColor: Colors.transparent,
          ),
        ],
      ),
    );
  }
}

class _PhotoTile extends StatelessWidget {
  const _PhotoTile({
    required this.photo,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final AlbumPhoto photo;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final preview = photo.preview;
    final semanticsLabel = selectionMode
        ? '照片 ${photo.filename}，${selected ? '已选择' : '未选择'}，点按切换选择'
        : '照片 ${photo.filename}，点按预览原图';
    return Semantics(
      button: true,
      selected: selectionMode ? selected : null,
      label: semanticsLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: preview == null
                        ? const _ThumbPlaceholder(
                            icon: Icons.image_not_supported_outlined,
                          )
                        : Image(
                            image: thumbImageFor(
                              id: photo.id,
                              profile: preview.profile,
                              url: preview.url,
                            ),
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.low,
                            loadingBuilder: (context, child, progress) {
                              if (progress == null) return child;
                              return const _ThumbPlaceholder();
                            },
                            errorBuilder: (context, error, stackTrace) {
                              return const _ThumbPlaceholder(
                                icon: Icons.image_not_supported_outlined,
                              );
                            },
                          ),
                  ),
                  IgnorePointer(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected
                              ? AppColors.accent
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                  ),
                  if (selectionMode)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        width: 23,
                        height: 23,
                        decoration: BoxDecoration(
                          color: selected ? AppColors.accent : Colors.white,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected
                                ? AppColors.accent
                                : AppColors.switchOff,
                            width: 1.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x22000000),
                              blurRadius: 4,
                              offset: Offset(0, 1),
                            ),
                          ],
                        ),
                        child: selected
                            ? const Icon(
                                Icons.check_rounded,
                                size: 15,
                                color: Colors.white,
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              photo.stem,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                height: 1.2,
                color: AppColors.body,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              photo.metaLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                height: 1.3,
                color: AppColors.faint,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonTile extends StatelessWidget {
  const _SkeletonTile();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.thumbBackdrop,
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        const SizedBox(height: 8),
        const AppSkeleton(height: 12, width: 76, radius: 4),
        const SizedBox(height: 6),
        const AppSkeleton(height: 10, width: 112, radius: 4),
      ],
    );
  }
}

class _ThumbPlaceholder extends StatelessWidget {
  const _ThumbPlaceholder({this.icon});

  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.thumbBackdrop,
      child: icon == null
          ? null
          : Center(child: Icon(icon, size: 22, color: const Color(0xFFC4C7CE))),
    );
  }
}

/// Footer shown while more date folders are waiting on the camera.
class _LoadMoreFooter extends StatelessWidget {
  const _LoadMoreFooter({required this.loading, required this.onPressed});

  final bool loading;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: const ValueKey('album-load-more'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
      child: Center(
        child: loading
            ? const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 13,
                    height: 13,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: AppColors.faint,
                    ),
                  ),
                  SizedBox(width: 8),
                  Text(
                    '正在读取更早的照片…',
                    style: TextStyle(fontSize: 11, color: AppColors.faint),
                  ),
                ],
              )
            : AppTextButton(
                label: '加载更早的照片',
                color: AppColors.accent,
                height: 36,
                onPressed: onPressed,
              ),
      ),
    );
  }
}

class _AlbumEmptyState extends StatelessWidget {
  const _AlbumEmptyState({
    required this.title,
    required this.message,
    required this.actionLabel,
    required this.onAction,
    this.hint,
  });

  final String title;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 30, 20, 24),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 100,
            height: 100,
            decoration: const BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
            ),
            child: const Center(child: CameraGlyph(size: 62)),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              height: 1.3,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              height: 1.6,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: PrimaryButton(label: actionLabel, onPressed: onAction),
          ),
          if (hint != null) ...[
            const SizedBox(height: 12),
            Text(
              hint!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                height: 1.5,
                color: AppColors.faint,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
