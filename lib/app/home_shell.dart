import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import '../core/format.dart';
import '../features/album/album_page.dart';
import '../features/album/date_search_sheet.dart';
import '../features/album/download_flow.dart';
import '../features/connect/connect_page.dart';
import '../features/device/device_switcher_sheet.dart';
import '../features/download/download_page.dart';
import '../features/settings/settings_page.dart';
import '../state/camera_controller.dart';
import '../widgets/app_floating_tab_bar.dart';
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
      type: AppSnackType.error,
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

  /// True while the connect tab is showing the poster carousel. The header
  /// then floats directly on the photo: no white backdrop, light glyphs.
  bool get _showsPoster =>
      _index == 0 &&
      widget.controller.isConnected &&
      widget.controller.photos.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    return Scaffold(
      key: const ValueKey('shell-scaffold'),
      backgroundColor: Colors.white,
      body: Stack(
        fit: StackFit.expand,
        children: [
          IndexedStack(
            key: const ValueKey('home-pages'),
            index: _index,
            children: [
              ConnectPage(
                controller: widget.controller,
                onBrowseAll: () => _selectTab(1),
              ),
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
          // The header band uses ProgressiveBlur; every other chrome surface
          // in the shell is plain Material. The poster tab draws its own
          // graduated blur inside the photo, so the band would double up.
          Positioned.fill(
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final onPoster = _showsPoster;
                return AnnotatedRegion<SystemUiOverlayStyle>(
                  value:
                      (onPoster
                              ? SystemUiOverlayStyle.light
                              : SystemUiOverlayStyle.dark)
                          .copyWith(
                            statusBarColor: Colors.transparent,
                            systemNavigationBarColor: Colors.white,
                            systemNavigationBarIconBrightness: Brightness.dark,
                          ),
                  child: Stack(
                    children: [
                      if (!onPoster)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: HeaderBackdrop(
                            solidHeight:
                                statusBarHeight + AppSizes.headerHeight,
                            fadeHeight: 16,
                          ),
                        ),
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        child: _AppHeader(
                          index: _index,
                          controller: widget.controller,
                          onPoster: onPoster,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            // The bar changes material when the poster is behind it, so it
            // has to listen to the same state the header does.
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) => _AppNav(
                index: _index,
                onSelected: _selectTab,
                controller: widget.controller,
                overPhoto: _showsPoster,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppHeader extends StatelessWidget {
  const _AppHeader({
    required this.index,
    required this.controller,
    required this.onPoster,
  });

  final int index;
  final CameraController controller;

  /// The connect tab is showing the poster, so the header floats on a photo.
  final bool onPoster;

  static const _titles = ['连接', '相册', '设置'];

  Color get _ink => onPoster ? Colors.white : AppColors.ink;

  Color get _faint =>
      onPoster ? Colors.white.withValues(alpha: 0.78) : AppColors.faint;

  /// The saved camera's state, compressed into the one line the header can
  /// afford now that the device card is gone.
  String _deviceStatus() {
    final camera = controller.activeCamera;
    if (camera == null) return '管理并连接你的相机';
    final suffix = camera.ssid.isEmpty ? '' : ' · Wi-Fi ${camera.ssid}';
    if (controller.connectionLost ||
        controller.phase == ConnectionPhase.error) {
      return '连接已断开$suffix';
    }
    if (controller.isConnected) return '已连接$suffix';
    if (controller.isConnecting || controller.isPairing) {
      return '正在连接…$suffix';
    }
    return '已保存$suffix';
  }

  Color get _statusDot {
    if (controller.connectionLost || controller.phase == ConnectionPhase.error) {
      return AppColors.red;
    }
    if (controller.isConnected) return AppColors.green;
    if (controller.isConnecting || controller.isPairing) {
      return AppColors.accent;
    }
    return const Color(0xFFD99A28);
  }

  String _subtitle() {
    switch (index) {
      case 0:
        return _deviceStatus();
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
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Padding(
        key: const ValueKey('app-header'),
        padding: EdgeInsets.only(
          top: statusBarHeight,
          left: AppSizes.pageHorizontalPadding,
          right: AppSizes.pageHorizontalPadding,
        ),
        child: SizedBox(
          height: AppSizes.headerHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(child: _buildContent()),
              const SizedBox(width: 8),
              ..._actions(context),
            ],
          ),
        ),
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
      // Pin the title and its status line to one left edge when the action
      // row is narrower than the available width.
      textAlign: TextAlign.left,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _headerTitle(),
          const SizedBox(height: 3),
          _subtitleLine(),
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

  /// The status line. On the connect tab a coloured dot leads the saved
  /// camera's state, which is the only place that state is shown now.
  Widget _subtitleLine() {
    final text = Text(
      _subtitle(),
      key: const ValueKey('header-subtitle'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.left,
      style: TextStyle(fontSize: 11, height: 1.2, color: _faint),
    );
    if (index != 0 || !controller.hasCameras) return text;
    final dot = _statusDot;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          key: const ValueKey('header-status-dot'),
          width: 6,
          height: 6,
          decoration: BoxDecoration(
            color: dot,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(color: dot.withValues(alpha: 0.22), spreadRadius: 3),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Flexible(child: text),
      ],
    );
  }

  String _titleText() {
    if (index == 0 && controller.hasCameras) return controller.deviceDisplayName;
    return _titles[index];
  }

  Widget _headerTitle() {
    return Text(
      _titleText(),
      key: const ValueKey('header-title'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 30,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        height: 1.1,
        color: _ink,
        shadows: onPoster
            ? const [Shadow(color: Color(0x33000000), blurRadius: 12)]
            : null,
      ),
    );
  }

  List<Widget> _actions(BuildContext context) {
    if (index == 0) {
      final camera = controller.activeCamera;
      // With a saved camera the sheet is the single device entry: switching,
      // reconnecting, re-pairing, forgetting and copying the Wi-Fi name all
      // live there. Without one, the plus still starts pairing.
      if (camera == null) {
        return [
          CircleIconButton(
            key: const ValueKey('header-device-switcher'),
            icon: Icons.add_rounded,
            tooltip: '添加相机',
            size: AppSizes.headerActionSize,
            onPressed: () => showDeviceSwitcher(context, controller),
            foregroundColor: onPoster ? Colors.white : null,
            backgroundColor: onPoster ? const Color(0x4D141414) : null,
            borderColor: onPoster ? const Color(0x45FFFFFF) : null,
          ),
        ];
      }
      return [
        CircleIconButton(
          key: const ValueKey('header-device-more'),
          icon: Icons.more_horiz_rounded,
          tooltip: '设备操作',
          size: AppSizes.headerActionSize,
          onPressed: () => showDeviceActions(context, controller, camera),
          foregroundColor: onPoster ? Colors.white : null,
          backgroundColor: onPoster ? const Color(0x4D141414) : null,
          borderColor: onPoster ? const Color(0x45FFFFFF) : null,
        ),
      ];
    }
    if (index != 1) return const [];

    if (controller.selectionMode) {
      return [
        CircleIconButton(
          key: const ValueKey('header-cancel-selection'),
          icon: Icons.close_rounded,
          tooltip: '取消选择',
          size: AppSizes.headerActionSize,
          onPressed: controller.exitSelectionMode,
        ),
        const SizedBox(width: 8),
        CircleIconButton(
          key: const ValueKey('header-download-selection'),
          icon: Icons.download_rounded,
          tooltip: '下载所选照片',
          size: AppSizes.headerActionSize,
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
          size: AppSizes.headerActionSize,
          onPressed: () => showAlbumDateSearch(context, controller),
        ),
        const SizedBox(width: 8),
      ],
      CircleIconButton(
        key: const ValueKey('header-downloads'),
        icon: Icons.download_for_offline_outlined,
        tooltip: '下载进度',
        size: AppSizes.headerActionSize,
        badgeCount: controller.pendingDownloadCount,
        onPressed: () => _openDownloads(context),
      ),
      if (controller.isConnected) ...[
        const SizedBox(width: 8),
        CircleIconButton(
          key: const ValueKey('header-refresh'),
          icon: Icons.refresh_rounded,
          tooltip: '刷新相册',
          size: AppSizes.headerActionSize,
          busy: controller.albumLoading,
          onPressed: controller.albumLoading ? null : controller.refreshAlbum,
        ),
        const SizedBox(width: 8),
        CircleIconButton(
          key: const ValueKey('header-select'),
          icon: Icons.checklist_rounded,
          tooltip: '多选照片',
          size: AppSizes.headerActionSize,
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

class _AppNav extends StatelessWidget implements PreferredSizeWidget {
  const _AppNav({
    required this.index,
    required this.onSelected,
    required this.controller,
    required this.overPhoto,
  });

  final int index;
  final ValueChanged<int> onSelected;
  final CameraController controller;

  /// The poster tab floats the bar on a photo, so the frost switches to white
  /// ink and a lighter tint.
  final bool overPhoto;

  @override
  Size get preferredSize => Size.fromHeight(
    AppSizes.floatingNavTopGap +
        AppSizes.floatingNavHeight +
        AppSizes.floatingNavBottomGap,
  );

  @override
  Widget build(BuildContext context) {
    // The labels are an appearance preference, so only the bar listens for
    // settings changes instead of rebuilding the whole shell.
    return ListenableBuilder(
      listenable: controller.settingsViewChanges,
      builder: (context, _) => AppFloatingTabBar(
        key: const ValueKey('bottom-nav'),
        selectedIndex: index,
        onSelected: onSelected,
        overPhoto: overPhoto,
        showLabels: controller.showTabLabels,
        tabs: [
          AppTabItem(
            key: const ValueKey('nav-connect'),
            label: '连接',
            iconBuilder: (color) => CameraGlyph(
              size: 23,
              color: color,
              variant: CameraGlyphVariant.navigation,
            ),
          ),
          AppTabItem(
            key: const ValueKey('nav-album'),
            label: '相册',
            iconBuilder: (color) => AlbumGlyph(size: 23, color: color),
          ),
          AppTabItem(
            key: const ValueKey('nav-settings'),
            label: '设置',
            iconBuilder: (color) => SettingsGlyph(size: 23, color: color),
          ),
        ],
      ),
    );
  }
}
