import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_icons.dart';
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
import 'package:progressive_background_blur/progressive_background_blur.dart';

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

Brightness? _statusBarIcons(WidgetTester tester) {
  final region = tester.widget<AnnotatedRegion<SystemUiOverlayStyle>>(
    find.byKey(const ValueKey('shell-overlay')),
  );
  return region.value.statusBarIconBrightness;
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
    final primary = find.byKey(const ValueKey('connect-primary'));
    expect(primary, findsOneWidget);
    expect(
      find.descendant(of: primary, matching: find.text('添加相机')),
      findsOneWidget,
    );
    expect(find.text('设备信息'), findsNothing);
    // The connect tab uses the same progressive glass bar as the other tabs.
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-header-blur')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-header-scrim')), findsOneWidget);
    expect(_statusBarIcons(tester), Brightness.dark);

    IndexedStack pages() =>
        tester.widget<IndexedStack>(find.byKey(const ValueKey('home-pages')));
    expect(pages().index, 0);

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(pages().index, 1);
    expect(_headerTitle(tester), '相册');
    expect(_headerTitleSize(tester), 26);
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-header-blur')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-header-scrim')), findsOneWidget);

    final blur = tester.widget<ProgressiveBlur>(
      find.byKey(const ValueKey('glass-header-blur')),
    );
    final settings = controller.settings;
    // The library takes sigma in physical pixels, so the logical setting is
    // scaled by the device pixel ratio.
    expect(
      blur.sigmaStart,
      settings.glassBlurSigma * tester.view.devicePixelRatio,
    );
    // Full blur behind the status bar and the title, then a fade that starts
    // before the bottom edge of the bar so the point where the blur stops being
    // constant sits under the scrim instead of on the content edge.
    expect(blur.sigmaEnd, 0);
    // The material is laid out from -glassTopOverhang so the top rows of the
    // window are covered; the fade still starts at the bar's bottom edge.
    const overhang = AppSizes.glassTopOverhang;
    final totalHeight = AppSizes.headerHeight + settings.glassFadeHeight;
    final layerHeight = totalHeight + overhang;
    final barBottom =
        ((AppSizes.headerHeight + overhang) / layerHeight) * 2 - 1;
    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header-blur'))).height,
      layerHeight,
    );
    final scrimSlot = tester.widget<Positioned>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('glass-header-scrim')),
            matching: find.byType(Positioned),
          )
          .first,
    );
    expect(scrimSlot.top, -overhang);
    final begin = blur.begin.resolve(TextDirection.ltr);
    expect(begin.y, lessThan(barBottom));
    expect(begin.y, greaterThan(-1.0));
    expect(blur.end.resolve(TextDirection.ltr), Alignment.bottomCenter);

    // The frosted material holds, then eases out to fully clear. The ease starts
    // and ends flat, so the hand-off from the hold has no slope break: a straight
    // ramp there is what previously showed up as a horizontal seam.
    final scrim = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('glass-header-scrim')),
    );
    final gradient =
        (scrim.decoration as BoxDecoration).gradient! as LinearGradient;
    final stops = gradient.stops!;
    expect(gradient.colors.first.a, closeTo(settings.glassScrimOpacity, 1e-9));
    expect(gradient.colors.last.a, 0);
    expect(stops.first, 0);
    expect(stops.last, 1);
    expect(stops, orderedEquals([...stops]..sort()));

    final alphas = gradient.colors.map((color) => color.a).toList();
    final steps = [
      for (var i = 1; i < alphas.length; i++) alphas[i - 1] - alphas[i],
    ];
    expect(steps.first, 0); // the hold plateau
    expect(steps[1], greaterThan(0));
    expect(steps[1], lessThan(steps[2])); // fade starts gently
    expect(steps.last, closeTo(steps[1], 1e-9)); // and ends gently
    expect(_statusBarIcons(tester), Brightness.dark);

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(pages().index, 2);
    expect(_headerTitle(tester), '设置');
    expect(_headerTitleSize(tester), 26);
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-header-blur')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-header-scrim')), findsOneWidget);
    expect(_statusBarIcons(tester), Brightness.dark);

    await tester.tap(find.byKey(const ValueKey('nav-connect')));
    await tester.pumpAndSettle();
    expect(pages().index, 0);
    expect(_headerTitle(tester), '连接');
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-header-blur')), findsOneWidget);
    expect(_statusBarIcons(tester), Brightness.dark);
  });

  testWidgets('appearance settings switch the glass header off and tune it', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);

    final switchFinder = find.byKey(const ValueKey('glass-blur-switch'));
    await tester.ensureVisible(switchFinder);
    await tester.pumpAndSettle();

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(controller.settings.glassBlurEnabled, isFalse);
    // Switching it off falls back to the same opaque header as the connect tab.
    expect(find.byKey(const ValueKey('glass-header')), findsNothing);
    expect(find.byKey(const ValueKey('glass-sigma-slider')), findsNothing);

    // The album keeps its header actions without the glass material.
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('glass-header')), findsNothing);
    expect(find.byKey(const ValueKey('header-downloads')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();

    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(controller.settings.glassBlurEnabled, isTrue);
    expect(find.byKey(const ValueKey('glass-header')), findsOneWidget);

    final sigmaFinder = find.byKey(const ValueKey('glass-sigma-slider'));
    expect(find.byKey(const ValueKey('glass-scrim-slider')), findsOneWidget);
    expect(find.byKey(const ValueKey('glass-fade-slider')), findsOneWidget);

    final before = controller.settings.glassBlurSigma;
    await tester.drag(sigmaFinder, const Offset(80, 0));
    await tester.pumpAndSettle();
    expect(controller.settings.glassBlurSigma, greaterThan(before));

    // The header reads the same settings, so the change previews live.
    final blur = tester.widget<ProgressiveBlur>(
      find.byKey(const ValueKey('glass-header-blur')),
    );
    expect(
      blur.sigmaStart,
      controller.settings.glassBlurSigma * tester.view.devicePixelRatio,
    );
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

  testWidgets('the status bar band is denser than the material below it', (
    tester,
  ) async {
    await _phoneSize(tester);
    tester.view.padding = FakeViewPadding(
      top: 44 * tester.view.devicePixelRatio,
    );
    addTearDown(tester.view.resetPadding);

    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    final scrim = tester.widget<DecoratedBox>(
      find.byKey(const ValueKey('glass-header-scrim')),
    );
    final gradient =
        (scrim.decoration as BoxDecoration).gradient! as LinearGradient;
    final alphas = gradient.colors.map((color) => color.a).toList();

    // The cap behind the system bar is denser than the frosted material under
    // the title, then the material still fades to fully clear at the bottom.
    expect(alphas.first, greaterThan(controller.settings.glassScrimOpacity));
    expect(alphas.last, 0);
    expect(alphas, orderedEquals([...alphas]..sort((a, b) => b.compareTo(a))));
  });

  testWidgets('connect page reflects connection phases without battery', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrap(ConnectPage(controller: controller)));
    await tester.pump();

    expect(find.text('Sony 相机'), findsOneWidget);
    expect(find.text('等待连接设备'), findsOneWidget);
    final primary = find.byKey(const ValueKey('connect-primary'));
    expect(primary, findsOneWidget);
    expect(
      find.descendant(of: primary, matching: find.text('添加相机')),
      findsOneWidget,
    );
    expect(find.text('电池电量'), findsNothing);
    expect(find.byType(SonyCameraGlyph), findsOneWidget);
    expect(find.text('设备名称'), findsNothing);
    expect(find.text('设备型号'), findsNothing);
    expect(find.text('设备信息'), findsNothing);

    final list = tester.widget<ListView>(
      find.descendant(
        of: find.byType(ConnectPage),
        matching: find.byType(ListView),
      ),
    );
    expect(
      (list.padding! as EdgeInsets).top,
      AppSizes.headerHeight + AppSizes.contentTopGap,
    );

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();

    expect(find.text('ILCE-6000'), findsNWidgets(2));
    expect(find.text('设备已连接'), findsOneWidget);
    expect(find.text('在线'), findsOneWidget);
    expect(find.text('设备信息'), findsOneWidget);
    expect(find.text('设备名称'), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-primary')), findsNothing);

    final cardTitle = tester.widget<Text>(
      find.byKey(const ValueKey('connect-camera-title')),
    );
    expect(cardTitle.data, 'ILCE-6000');
    expect(cardTitle.style?.fontSize, 28);
  });

  testWidgets('connected header shows the camera friendly name and status', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    expect(_headerTitle(tester), '连接');
    expect(_headerSubtitle(tester), '未连接');

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();

    expect(_headerTitle(tester), 'ILCE-6000');
    expect(_headerSubtitle(tester), '已连接');
    final headerTitle = tester.widget<Text>(
      find.byKey(const ValueKey('header-title')),
    );
    expect(headerTitle.style?.fontSize, 26);

    // The connect title starts at the shared top gap and the glass material
    // fades into the page without a divider line.
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('header-title'))).dy,
      AppSizes.headerTitleTopGap,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(AppSizes.headerHeight + controller.settings.glassFadeHeight, 0.1),
    );
    expect(find.byKey(const ValueKey('glass-header-blur')), findsOneWidget);

    // Disconnect and the device entry live at the top-right of the title bar,
    // with the device entry as the rightmost action and a plain plus icon.
    final disconnect = find.byKey(const ValueKey('header-disconnect'));
    expect(disconnect, findsOneWidget);
    final deviceSwitcher = find.byKey(const ValueKey('header-device-switcher'));
    expect(deviceSwitcher, findsOneWidget);
    expect(
      find.descendant(
        of: deviceSwitcher,
        matching: find.byIcon(Icons.add_rounded),
      ),
      findsOneWidget,
    );
    final disconnectRect = tester.getRect(disconnect);
    final deviceRect = tester.getRect(deviceSwitcher);
    expect(disconnectRect.top, AppSizes.headerTitleTopGap);
    expect(deviceRect.top, AppSizes.headerTitleTopGap);
    expect(deviceRect.right, closeTo(390 - 18, 0.1));
    expect(disconnectRect.right, closeTo(deviceRect.left - 8, 0.1));
    expect(find.text('设备信息'), findsOneWidget);

    await tester.tap(disconnect);
    await tester.pump();
    expect(controller.isConnected, isFalse);
    expect(_headerTitle(tester), '连接');
    expect(_headerSubtitle(tester), '未连接');
    expect(find.byKey(const ValueKey('header-disconnect')), findsNothing);
    // The add / switch entry stays available on the disconnected connect page.
    expect(deviceSwitcher, findsOneWidget);
    expect(find.text('设备信息'), findsNothing);
    final primaryAfterDisconnect = find.byKey(
      const ValueKey('connect-primary'),
    );
    expect(primaryAfterDisconnect, findsOneWidget);
    expect(
      find.descendant(of: primaryAfterDisconnect, matching: find.text('添加相机')),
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
    expect(_headerSubtitle(tester), '连接已断开，请重新连接');
    final prompt = find.byKey(const ValueKey('connection-lost-prompt'));
    expect(prompt, findsOneWidget);
    expect(
      find.descendant(
        of: prompt,
        matching: find.text('与相机的连接已断开，请重新连接'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: prompt, matching: find.text('重新连接')),
      findsOneWidget,
    );
  });

  testWidgets('bottom navigation has a blurred translucent backdrop', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.extendBody, isTrue);
    final nav = find.byKey(const ValueKey('bottom-nav'));
    expect(nav, findsOneWidget);
    expect(
      find.descendant(of: nav, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );
  });

  testWidgets('pages reserve room for the overlaid bottom nav', (tester) async {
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
      connectMediaQuery.padding.bottom,
      greaterThanOrEqualTo(AppSizes.navHeight),
    );
    expect(
      (connectList.padding! as EdgeInsets).bottom,
      connectMediaQuery.padding.bottom + 20,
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
      settingsMediaQuery.padding.bottom + 18,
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
      expect(find.text('Sony 相机'), findsOneWidget);

      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-7A2B:ILCE-6000',
          password: 'A1B2C3D4',
          modelName: 'ILCE-6000',
        ),
      );
      await tester.pump();

      expect(find.text('DIRECT-HOME:ILCE-6000'), findsNothing);
      expect(find.text('ILCE-6000'), findsNWidgets(2));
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
      expect(find.text('ILCE-6000'), findsNWidgets(2));
    },
  );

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
      expect(tester.getRect(deviceSwitcher).right, closeTo(390 - 18, 0.1));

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

  testWidgets('connect page shows six recent shots and syncs them at once', (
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
    expect(find.text('相机照片'), findsNothing);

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

    expect(find.text('相机照片'), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-photo-5')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-photo-6')), findsNothing);
    expect(controller.downloadTasks, isEmpty);

    final syncButton = tester.widget<TextButton>(
      find.byKey(const ValueKey('recent-sync')),
    );
    expect(syncButton.onPressed, isNotNull);
    await tester.ensureVisible(find.byKey(const ValueKey('recent-sync')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('recent-sync')));
    await tester.pumpAndSettle();

    expect(controller.downloadTasks, hasLength(6));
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

  testWidgets('album title collapses while scrolling and restores at the top', (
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
        for (var index = 0; index < 24; index++)
          testPhoto(filename: 'DSC20$index.JPG'),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(AppSizes.headerHeight + AppSettings.defaultGlassFadeHeight, 0.1),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('header-title')))
          .style!
          .fontSize,
      26,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -140));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(
        AppSizes.compactHeaderHeight + AppSizes.compactGlassFadeHeight,
        0.1,
      ),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('header-title')))
          .style!
          .fontSize,
      20,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 300));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(AppSizes.headerHeight + AppSettings.defaultGlassFadeHeight, 0.1),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('header-title')))
          .style!
          .fontSize,
      26,
    );

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -140));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(
        AppSizes.compactHeaderHeight + AppSizes.compactGlassFadeHeight,
        0.1,
      ),
    );

    controller.disconnect();
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(AppSizes.headerHeight + AppSettings.defaultGlassFadeHeight, 0.1),
    );
  });

  testWidgets('album progress stays visible while the title collapses', (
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
        for (var index = 0; index < 24; index++)
          testPhoto(filename: 'DSC30$index.JPG'),
      ],
    );
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    controller.debugSeed(albumLoading: true, loadedBuckets: 1, totalBuckets: 3);
    await tester.pump();

    const progressKey = ValueKey('header-album-progress');
    expect(find.byKey(progressKey), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -140));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(
        AppSizes.compactHeaderHeight + AppSizes.compactGlassFadeHeight,
        0.1,
      ),
    );
    expect(find.byKey(progressKey), findsOneWidget);
    final rect = tester.getRect(find.byKey(progressKey));
    expect(rect.height, 3);
    expect(rect.top, lessThan(80));
    final zeroOpacity = tester
        .widgetList<Opacity>(
          find.ancestor(
            of: find.byKey(progressKey),
            matching: find.byType(Opacity),
          ),
        )
        .where((opacity) => opacity.opacity == 0);
    expect(zeroOpacity, isEmpty);
  });

  testWidgets('settings title collapses independently of the album', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(AppSizes.headerHeight + AppSettings.defaultGlassFadeHeight, 0.1),
    );

    final settingsList = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(ListView),
    );
    await tester.drag(settingsList, const Offset(0, -140));
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(
        AppSizes.compactHeaderHeight + AppSizes.compactGlassFadeHeight,
        0.1,
      ),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('header-title')))
          .style!
          .fontSize,
      20,
    );

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(AppSizes.headerHeight + AppSettings.defaultGlassFadeHeight, 0.1),
    );

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const ValueKey('glass-header'))).height,
      closeTo(
        AppSizes.compactHeaderHeight + AppSizes.compactGlassFadeHeight,
        0.1,
      ),
    );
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
      find.byType(TextField),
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
