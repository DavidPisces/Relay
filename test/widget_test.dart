import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/features/album/album_page.dart';
import 'package:iem_app/features/connect/connect_page.dart';
import 'package:iem_app/features/download/download_page.dart';
import 'package:iem_app/features/settings/settings_page.dart';
import 'package:iem_app/main.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'test_helpers.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: buildAppTheme(),
    debugShowCheckedModeBanner: false,
    home: Scaffold(backgroundColor: Colors.white, body: child),
  );
}

Future<void> _phoneSize(WidgetTester tester) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
}

/// Scrolls [finder] into the built part of the settings list. `ListView` only
/// builds what is near the viewport, so a plain `find.text` can come up empty
/// for rows further down.
Future<void> _scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

/// Top padding of the album's photo grid, i.e. the gap under the header.
double _albumGridTopPadding(WidgetTester tester) {
  final grid = find.descendant(
    of: find.byType(AlbumPage),
    matching: find.byType(SliverGrid),
  );
  final padded = find
      .ancestor(of: grid, matching: find.byType(SliverPadding))
      .first;
  final sliver = tester.widget<SliverPadding>(padded);
  return (sliver.padding as EdgeInsets).top;
}

String _headerTitle(WidgetTester tester) {
  return tester.widget<Text>(find.byKey(const ValueKey('header-title'))).data!;
}

String _headerSubtitle(WidgetTester tester) {
  return tester
      .widget<Text>(find.byKey(const ValueKey('header-subtitle')))
      .data!;
}

double? _headerTitleSize(WidgetTester tester) {
  return tester
      .widget<Text>(find.byKey(const ValueKey('header-title')))
      .style
      ?.fontSize;
}

/// Connects successfully, then fails every watchdog ping so the connection
/// watchdog can be exercised without wall-clock waits.
class _PingFailingClient extends FakeDlnaClient {
  @override
  Future<void> ping() async => throw Exception('camera went away');
}

void main() {
  testWidgets('shell switches tabs and header title follows the tab', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('相机互联'), findsNothing);
    expect(_headerTitle(tester), '连接');
    expect(_headerTitleSize(tester), 26);
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);
    expect(find.byType(GlassTabBar), findsOneWidget);
    // The header's graduated blur is the package's ProgressiveBlur, not the
    // removed hand-rolled shader band.
    expect(find.byType(ProgressiveBlur), findsOneWidget);

    IndexedStack pages() =>
        tester.widget<IndexedStack>(find.byKey(const ValueKey('home-pages')));
    expect(pages().index, 0);

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(pages().index, 1);
    expect(_headerTitle(tester), '相册');
    expect(_headerTitleSize(tester), 26);
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(pages().index, 2);
    expect(_headerTitle(tester), '设置');
    expect(_headerTitleSize(tester), 26);
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-connect')));
    await tester.pumpAndSettle();
    expect(pages().index, 0);
    expect(_headerTitle(tester), '连接');
  });

  testWidgets('album load progress lives in the header, under the subtitle', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      albumLoading: true,
      loadedBuckets: 2,
      totalBuckets: 8,
    );
    await tester.pump();

    final progress = find.byKey(const ValueKey('header-album-progress'));
    expect(progress, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('glass-header')),
        matching: progress,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: progress,
        matching: find.byType(LinearProgressIndicator),
      ),
      findsOneWidget,
    );
    final indicator = tester.widget<LinearProgressIndicator>(
      find.descendant(
        of: progress,
        matching: find.byType(LinearProgressIndicator),
      ),
    );
    expect(indicator.value, closeTo(0.25, 1e-9));

    // It is a header affordance only: it disappears with the load.
    controller.debugSeed(albumLoading: false, photos: [testPhoto()]);
    await tester.pump();
    expect(progress, findsNothing);
  });

  testWidgets('pages start right below the title bar, under the glass fade', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();

    final list = tester.widget<ListView>(
      find.descendant(
        of: find.byType(SettingsPage),
        matching: find.byType(ListView),
      ),
    );
    // header height (no status-bar inset in tests) plus the list's own gap:
    // the glass fade no longer reserves its height on top of it.
    expect(
      (list.padding! as EdgeInsets).top,
      AppSizes.headerHeight + AppSizes.settingsContentTopGap,
    );
  });

  testWidgets('connect page reflects connection phases without battery', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrap(ConnectPage(controller: controller)));
    await tester.pump();

    expect(find.text('添加相机'), findsWidgets);
    final primary = find.byKey(const ValueKey('connect-primary'));
    expect(primary, findsOneWidget);
    expect(
      find.descendant(of: primary, matching: find.text('添加相机')),
      findsOneWidget,
    );
    // The connection panel's CTA is the reference's tonal blue fill.
    final primarySurface = tester.widget<GlassButton>(
      find.descendant(of: primary, matching: find.byType(GlassButton)),
    );
    expect(primarySurface.settings?.glassColor, const Color(0xFFDCEAFF));

    expect(find.text('电池电量'), findsNothing);
    expect(find.text('设备信息'), findsNothing);

    final list = tester.widget<ListView>(
      find.descendant(
        of: find.byType(ConnectPage),
        matching: find.byType(ListView),
      ),
    );
    expect((list.padding! as EdgeInsets).top, AppSizes.headerHeight + 24);

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();

    expect(find.text('相机里的照片'), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-primary')), findsNothing);
  });

  testWidgets('connected header keeps the tab title and card status', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = CameraController(
      settings: AppSettings(
        ddUrl: 'http://camera/DmsDesc.xml',
        cameras: [
          PairedCamera(
            ssid: 'DIRECT-A:ILCE-6000',
            ddUrl: 'http://camera/DmsDesc.xml',
            source: PairingSource.nfc,
            pairedAt: DateTime(2026, 11, 2),
            modelName: 'ILCE-6000',
          ),
        ],
        activeCameraSsid: 'DIRECT-A:ILCE-6000',
      ),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: FakePairingService(),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    expect(_headerTitle(tester), '连接');
    expect(_headerSubtitle(tester), '管理并连接你的相机');
    expect(find.byKey(const ValueKey('connect-camera-title')), findsOneWidget);
    expect(find.text('已保存 · 尚未连接'), findsOneWidget);

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();

    expect(_headerTitle(tester), '连接');
    expect(_headerSubtitle(tester), '管理并连接你的相机');
    final headerTitle = tester.widget<Text>(
      find.byKey(const ValueKey('header-title')),
    );
    expect(headerTitle.style?.fontSize, 26);
    expect(find.text('已连接 · 可以浏览照片'), findsOneWidget);

    final deviceSwitcher = find.byKey(const ValueKey('header-device-switcher'));
    expect(deviceSwitcher, findsOneWidget);
    expect(
      find.descendant(
        of: deviceSwitcher,
        matching: find.byIcon(Icons.add_rounded),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('device-more')));
    await tester.pumpAndSettle();
    expect(find.text('断开连接'), findsOneWidget);
    await tester.tap(find.text('断开连接'));
    await tester.pumpAndSettle();
    expect(controller.isConnected, isFalse);
    expect(find.text('已保存 · 尚未连接'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('connect-primary')),
        matching: find.text('连接 ILCE-6000'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a detected disconnection prompts the user to reconnect', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => _PingFailingClient(),
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await controller.connect();
    await tester.pumpAndSettle();
    expect(controller.isConnected, isTrue);
    expect(controller.connectionLost, isFalse);

    // One missed ping is tolerated; the second declares the link lost.
    await tester.pump(const Duration(seconds: 10));
    expect(controller.isConnected, isTrue);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();

    expect(controller.isConnected, isFalse);
    expect(controller.connectionLost, isTrue);
    expect(controller.connectionLostSerial, 1);
    expect(_headerSubtitle(tester), '管理并连接你的相机');
    expect(find.text('连接已断开'), findsOneWidget);
    expect(find.text('与相机的连接已断开，请重新连接'), findsOneWidget);
    expect(find.text('重新连接'), findsWidgets);
  });

  testWidgets('bottom navigation uses the glass tab bar', (tester) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('shell-scaffold')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-nav')), findsOneWidget);
    expect(find.byType(GlassTabBar), findsOneWidget);
  });

  testWidgets('pages reserve room for the floating tab bar', (tester) async {
    await _phoneSize(tester);
    tester.view.padding = FakeViewPadding(
      bottom: 34 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetPadding);

    final controller = buildTestController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    final connectList = tester.widget<ListView>(
      find.descendant(
        of: find.byType(ConnectPage),
        matching: find.byType(ListView),
      ),
    );
    final connectMediaQuery = MediaQuery.of(
      tester.element(find.byType(ConnectPage)),
    );
    expect(
      (connectList.padding! as EdgeInsets).bottom,
      connectMediaQuery.padding.bottom + 84 + 20,
    );

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    final settingsList = tester.widget<ListView>(
      find.descendant(
        of: find.byType(SettingsPage),
        matching: find.byType(ListView),
      ),
    );
    final settingsMediaQuery = MediaQuery.of(
      tester.element(find.byType(SettingsPage)),
    );
    expect(
      (settingsList.padding! as EdgeInsets).bottom,
      settingsMediaQuery.padding.bottom + 84 + 18,
    );
  });

  testWidgets(
    'connect card uses the saved device name, not the current Wi-Fi',
    (tester) async {
      await _phoneSize(tester);
      final controller = CameraController(
        settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
        settingsStore: MemorySettingsStore(),
        downloader: NoopDownloader(),
        clientFactory: (_) => FakeDlnaClient(),
        wifiNameService: const FakeWifiNameService('DIRECT-HOME:ILCE-6000'),
        pairingService: FakePairingService(),
      );
      addTearDown(controller.dispose);
      await controller.refreshWifiName();

      await tester.pumpWidget(_wrap(ConnectPage(controller: controller)));
      await tester.pump();

      expect(find.text('DIRECT-HOME:ILCE-6000'), findsNothing);
      expect(find.text('添加相机'), findsWidgets);

      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-7A2B:ILCE-6000',
          password: 'A1B2C3D4',
          modelName: 'ILCE-6000',
        ),
      );
      await tester.pump();

      expect(find.text('DIRECT-HOME:ILCE-6000'), findsNothing);
      expect(find.text('ILCE-6000'), findsOneWidget);
      final cardTitle = tester.widget<Text>(
        find.byKey(const ValueKey('connect-camera-title')),
      );
      expect(cardTitle.data, 'ILCE-6000');

      controller.debugSeed(
        phase: ConnectionPhase.connected,
        device: testDevice(),
      );
      await tester.pump();

      expect(find.text('DIRECT-HOME:ILCE-6000'), findsNothing);
      expect(find.text('ILCE-6000'), findsOneWidget);
    },
  );

  testWidgets('workbench browse-all opens the album tab', (tester) async {
    await _phoneSize(tester);
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: CompletingDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await controller.connect();
    await controller.waitForAlbum();
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [testPhoto()],
    );
    await tester.pumpAndSettle();

    final browseAll = find.byKey(const ValueKey('workbench-browse-all'));
    await tester.ensureVisible(browseAll);
    await tester.tap(browseAll);
    await tester.pumpAndSettle();

    expect(_headerTitle(tester), '相册');
  });

  testWidgets('unpaired connect page offers NFC and manual pairing', (
    tester,
  ) async {
    await _phoneSize(tester);
    final pairing = FakePairingService();
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('pairing-guide')), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-nfc')), findsOneWidget);
    expect(find.byKey(const ValueKey('pairing-manual')), findsOneWidget);
    expect(find.text('添加相机'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('pairing-manual')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('pairing-ssid-field')),
      'DIRECT-7A2B:ILCE-6000',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pairing-password-field')),
      'A1B2C3D4',
    );
    await tester.tap(find.byKey(const ValueKey('pairing-submit')));
    await tester.pumpAndSettle();

    // Saving a device remembers its credentials; joining Wi-Fi is deferred to
    // the explicit connect action.
    expect(controller.isPairing, isFalse);
    expect(controller.isConnected, isFalse);
    expect(controller.isPaired, isTrue);
    expect(pairing.joins, isEmpty);
    expect(pairing.savedPasswords['DIRECT-7A2B:ILCE-6000'], 'A1B2C3D4');
    expect(find.byKey(const ValueKey('pairing-guide')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('connect-primary')));
    await tester.pumpAndSettle();

    expect(controller.isConnected, isTrue);
    expect(pairing.joins.single.ssid, 'DIRECT-7A2B:ILCE-6000');
  });

  testWidgets(
    'connect header plus lists and switches saved cameras; other tabs hide it',
    (tester) async {
      await _phoneSize(tester);
      final pairing = FakePairingService();
      final controller = CameraController(
        settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
        settingsStore: MemorySettingsStore(),
        downloader: NoopDownloader(),
        clientFactory: (_) => FakeDlnaClient(),
        wifiNameService: const NoopWifiNameService(),
        pairingService: pairing,
      );
      addTearDown(controller.dispose);
      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-A:ILCE-6000',
          password: 'AAAA1111',
          ddUrl: 'http://camera-a/DmsDesc.xml',
          modelName: 'ILCE-6000',
        ),
      );
      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-B:ILCE-7M4',
          password: 'BBBB2222',
          ddUrl: 'http://camera-b/DmsDesc.xml',
          modelName: 'ILCE-7M4',
        ),
      );

      await tester.pumpWidget(IemApp(controller: controller));
      await tester.pumpAndSettle();

      final deviceSwitcher = find.byKey(
        const ValueKey('header-device-switcher'),
      );
      expect(deviceSwitcher, findsOneWidget);
      expect(
        find.descendant(
          of: deviceSwitcher,
          matching: find.byIcon(Icons.add_rounded),
        ),
        findsOneWidget,
      );

      // Album and settings no longer expose the device entry.
      await tester.tap(find.byKey(const ValueKey('nav-album')));
      await tester.pumpAndSettle();
      expect(deviceSwitcher, findsNothing);
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      expect(deviceSwitcher, findsNothing);
      await tester.tap(find.byKey(const ValueKey('nav-connect')));
      await tester.pumpAndSettle();
      expect(deviceSwitcher, findsOneWidget);

      await tester.tap(deviceSwitcher);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('device-switcher')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('device-switcher-row-DIRECT-A:ILCE-6000')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('device-switcher-row-DIRECT-B:ILCE-7M4')),
        findsOneWidget,
      );
      expect(controller.activeCamera?.ssid, 'DIRECT-B:ILCE-7M4');

      await tester.tap(
        find.byKey(const ValueKey('device-switcher-row-DIRECT-A:ILCE-6000')),
      );
      await tester.pumpAndSettle();

      expect(controller.activeCamera?.ssid, 'DIRECT-A:ILCE-6000');
      expect(controller.ddUrl, 'http://camera-a/DmsDesc.xml');

      await tester.tap(find.byKey(const ValueKey('device-switcher-connect')));
      await tester.pumpAndSettle();

      expect(controller.isConnected, isTrue);
      expect(pairing.joins.last.ssid, 'DIRECT-A:ILCE-6000');
    },
  );

  testWidgets('connect workbench imports selected recent shots', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: CompletingDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('相机里的照片'), findsNothing);

    await controller.connect();
    await controller.waitForAlbum();
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        for (var index = 0; index < 8; index++)
          testPhoto(filename: 'DSC100$index.JPG'),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.text('相机里的照片'), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-photo-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-photo-6')), findsNothing);
    expect(controller.downloadTasks, isEmpty);

    final select = find.byKey(const ValueKey('workbench-select'));
    await tester.ensureVisible(select);
    await tester.tap(select);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('recent-photo-0')));
    await tester.tap(find.byKey(const ValueKey('recent-photo-1')));
    await tester.pumpAndSettle();

    expect(controller.selectedCount, 2);
    expect(find.textContaining('已选 2 张'), findsOneWidget);

    final import = find.byKey(const ValueKey('workbench-import'));
    await tester.ensureVisible(import);
    await tester.tap(import);
    await tester.pumpAndSettle();

    expect(find.text('下载 2 张照片'), findsOneWidget);
    await tester.tap(find.text('开始下载'));
    await tester.pumpAndSettle();

    expect(controller.downloadTasks, hasLength(2));
    expect(find.byType(DownloadPage), findsOneWidget);
  });

  testWidgets('album filters to a chosen date from the header sheet', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      albumLoading: false,
    );
    controller.debugSeedDateGroups({
      DateTime(2026, 11, 2): [
        testPhoto(filename: 'DSC03233.JPG', bucketTitle: '2026-11-2'),
        testPhoto(filename: 'DSC03232.JPG', bucketTitle: '2026-11-2'),
      ],
      DateTime(2026, 9, 25): [
        testPhoto(filename: 'DSC03230.JPG', bucketTitle: '2026-9-25'),
      ],
    });

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    expect(find.text('DSC03233'), findsOneWidget);
    expect(find.text('DSC03230'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('header-date-search')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey('album-date-sheet'));
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.text('2026-11-2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('2026-9-25')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('date-option-2026-09-25')));
    await tester.pumpAndSettle();

    expect(controller.selectedDate, DateTime(2026, 9, 25));
    expect(find.byKey(const ValueKey('album-date-filter-bar')), findsOneWidget);
    expect(find.text('仅看 2026-9-25 · 1 张'), findsOneWidget);
    expect(find.text('DSC03230'), findsOneWidget);
    expect(find.text('DSC03233'), findsNothing);
    expect(_headerSubtitle(tester), '2026-9-25 · 1 张');

    await tester.tap(find.byKey(const ValueKey('album-date-filter-clear')));
    await tester.pumpAndSettle();

    expect(controller.selectedDate, isNull);
    expect(find.byKey(const ValueKey('album-date-filter-bar')), findsNothing);
    expect(find.text('DSC03233'), findsOneWidget);
    expect(find.text('DSC03230'), findsOneWidget);
  });

  testWidgets('a slow album load hints at searching by date', (tester) async {
    await _phoneSize(tester);
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      wifiNameService: const NoopWifiNameService(),
      clientFactory: (url) => StalledDlnaClient(),
    );
    addTearDown(controller.dispose);
    await controller.connect();

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pump();

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();

    expect(controller.albumSlow, isTrue);
    expect(find.text('照片不全？试试按日期搜索'), findsOneWidget);
    // Let the floating snack bar finish sliding in before tapping its action.
    await tester.pump(const Duration(milliseconds: 400));

    await tester.tap(find.text('按日期搜索'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byKey(const ValueKey('album-date-sheet')), findsOneWidget);
    expect(find.text('按日期查看'), findsOneWidget);
  });

  testWidgets('album previews a photo and supports multi-select', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);
    var connectRequested = false;

    await tester.pumpWidget(
      _wrap(
        AlbumPage(
          controller: controller,
          onConnectRequested: () => connectRequested = true,
        ),
      ),
    );
    await tester.pump();

    expect(find.text('尚未连接相机'), findsOneWidget);
    // The album keeps a small gap below the title bar instead of running
    // straight under it.
    final emptyList = tester.widget<ListView>(
      find.descendant(
        of: find.byType(AlbumPage),
        matching: find.byType(ListView),
      ),
    );
    expect(
      (emptyList.padding! as EdgeInsets).top,
      AppSizes.headerHeight + AppSizes.albumContentTopGap,
    );
    await tester.tap(find.text('去连接'));
    expect(connectRequested, isTrue);

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();
    expect(find.text('相机里还没有照片'), findsOneWidget);

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        testPhoto(filename: 'DSC03233.JPG'),
        testPhoto(filename: 'DSC03232.JPG'),
      ],
    );
    await tester.pump();

    expect(find.text('DSC03233'), findsOneWidget);
    expect(find.text('DSC03232'), findsOneWidget);
    // The thumbnail no longer carries a "原图预览" badge; tapping the tile is
    // the documented way into the preview.
    expect(find.text('原图预览'), findsNothing);

    await tester.tap(find.text('DSC03233'));
    await tester.pumpAndSettle();

    expect(find.text('原图'), findsOneWidget);
    expect(find.text('DSC03233.JPG'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭预览'));
    await tester.pumpAndSettle();

    await tester.longPress(find.text('DSC03233'));
    await tester.pump();
    expect(controller.selectionMode, isTrue);
    expect(controller.selectedCount, 1);
    expect(find.text('已选择 1 张'), findsOneWidget);

    await tester.tap(find.text('DSC03232'));
    await tester.pump();
    expect(controller.selectedCount, 2);
    expect(find.text('已选择 2 张'), findsOneWidget);
    expect(find.text('取消全选'), findsOneWidget);

    await tester.tap(find.text('取消全选'));
    await tester.pump();
    expect(controller.selectedCount, 0);

    await tester.tap(find.text('全选'));
    await tester.pump();
    expect(controller.selectedCount, 2);
  });

  testWidgets('album keeps its top gap while the load progress is visible', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        testPhoto(filename: 'DSC03233.JPG'),
        testPhoto(filename: 'DSC03232.JPG'),
      ],
    );
    await tester.pump();
    expect(_albumGridTopPadding(tester), AppSizes.albumContentTopGap);

    // The header progress bar is visible while more buckets are loading. The
    // first row must not jump up under it.
    controller.debugSeed(albumLoading: true, loadedBuckets: 1, totalBuckets: 3);
    await tester.pump();
    expect(find.byKey(const ValueKey('header-album-progress')), findsOneWidget);
    expect(_albumGridTopPadding(tester), AppSizes.albumContentTopGap);
  });

  testWidgets('album offers older dates only while more remain', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        testPhoto(filename: 'DSC03233.JPG'),
        testPhoto(filename: 'DSC03232.JPG'),
      ],
      albumHasMore: true,
      totalBuckets: 5,
      loadedBuckets: 2,
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('album-load-more')), findsOneWidget);
    expect(find.text('加载更早的照片'), findsOneWidget);

    controller.debugSeed(albumHasMore: false);
    await tester.pump();
    expect(find.byKey(const ValueKey('album-load-more')), findsNothing);
  });

  testWidgets('album download confirmation is a floating sheet', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        testPhoto(filename: 'DSC03233.JPG'),
        testPhoto(filename: 'DSC03232.JPG'),
      ],
    );
    await tester.pump();

    await tester.longPress(find.text('DSC03233'));
    await tester.pump();
    await tester.tap(find.text('DSC03232'));
    await tester.pump();

    expect(find.text('已选择 2 张照片'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('header-download-selection')));
    await tester.pumpAndSettle();

    expect(find.text('下载 2 张照片'), findsOneWidget);
    expect(find.text('开始下载'), findsOneWidget);
    expect(find.text('预计大小'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('下载 2 张照片'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('header-cancel-selection')));
    await tester.pump();
    expect(controller.selectionMode, isFalse);

    await tester.tap(find.byKey(const ValueKey('header-downloads')));
    await tester.pumpAndSettle();
    expect(find.text('下载进度'), findsOneWidget);
    expect(find.text('暂无下载任务'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(_headerTitle(tester), '相册');
  });

  testWidgets('settings edits quality, concurrency and the camera address', (
    tester,
  ) async {
    await _phoneSize(tester);
    final store = MemorySettingsStore();
    final controller = buildTestController(store: store);
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrap(SettingsPage(controller: controller)));
    await tester.pump();

    expect(find.text('原图传输'), findsNothing);
    expect(find.text('传输质量'), findsOneWidget);
    expect(find.text('并行下载数'), findsOneWidget);

    await tester.tap(find.text('标准画质'));
    await tester.pump();
    expect(controller.settings.quality, TransferQuality.standard);

    expect(controller.settings.parallelDownloads, 3);
    await tester.tap(find.byKey(const ValueKey('parallel-plus')));
    await tester.pump();
    expect(controller.settings.parallelDownloads, 4);
    await tester.tap(find.byKey(const ValueKey('parallel-minus')));
    await tester.pump();
    expect(controller.settings.parallelDownloads, 3);

    await _scrollTo(tester, find.text('相机地址'));
    await tester.tap(find.text('相机地址'));
    await tester.pumpAndSettle();

    expect(find.text('保存'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('camera-address-field')),
      'http://192.168.1.20:64321/DmsDesc.xml',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(controller.ddUrl, 'http://192.168.1.20:64321/DmsDesc.xml');

    await _scrollTo(tester, find.text('关于我们'));
    await tester.tap(find.text('关于我们'));
    await tester.pumpAndSettle();
    expect(find.text('DLNA ContentDirectory'), findsOneWidget);
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();
  });
}
