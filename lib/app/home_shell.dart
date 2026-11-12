import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../core/format.dart';
import '../features/album/album_page.dart';
import '../features/album/date_search_sheet.dart';
import '../features/album/download_flow.dart';
import '../features/connect/connect_page.dart';
import '../features/device/device_switcher_sheet.dart';
import '../features/download/download_page.dart';
import '../features/settings/settings_page.dart';
import '../state/camera_controller.dart';
import '../widgets/app_widgets.dart';
import 'app_icons.dart';
import 'app_theme.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final CameraController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  late int _index = _readInitialTab();
  final List<ValueNotifier<double>> _scrollOffsets = List.generate(
    3,
    (_) => ValueNotifier<double>(0),
  );
  int _lastConnectionLostSerial = 0;

  /// The shell owns the watchdog timer so it is always cancelled with the
  /// widget tree; the controller only answers a single reachability probe.
  static const Duration _watchdogInterval = Duration(seconds: 10);
  Timer? _watchdogTimer;
  bool _watchdogInFlight = false;

  @override
  void initState() {
    super.initState();
    _lastConnectionLostSerial = widget.controller.connectionLostSerial;
    widget.controller.addListener(_handleControllerChanged);
    _syncWatchdog();
  }

  @override
  void didUpdateWidget(covariant HomeShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.controller, widget.controller)) return;
    oldWidget.controller.removeListener(_handleControllerChanged);
    widget.controller.addListener(_handleControllerChanged);
    _lastConnectionLostSerial = widget.controller.connectionLostSerial;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _syncWatchdog();
  }

  @override
  void dispose() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    widget.controller.removeListener(_handleControllerChanged);
    for (final notifier in _scrollOffsets) {
      notifier.dispose();
    }
    super.dispose();
  }

  /// Shows one reconnect prompt when the watchdog or a failed request notices
  /// that the camera went away, wherever the user is in the app.
  void _handleControllerChanged() {
    _syncWatchdog();
    final serial = widget.controller.connectionLostSerial;
    if (serial == _lastConnectionLostSerial) return;
    _lastConnectionLostSerial = serial;
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _promptReconnect());
  }

  void _syncWatchdog() {
    if (!mounted) return;
    if (!widget.controller.isConnected) {
      _watchdogTimer?.cancel();
      _watchdogTimer = null;
      return;
    }
    _watchdogTimer ??= Timer(_watchdogInterval, () {
      _watchdogTimer = null;
      unawaited(_runWatchdog());
    });
  }

  Future<void> _runWatchdog() async {
    if (!mounted || !widget.controller.isConnected || _watchdogInFlight) return;
    _watchdogInFlight = true;
    try {
      await widget.controller.verifyConnection();
    } finally {
      _watchdogInFlight = false;
    }
    if (!mounted) return;
    _syncWatchdog();
  }

  void _promptReconnect() {
    if (!mounted) return;
    showAppSnack(
      context,
      '与相机的连接已断开，请重新连接',
      type: GlassToastType.error,
      icon: const Icon(Icons.wifi_off_rounded, size: 18, color: Colors.white),
      duration: const Duration(seconds: 10),
      actionLabel: '重新连接',
      onAction: () => unawaited(widget.controller.reconnect()),
    );
  }

  int _readInitialTab() {
    if (!kIsWeb) return 0;
    return switch (Uri.base.queryParameters['tab']) {
      'album' => 1,
      'settings' => 2,
      _ => 0,
    };
  }

  void _selectTab(int index) {
    if (_index == index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    return GlassScaffold(
      key: const ValueKey('shell-scaffold'),
      backgroundColor: Colors.white,
      statusBarStyle: GlassStatusBarStyle.dark,
      // The header band below provides the graduated blur; the scaffold's own
      // top edge fade would blur it a second time.
      topEdgeFade: false,
      appBar: _AppHeader(index: _index, controller: widget.controller),
      bottomBar: _GlassNav(index: _index, onSelected: _selectTab),
      body: Stack(
        fit: StackFit.expand,
        children: [
          IndexedStack(
            key: const ValueKey('home-pages'),
            index: _index,
            children: [
              ConnectPage(controller: widget.controller),
              AlbumPage(
                controller: widget.controller,
                onConnectRequested: () => _selectTab(0),
                scrollOffset: _scrollOffsets[1],
                active: _index == 1,
              ),
              SettingsPage(
                controller: widget.controller,
                scrollOffset: _scrollOffsets[2],
              ),
            ],
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: GlassHeaderBackdrop(
              solidHeight: statusBarHeight + AppSizes.headerHeight,
            ),
          ),
        ],
      ),
    );
  }
}

class _AppHeader extends StatelessWidget {
  const _AppHeader({required this.index, required this.controller});

  final int index;
  final CameraController controller;

  static const _titles = ['连接', '相册', '设置'];
  static const _buttonBackground = Color(0xB8FFFFFF);

  String _subtitle() {
    switch (index) {
      case 0:
        if (controller.isPairing) {
          return controller.pairingMessage ?? '正在配对相机…';
        }
        if (controller.connectionLost) return '连接已断开，请重新连接';
        if (!controller.isConnected && controller.isPaired) {
          return '已添加 · 未连接';
        }
        return switch (controller.phase) {
          ConnectionPhase.idle => '未连接',
          ConnectionPhase.connecting => '正在连接相机…',
          ConnectionPhase.connected => '已连接',
          ConnectionPhase.error => '连接失败，请重试',
        };
      case 1:
        if (controller.selectionMode) {
          return controller.selectedCount == 0
              ? '点按照片选择要下载的照片'
              : '已选择 ${controller.selectedCount} 张照片';
        }
        final selectedDate = controller.selectedDate;
        if (selectedDate != null) {
          final date = formatDate(selectedDate);
          if (controller.dateFilterLoading) return '正在读取 $date 的照片…';
          return '$date · ${controller.photos.length} 张';
        }
        final loading = controller.albumLoading;
        return switch (true) {
          _ when loading && controller.totalBuckets > 0 =>
            '正在扫描相机相册 · ${controller.loadedBuckets}/${controller.totalBuckets} 个日期',
          _ when loading => '正在扫描相机相册…',
          _ when controller.albumError != null => '相册读取失败 · 下拉可重试',
          _ when !controller.isConnected => '连接后可浏览相机照片',
          _ when controller.photos.isEmpty => '已索引 · 相机里还没有照片',
          _ => '已索引 ${controller.photos.length} 张照片',
        };
      default:
        return '传输质量与连接设置';
    }
  }

  void _openDownloads(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => DownloadPage(controller: controller),
      ),
    );
  }

  Future<void> _downloadSelected(BuildContext context) {
    return startPhotoDownloadFlow(
      context,
      controller,
      controller.selectedPhotos,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => GlassAppBar(
        key: const ValueKey('glass-header'),
        toolbarHeight: AppSizes.headerHeight,
        centerTitle: false,
        padding: const EdgeInsets.fromLTRB(18, 0, 10, 0),
        title: _buildContent(),
        actions: _actions(context),
      ),
    );
  }

  Widget _buildContent() {
    final showProgress =
        index == 1 && controller.albumLoading && !controller.selectionMode;
    final totalBuckets = controller.totalBuckets;
    final progress = totalBuckets > 0
        ? (controller.loadedBuckets / totalBuckets).clamp(0.0, 1.0).toDouble()
        : null;

    return DefaultTextStyle.merge(
      // GlassAppBar styles its title slot with `textAlign: center`; merge an
      // explicit start alignment so the title and its status line share one
      // left edge.
      textAlign: TextAlign.left,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _headerTitle(),
          const SizedBox(height: 3),
          Text(
            _subtitle(),
            key: const ValueKey('header-subtitle'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.left,
            style: const TextStyle(
              fontSize: 11,
              height: 1.2,
              color: AppColors.faint,
            ),
          ),
          if (showProgress) ...[
            const SizedBox(height: 6),
            _HeaderProgress(
              key: const ValueKey('header-album-progress'),
              value: progress,
            ),
          ],
        ],
      ),
    );
  }

  String _titleText() {
    if (index == 0 && controller.isConnected) {
      return controller.cameraTitle;
    }
    return _titles[index];
  }

  Widget _headerTitle() {
    return Text(
      _titleText(),
      key: const ValueKey('header-title'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        height: 1.1,
        color: AppColors.ink,
      ),
    );
  }

  List<Widget> _actions(BuildContext context) {
    if (index == 0) {
      return [
        if (controller.isConnected) ...[
          CircleIconButton(
            key: const ValueKey('header-disconnect'),
            icon: Icons.link_off_rounded,
            tooltip: '断开连接',
            backgroundColor: _buttonBackground,
            foregroundColor: AppColors.ink,
            frosted: true,
            onPressed: controller.disconnect,
          ),
          const SizedBox(width: 8),
        ],
        CircleIconButton(
          key: const ValueKey('header-device-switcher'),
          icon: Icons.add_rounded,
          tooltip: controller.hasCameras ? '切换或添加相机' : '添加相机',
          backgroundColor: _buttonBackground,
          foregroundColor: AppColors.ink,
          frosted: true,
          onPressed: () => showDeviceSwitcher(context, controller),
        ),
      ];
    }
    if (index != 1) return const [];

    const foreground = AppColors.ink;
    const background = _buttonBackground;

    if (controller.selectionMode) {
      return [
        CircleIconButton(
          key: const ValueKey('header-cancel-selection'),
          icon: Icons.close_rounded,
          tooltip: '取消选择',
          backgroundColor: background,
          foregroundColor: foreground,
          frosted: true,
          onPressed: controller.exitSelectionMode,
        ),
        const SizedBox(width: 8),
        CircleIconButton(
          key: const ValueKey('header-download-selection'),
          icon: Icons.download_rounded,
          tooltip: '下载所选照片',
          backgroundColor: background,
          foregroundColor: foreground,
          frosted: true,
          onPressed: controller.selectedCount == 0
              ? null
              : () => _downloadSelected(context),
        ),
      ];
    }

    return [
      if (controller.isConnected) ...[
        CircleIconButton(
          key: const ValueKey('header-date-search'),
          icon: Icons.calendar_month_rounded,
          tooltip: '按日期查看',
          backgroundColor: background,
          foregroundColor: foreground,
          frosted: true,
          onPressed: () => showAlbumDateSearch(context, controller),
        ),
        const SizedBox(width: 8),
      ],
      CircleIconButton(
        key: const ValueKey('header-downloads'),
        icon: Icons.download_for_offline_outlined,
        tooltip: '下载进度',
        badgeCount: controller.pendingDownloadCount,
        backgroundColor: background,
        foregroundColor: foreground,
        frosted: true,
        onPressed: () => _openDownloads(context),
      ),
      if (controller.isConnected) ...[
        const SizedBox(width: 8),
        CircleIconButton(
          key: const ValueKey('header-refresh'),
          icon: Icons.refresh_rounded,
          tooltip: '刷新相册',
          busy: controller.albumLoading,
          backgroundColor: background,
          foregroundColor: foreground,
          frosted: true,
          onPressed: controller.albumLoading ? null : controller.refreshAlbum,
        ),
        const SizedBox(width: 8),
        CircleIconButton(
          key: const ValueKey('header-select'),
          icon: Icons.checklist_rounded,
          tooltip: '多选照片',
          backgroundColor: background,
          foregroundColor: foreground,
          frosted: true,
          onPressed: controller.photos.isEmpty
              ? null
              : () => controller.enterSelectionMode(),
        ),
      ],
    ];
  }
}

/// Compact album-load progress shown under the header subtitle.
class _HeaderProgress extends StatelessWidget {
  const _HeaderProgress({super.key, required this.value});

  /// `0..1`, or null while the total number of date buckets is unknown.
  final double? value;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    return Semantics(
      label: '相册加载进度',
      value: value == null ? null : '${(value * 100).round()}%',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          width: 64,
          height: 3,
          child: LinearProgressIndicator(
            value: value,
            minHeight: 3,
            backgroundColor: AppColors.lineStrong,
            color: AppColors.accent,
          ),
        ),
      ),
    );
  }
}

class _GlassNav extends StatelessWidget {
  const _GlassNav({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    return GlassTabBar.bottom(
      key: const ValueKey('bottom-nav'),
      selectedIndex: index,
      onTabSelected: onSelected,
      tabs: [
        GlassTab(
          label: '连接',
          icon: KeyedSubtree(
            key: const ValueKey('nav-connect'),
            child: const CameraGlyph(
              size: 23,
              color: AppColors.faint,
              variant: CameraGlyphVariant.navigation,
            ),
          ),
          activeIcon: const CameraGlyph(
            size: 23,
            color: AppColors.accent,
            variant: CameraGlyphVariant.navigation,
          ),
        ),
        GlassTab(
          label: '相册',
          icon: KeyedSubtree(
            key: const ValueKey('nav-album'),
            child: const AlbumGlyph(size: 23, color: AppColors.faint),
          ),
          activeIcon: const AlbumGlyph(size: 23, color: AppColors.accent),
        ),
        GlassTab(
          label: '设置',
          icon: KeyedSubtree(
            key: const ValueKey('nav-settings'),
            child: const SettingsGlyph(size: 23, color: AppColors.faint),
          ),
          activeIcon: const SettingsGlyph(size: 23, color: AppColors.accent),
        ),
      ],
    );
  }
}
