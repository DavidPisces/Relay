import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/features/album/album_page.dart';
import 'package:iem_app/features/connect/connect_page.dart';
import 'package:iem_app/features/connect/poster_page.dart';
import 'package:iem_app/features/download/download_page.dart';
import 'package:iem_app/features/settings/settings_page.dart';
import 'package:iem_app/main.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';
import 'package:iem_app/widgets/app_floating_tab_bar.dart';
import 'package:iem_app/widgets/app_widgets.dart';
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

    expect(find.text('Relay'), findsNothing);
    expect(_headerTitle(tester), '连接');
    expect(_headerTitleSize(tester), 30);
    expect(find.byKey(const ValueKey('app-header')), findsOneWidget);
    expect(find.byType(AppFloatingTabBar), findsOneWidget);
    // The header's graduated blur is the package's ProgressiveBlur, not the
    // removed hand-rolled shader band.
    expect(find.byType(ProgressiveBlur), findsOneWidget);

    IndexedStack pages() =>
        tester.widget<IndexedStack>(find.byKey(const ValueKey('home-pages')));
    expect(pages().index, 0);

    // The connect plus and the album header actions share one size token.
    expect(
      tester
          .getSize(find.byKey(const ValueKey('header-device-switcher')))
          .width,
      AppSizes.headerActionSize,
    );

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(pages().index, 1);
    expect(_headerTitle(tester), '相册');
    expect(_headerTitleSize(tester), 30);
    expect(find.byKey(const ValueKey('app-header')), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('header-downloads'))).width,
      AppSizes.headerActionSize,
    );

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(pages().index, 2);
    expect(_headerTitle(tester), '设置');
    expect(_headerTitleSize(tester), 30);
    expect(find.byKey(const ValueKey('app-header')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-connect')));
    await tester.pumpAndSettle();
    expect(pages().index, 0);
    expect(_headerTitle(tester), '连接');
  });

  testWidgets('header title and actions share the page gutter', (tester) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [testPhoto()],
    );
    await tester.pumpAndSettle();

    double contentLeft(Type page) {
      final list = tester.widget<ListView>(
        find.descendant(of: find.byType(page), matching: find.byType(ListView)),
      );
      return (list.padding! as EdgeInsets).left;
    }

    expect(
      tester.getTopLeft(find.byKey(const ValueKey('header-title'))).dx,
      AppSizes.pageHorizontalPadding,
    );
    expect(
      tester
          .getTopRight(find.byKey(const ValueKey('header-device-switcher')))
          .dx,
      390 - AppSizes.pageHorizontalPadding,
    );
    expect(contentLeft(ConnectPage), AppSizes.pageHorizontalPadding);

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('header-title'))).dx,
      AppSizes.pageHorizontalPadding,
    );
    expect(
      tester.getTopRight(find.byKey(const ValueKey('header-select'))).dx,
      390 - AppSizes.pageHorizontalPadding,
    );
    final gridPadding = tester.widget<SliverPadding>(
      find
          .descendant(
            of: find.byType(AlbumPage),
            matching: find.byType(SliverPadding),
          )
          .first,
    );
    expect(
      (gridPadding.padding as EdgeInsets).left,
      AppSizes.pageHorizontalPadding,
    );

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('header-title'))).dx,
      AppSizes.pageHorizontalPadding,
    );
    expect(contentLeft(SettingsPage), AppSizes.pageHorizontalPadding);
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
        of: find.byKey(const ValueKey('app-header')),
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
    // The connection panel's CTA is a solid accent Material surface.
    final primarySurface = tester.widget<Material>(
      find.descendant(of: primary, matching: find.byType(Material)).first,
    );
    expect(primarySurface.color, AppColors.accent);

    expect(find.text('电池电量'), findsNothing);
    expect(find.text('设备信息'), findsNothing);

    final list = tester.widget<ListView>(
      find.descendant(
        of: find.byType(ConnectPage),
        matching: find.byType(ListView),
      ),
    );
    expect((list.padding! as EdgeInsets).top, AppSizes.headerHeight + 16);

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();

    expect(find.text('最近拍摄'), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-primary')), findsNothing);
  });

  testWidgets('connected header carries the device name and its state', (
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

    // The device card is gone: the saved camera and its state are the header.
    expect(_headerTitle(tester), 'ILCE-6000');
    expect(_headerSubtitle(tester), '已保存 · Wi-Fi DIRECT-A:ILCE-6000');
    expect(find.byKey(const ValueKey('header-status-dot')), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-camera-title')), findsNothing);

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();

    expect(_headerTitle(tester), 'ILCE-6000');
    expect(_headerSubtitle(tester), '已连接 · Wi-Fi DIRECT-A:ILCE-6000');
    expect(_headerTitleSize(tester), 30);

    final deviceMore = find.byKey(const ValueKey('header-device-more'));
    expect(deviceMore, findsOneWidget);
    expect(
      find.descendant(
        of: deviceMore,
        matching: find.byIcon(Icons.more_horiz_rounded),
      ),
      findsOneWidget,
    );
    // The header action is app-owned, not a glass-package icon button.
    expect(
      find.descendant(of: deviceMore, matching: find.byType(GlassIconButton)),
      findsNothing,
    );

    await tester.tap(deviceMore);
    await tester.pumpAndSettle();
    // The sheet separates the primary switch action, the connection
    // management rows and the destructive action.
    expect(find.byKey(const ValueKey('device-action-switch')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('device-action-connection')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('device-action-repair')), findsOneWidget);
    expect(find.byKey(const ValueKey('device-action-forget')), findsOneWidget);
    expect(find.byKey(const ValueKey('device-copy-ssid')), findsOneWidget);
    await tester.tap(find.text('断开连接'));
    await tester.pumpAndSettle();
    expect(find.text('断开连接？'), findsOneWidget);
    await tester.tap(find.text('断开'));
    await tester.pumpAndSettle();
    expect(controller.isConnected, isFalse);
    expect(_headerSubtitle(tester), '已保存 · Wi-Fi DIRECT-A:ILCE-6000');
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

  testWidgets('bottom navigation uses the app floating tab bar', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('shell-scaffold')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-nav')), findsOneWidget);
    expect(find.byType(AppFloatingTabBar), findsOneWidget);
    expect(find.byType(GlassTabBar), findsNothing);
    // The bar is app-owned frosted chrome: a plain BackdropFilter, not the
    // liquid-glass renderer, and the blur stays on every tab.
    expect(find.byKey(const ValueKey('bottom-nav-surface')), findsOneWidget);
    Finder navBlur() => find.descendant(
      of: find.byKey(const ValueKey('bottom-nav')),
      matching: find.byType(BackdropFilter),
    );
    expect(navBlur(), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(navBlur(), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(navBlur(), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-connect')));
    await tester.pumpAndSettle();
    expect(navBlur(), findsOneWidget);
    // Taps keep the scale feedback but must not paint a ripple over the
    // content behind the frosted capsule.
    final tabInk = tester.widget<InkWell>(
      find
          .descendant(
            of: find.byType(AppFloatingTabBar),
            matching: find.byType(InkWell),
          )
          .first,
    );
    expect(tabInk.splashFactory, NoSplash.splashFactory);
    expect(tabInk.highlightColor, Colors.transparent);
  });

  testWidgets('floating tab bar tracks the selected destination', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);
    final semanticsHandle = tester.ensureSemantics();

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    Alignment pillAlignment() {
      final align = tester.widget<AnimatedAlign>(
        find.descendant(
          of: find.byType(AppFloatingTabBar),
          matching: find.byType(AnimatedAlign),
        ),
      );
      return align.alignment as Alignment;
    }

    Semantics tabSemantics(String key) {
      return tester.widget<Semantics>(
        find
            .ancestor(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(Semantics),
            )
            .first,
      );
    }

    // The first tab is selected at launch, so the pill sits in the first slot.
    expect(pillAlignment(), const Alignment(-1, 0));
    expect(
      tester
          .widget<Semantics>(
            find
                .descendant(
                  of: find.byType(AppFloatingTabBar),
                  matching: find.byType(Semantics),
                )
                .first,
          )
          .properties
          .role,
      SemanticsRole.tabBar,
    );
    expect(tabSemantics('nav-connect').properties.role, SemanticsRole.tab);
    expect(tabSemantics('nav-connect').properties.selected, isTrue);
    expect(tabSemantics('nav-connect').properties.label, '连接');
    expect(tabSemantics('nav-album').properties.selected, isFalse);

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    expect(pillAlignment(), Alignment.center);
    expect(tabSemantics('nav-album').properties.selected, isTrue);
    expect(tabSemantics('nav-album').properties.label, '相册');
    expect(tabSemantics('nav-connect').properties.selected, isFalse);

    semanticsHandle.dispose();
  });

  testWidgets('floating tab bar fits the maximum text scale', (tester) async {
    await _phoneSize(tester);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(AppFloatingTabBar), findsOneWidget);
  });

  testWidgets('appearance preference hides tab labels but keeps semantics', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    Finder barText(String label) => find.descendant(
      of: find.byType(AppFloatingTabBar),
      matching: find.text(label),
    );

    expect(barText('连接'), findsOneWidget);
    expect(barText('相册'), findsOneWidget);
    expect(barText('设置'), findsOneWidget);

    controller.setShowTabLabels(false);
    await tester.pumpAndSettle();

    expect(barText('连接'), findsNothing);
    expect(barText('相册'), findsNothing);
    expect(barText('设置'), findsNothing);
    final semantics = tester.widget<Semantics>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('nav-connect')),
            matching: find.byType(Semantics),
          )
          .first,
    );
    expect(semantics.properties.label, '连接');

    controller.setShowTabLabels(true);
    await tester.pumpAndSettle();
    expect(barText('连接'), findsOneWidget);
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
    final connectInset = AppSizes.bottomNavInset(
      tester.element(find.byType(ConnectPage)),
    );
    expect((connectList.padding! as EdgeInsets).bottom, connectInset + 20);

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    final settingsList = tester.widget<ListView>(
      find.descendant(
        of: find.byType(SettingsPage),
        matching: find.byType(ListView),
      ),
    );
    final settingsContext = tester.element(find.byType(SettingsPage));
    final settingsInset = AppSizes.bottomNavInset(settingsContext);
    expect((settingsList.padding! as EdgeInsets).bottom, settingsInset + 18);

    // The capsule floats above the safe area with its side margins intact,
    // instead of spanning the window like the old bar.
    final capsule = tester.getRect(
      find.byKey(const ValueKey('bottom-nav-surface')),
    );
    expect(capsule.left, AppSizes.floatingNavSideMargin);
    expect(capsule.right, 390 - AppSizes.floatingNavSideMargin);
    expect(capsule.height, AppSizes.floatingNavHeight);
    expect(
      capsule.bottom,
      844 -
          MediaQuery.paddingOf(settingsContext).bottom -
          AppSizes.floatingNavBottomGap,
    );
    expect(capsule.top, greaterThanOrEqualTo(844 - (settingsInset + 18)));
  });

  testWidgets(
    'connect header uses the saved device name, not the current Wi-Fi',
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

      await tester.pumpWidget(IemApp(controller: controller));
      await tester.pumpAndSettle();

      expect(find.text('DIRECT-HOME:ILCE-6000'), findsNothing);
      expect(_headerTitle(tester), '连接');

      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-7A2B:ILCE-6000',
          password: 'A1B2C3D4',
          modelName: 'ILCE-6000',
        ),
      );
      await tester.pump();

      // The phone's own network never becomes the camera's identity.
      expect(find.text('DIRECT-HOME:ILCE-6000'), findsNothing);
      expect(_headerTitle(tester), 'ILCE-6000');
      expect(_headerSubtitle(tester), '已保存 · Wi-Fi DIRECT-7A2B:ILCE-6000');

      controller.debugSeed(
        phase: ConnectionPhase.connected,
        device: testDevice(),
      );
      await tester.pump();

      expect(_headerTitle(tester), 'ILCE-6000');
      expect(_headerSubtitle(tester), '已连接 · Wi-Fi DIRECT-7A2B:ILCE-6000');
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

    final browseAll = find.byKey(const ValueKey('recent-browse-all'));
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

      // With saved cameras the device entry is the sheet, not the plus.
      final deviceEntry = find.byKey(const ValueKey('header-device-more'));
      expect(deviceEntry, findsOneWidget);
      expect(
        find.descendant(
          of: deviceEntry,
          matching: find.byIcon(Icons.more_horiz_rounded),
        ),
        findsOneWidget,
      );

      // Album and settings no longer expose the device entry.
      await tester.tap(find.byKey(const ValueKey('nav-album')));
      await tester.pumpAndSettle();
      expect(deviceEntry, findsNothing);
      await tester.tap(find.byKey(const ValueKey('nav-settings')));
      await tester.pumpAndSettle();
      expect(deviceEntry, findsNothing);
      await tester.tap(find.byKey(const ValueKey('nav-connect')));
      await tester.pumpAndSettle();
      expect(deviceEntry, findsOneWidget);

      await tester.tap(deviceEntry);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('device-action-switch')));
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

  testWidgets('poster imports the recent batch the strip is showing', (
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
    expect(find.text('最近拍摄'), findsNothing);

    await controller.connect();
    await controller.waitForAlbum();
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        for (var index = 0; index < 14; index++)
          testPhoto(filename: 'DSC10$index.JPG'),
      ],
    );
    await tester.pumpAndSettle();

    // The photo is full bleed; two thirds only governs where the content
    // starts and where the lower frost takes over.
    expect(find.byKey(const ValueKey('poster-page')), findsOneWidget);
    final page = tester.getSize(find.byKey(const ValueKey('poster-page')));
    // Two thirds of composed photo plus the tail that dissolves under the
    // heading.
    expect(
      tester.getSize(find.byKey(const ValueKey('poster-pages'))).height,
      closeTo(page.height * 2 / 3 + kPosterTail, 0.5),
    );
    expect(find.byKey(const ValueKey('poster-photo-fade')), findsOneWidget);
    // The sheet under the photo starts from a colour sampled off the picture.
    expect(find.byKey(const ValueKey('poster-field')), findsOneWidget);
    final dateTop = tester.getTopLeft(
      find.byKey(const ValueKey('poster-date')),
    ).dy;
    // 34 above the seam, plus the block that holds a 58pt numeral and its
    // count.
    expect(dateTop, closeTo(page.height * 2 / 3 - 34 - 85, 2));
    expect(find.byKey(const ValueKey('poster-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-strip')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-photo-0')), findsOneWidget);

    // The button names exactly what the carousel holds, never the whole album.
    expect(find.text('导入 12 张'), findsOneWidget);
    expect(controller.downloadTasks, isEmpty);

    final strip = tester.widget<ListView>(
      find.byKey(const ValueKey('recent-strip')),
    );
    final delegate = strip.childrenDelegate as SliverChildBuilderDelegate;
    // 12 tiles plus the separators between them.
    expect(delegate.childCount, 12 * 2 - 1);

    await tester.tap(find.byKey(const ValueKey('poster-import')));
    await tester.pumpAndSettle();

    expect(find.text('导入 12 张照片'), findsOneWidget);
    await tester.tap(find.text('开始导入'));
    await tester.pumpAndSettle();

    expect(controller.downloadTasks, hasLength(12));
    expect(find.byType(DownloadPage), findsOneWidget);
  });

  testWidgets('the strip drives the poster and the poster drives the strip', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        for (var index = 0; index < 4; index++)
          testPhoto(filename: 'DSC200$index.JPG'),
      ],
    );
    await tester.pumpAndSettle();

    // Tapping a thumbnail moves the carousel to that frame.
    await tester.tap(find.byKey(const ValueKey('recent-photo-2')));
    await tester.pumpAndSettle();
    final pager = tester.widget<PageView>(
      find.byKey(const ValueKey('poster-pages')),
    );
    expect(pager.controller?.page, closeTo(2, 0.01));

    // Swiping the poster selects the matching thumbnail, which is the only
    // page indicator the design keeps.
    await tester.drag(
      find.byKey(const ValueKey('poster-pages')),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    expect(pager.controller?.page, closeTo(3, 0.01));
    // The strip follows: the new current frame is on screen and selected.
    expect(find.byKey(const ValueKey('recent-photo-3')), findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(const ValueKey('recent-photo-3'))),
      matchesSemantics(
        label: '照片 DSC2003.JPG',
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        isImage: true,
        hasTapAction: true,
      ),
    );
  });

  testWidgets('the import action ends on the count line', (tester) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        for (var index = 0; index < 12; index++)
          testPhoto(filename: 'DSC41$index.JPG'),
      ],
    );
    await tester.pumpAndSettle();

    // The glass action used to hang off the bottom of a fixed-height block,
    // which left it about 10dp below the count. Both now end on one line.
    final count = tester.getRect(find.text('12 张照片'));
    final action = tester.getRect(find.byKey(const ValueKey('poster-import')));
    expect(action.bottom, closeTo(count.bottom, 1.0));
  });

  testWidgets('the section heading, its count and the link stay on one line', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        for (var index = 0; index < 12; index++)
          testPhoto(filename: 'DSC40$index.JPG'),
      ],
    );
    await tester.pumpAndSettle();

    // The 12pt count is laid out against the heading's baseline instead of
    // being centred beside it, which left it visibly low on device.
    final baselineRow = tester.widget<Row>(
      find
          .ancestor(
            of: find.text('12 张'),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Row &&
                  widget.crossAxisAlignment == CrossAxisAlignment.baseline,
            ),
          )
          .first,
    );
    expect(baselineRow.textBaseline, TextBaseline.alphabetic);

    // The link's own content ends on the page gutter, not 8dp inside it.
    final page = tester.getRect(find.byKey(const ValueKey('poster-page')));
    final chevron = tester.getRect(find.byIcon(Icons.chevron_right_rounded));
    expect(
      page.right - chevron.right,
      closeTo(AppSizes.pageHorizontalPadding, 1.0),
    );
  });

  testWidgets('the poster tab drops the header backdrop and goes light', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    // Nothing to show yet: the shell keeps its frosted band and ink title.
    expect(find.byType(HeaderBackdrop), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('header-title')))
          .style
          ?.color,
      AppColors.ink,
    );

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [testPhoto()],
    );
    await tester.pumpAndSettle();

    // The poster carries its own graduated blur, so the shell's band would
    // double up; the title turns white because it now floats on the photo.
    expect(find.byType(HeaderBackdrop), findsNothing);
    // The title band and the out-of-focus tail under the photo.
    expect(find.byType(ProgressiveBlur), findsNWidgets(2));
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('header-title')))
          .style
          ?.color,
      Colors.white,
    );
  });

  testWidgets('the poster fits a short window without overflowing', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 620));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        for (var index = 0; index < 9; index++)
          testPhoto(filename: 'DSC300$index.JPG'),
      ],
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('poster-page')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('recent shots show a syncing hint before the first page lands', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      albumLoading: true,
    );
    await tester.pump();

    expect(find.text('最近拍摄'), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-syncing')), findsOneWidget);
    expect(find.text('正在同步最近拍摄…'), findsOneWidget);

    controller.debugSeed(albumLoading: false, photos: [testPhoto()]);
    await tester.pump();

    expect(find.byKey(const ValueKey('recent-syncing')), findsNothing);
    expect(find.byKey(const ValueKey('poster-page')), findsOneWidget);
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

  testWidgets('album paints a selection run while the finger is dragged', (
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
        testPhoto(filename: 'DSC03231.JPG'),
        testPhoto(filename: 'DSC03230.JPG'),
      ],
    );
    await tester.pump();

    // Holding a thumbnail starts selection mode and arms the paint run.
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('DSC03233')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.selectionMode, isTrue);
    expect(controller.selectedCount, 1);

    // Dragging across a second thumbnail paints it. The selection bar shifts
    // the grid down, so the target is measured after the bar appeared.
    await gesture.moveTo(tester.getCenter(find.text('DSC03232')));
    await tester.pump();
    expect(controller.selectedCount, 2);
    expect(controller.isPhotoSelected('item-DSC03232.JPG'), isTrue);

    // The run ends with the finger.
    await gesture.up();
    await tester.pump();
    expect(controller.selectedCount, 2);

    // Holding a selected thumbnail wipes the run instead: the tile under the
    // finger is deselected immediately and the drag deselects the next one.
    await tester.tap(find.text('DSC03231'));
    await tester.pump();
    expect(controller.selectedCount, 3);

    final wipe = await tester.startGesture(
      tester.getCenter(find.text('DSC03233')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.selectedCount, 2);
    await wipe.moveTo(tester.getCenter(find.text('DSC03232')));
    await tester.pump();
    expect(controller.isPhotoSelected('item-DSC03232.JPG'), isFalse);
    expect(controller.selectedCount, 1);
    await wipe.up();
    await tester.pump();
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

  testWidgets('settings edits quality, concurrency, appearance and address', (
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

    await _scrollTo(tester, find.text('设备管理'));
    expect(
      find.byKey(const ValueKey('settings-device-manager')),
      findsOneWidget,
    );
    // Settings no longer repeats the connect page's device details/actions.
    expect(find.text('设备列表'), findsNothing);
    expect(find.text('重新配对当前设备'), findsNothing);
    expect(find.text('忘记当前设备'), findsNothing);
    expect(find.text('添加相机'), findsNothing);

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

    await _scrollTo(tester, find.text('显示底栏名称'));
    expect(controller.settings.showTabLabels, isTrue);
    await tester.tap(find.byKey(const ValueKey('show-tab-labels')));
    await tester.pump();
    expect(controller.settings.showTabLabels, isFalse);

    await _scrollTo(tester, find.text('关于我们'));
    await tester.tap(find.text('关于我们'));
    await tester.pumpAndSettle();
    expect(find.text('DLNA ContentDirectory'), findsOneWidget);
    await tester.tap(find.text('好'));
    await tester.pumpAndSettle();
  });
}
