import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    show GlassIconButton, GlassTabBar;
import 'dart:io';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_glyphs.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/app/motion.dart';
import 'package:iem_app/core/camera/camera_brand.dart';
import 'package:iem_app/core/cache/thumb_cache_base.dart';
import 'package:iem_app/core/dlna/dd.dart';
import 'package:iem_app/core/exif/exif.dart';
import 'package:iem_app/core/exif/photo_meta_service.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/features/about/about_page.dart';
import 'package:iem_app/features/album/album_page.dart';
import 'package:iem_app/features/connect/connect_page.dart';
import 'package:iem_app/features/connect/frosted_poster_text.dart';
import 'package:iem_app/features/connect/poster_page.dart';
import 'package:iem_app/features/download/download_page.dart';
import 'package:iem_app/features/settings/settings_page.dart';
import 'package:iem_app/main.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';
import 'package:iem_app/state/download_task.dart';
import 'package:iem_app/widgets/app_floating_tab_bar.dart';
import 'package:iem_app/widgets/app_widgets.dart';
import 'package:iem_app/widgets/glass_pill.dart';
import 'package:iem_app/widgets/motion_widgets.dart';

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

/// One thumbnail in the album grid. The tiles carry no caption any more, so
/// tests address them by the photo they show.
Finder _albumTile(String filename) =>
    find.byKey(ValueKey('album-photo-item-$filename'));

/// A [PhotoMetaService] that already knows one photo's EXIF. Poster tests use
/// it to drive readouts the single JPEG fixture cannot produce, such as a body
/// that records exposure but no lens model.
class _FixedPhotoMeta extends PhotoMetaService {
  _FixedPhotoMeta(this.exif) : super(cache: const NoopThumbCache());

  final PhotoExif? exif;

  @override
  Future<PhotoExif?> ensure({required String key, required String url}) async =>
      exif;

  @override
  PhotoExif? exifFor(String key) => exif;

  @override
  bool isKnown(String key) => true;

  @override
  bool isResolved(String key) => true;
}

/// Settles a freshly seeded poster. Test images never decode, so the poster
/// holds its details back until [kPosterRevealPatience] runs out, and
/// `pumpAndSettle` alone stops before that timer fires.
Future<void> _settlePoster(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(kPosterRevealPatience);
  await tester.pumpAndSettle();
}

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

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
    expect(_headerTitleSize(tester), AppText.serifTitle.fontSize);
    expect(find.byKey(const ValueKey('app-header')), findsOneWidget);
    expect(find.byType(AppFloatingTabBar), findsOneWidget);
    // The unpaired connect page has no content behind the chrome.
    expect(find.byType(BackdropFilter), findsNothing);

    // Tabs fade through (§5.4) but stay alive like an IndexedStack.
    FadeThroughIndexedStack pages() => tester.widget<FadeThroughIndexedStack>(
      find.byKey(const ValueKey('home-pages')),
    );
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
    expect(_headerTitleSize(tester), AppText.serifTitle.fontSize);
    expect(find.byKey(const ValueKey('app-header')), findsOneWidget);
    expect(find.byKey(const ValueKey('header-downloads')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(pages().index, 2);
    expect(_headerTitle(tester), '设置');
    expect(_headerTitleSize(tester), AppText.serifTitle.fontSize);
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
      return list.padding!.resolve(TextDirection.ltr).left;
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
    final bar = tester.getRect(progress);
    final title = tester.getRect(find.byKey(const ValueKey('header-title')));
    expect(bar.left, closeTo(title.left, 1));
    expect(bar.width, closeTo(title.width, 8));
    expect(bar.top, greaterThan(title.bottom));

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
      AppSizes.headerTopGap +
          AppSizes.headerHeight +
          AppSizes.settingsContentTopGap,
    );
  });

  testWidgets('the header keeps its gap under the status bar', (tester) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();

    final header = tester.widget<Padding>(
      find.byKey(const ValueKey('app-header')),
    );
    // Tests carry no status-bar inset, so only the breathing room is left.
    expect((header.padding as EdgeInsets).top, AppSizes.headerTopGap);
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
    // The connection panel's CTA is the paper primary action.
    final primarySurface = tester.widget<AnimatedContainer>(
      find.descendant(of: primary, matching: find.byType(AnimatedContainer)),
    );
    expect(
      (primarySurface.decoration! as BoxDecoration).color,
      AppColors.paper,
    );

    expect(find.text('电池电量'), findsNothing);
    expect(find.text('设备信息'), findsNothing);

    final list = tester.widget<ListView>(
      find.descendant(
        of: find.byType(ConnectPage),
        matching: find.byType(ListView),
      ),
    );
    expect(
      (list.padding! as EdgeInsets).top,
      AppSizes.headerTopGap + AppSizes.headerHeight + AppSizes.contentTopGap,
    );

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pump();
    // The setup content crossfades out (§5.4 setup swap) rather than cutting.
    await tester.pump(Motion.base);

    expect(find.text('最近拍摄'), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-primary')), findsNothing);
  });

  testWidgets('iOS guides the join through Settings and connects on return', (
    tester,
  ) async {
    await _phoneSize(tester);
    // iOS cannot join a network from inside the app or read which one it is
    // on, so reaching the camera is the only proof the user joined.
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final pairing = FakePairingService(
      capabilities: const PairingCapabilities(
        nfc: false,
        wifiJoin: false,
        secureStorage: true,
      ),
    )..savedPasswords['DIRECT-A:ILCE-6000'] = 'A1B2C3D4';
    var joined = false;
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
      // The camera only answers once the phone is on its network.
      clientFactory: (_) => joined ? FakeDlnaClient() : _UnreachableClient(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    Future<void> settle() async {
      // The quick look retries once after 600 ms.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }

    Future<void> returnToApp() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await settle();
    }

    await tester.pumpWidget(_wrap(ConnectPage(controller: controller)));
    await tester.pumpAndSettle();

    // The first tap looks for the camera; not on its network, so the join
    // guide opens with everything Settings will ask for.
    await tester.tap(find.byKey(const ValueKey('connect-primary')));
    await settle();
    expect(controller.pairingPhase, PairingPhase.manual);
    expect(find.text('在设置中加入相机 Wi-Fi'), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('connect-join-ssid'))).data,
      'DIRECT-A:ILCE-6000',
    );
    // The password is masked until revealed.
    final password = find.byKey(const ValueKey('connect-join-password'));
    expect(tester.widget<Text>(password).data, '••••••••');
    await tester.tap(find.byKey(const ValueKey('connect-reveal-password')));
    await tester.pump();
    expect(tester.widget<Text>(password).data, 'A1B2C3D4');
    // iOS has no public link to the Wi-Fi list (the Settings URL lands on the
    // app's own page under「App」), so the route is written out instead.
    expect(
      find.text('点「前往设置」，进入「无线局域网」，选择 DIRECT-A:ILCE-6000'),
      findsOneWidget,
    );
    expect(find.text('前往设置加入 Wi-Fi'), findsNothing);
    expect(
      find.byKey(const ValueKey('connect-failure-wifi-settings')),
      findsNothing,
    );

    // The main action is what Settings will ask for: the password, copied.
    expect(find.text('前往设置'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('connect-primary')));
    await tester.pump();
    await tester.pump();
    expect(copied, contains('A1B2C3D4'));
    expect(pairing.settingsHomeOpened, isTrue);
    expect(pairing.wifiSettingsOpened, isFalse);
    expect(find.text('已复制密码。在「无线局域网」里选择相机网络后粘贴'), findsOneWidget);

    // Back without joining: the app looks, and says it found nothing
    // instead of silently showing the same instructions again.
    await returnToApp();
    expect(controller.isConnected, isFalse);
    expect(controller.manualJoinMissed, isTrue);
    expect(find.text('还没有找到相机'), findsOneWidget);
    expect(find.textContaining('还没有连上 DIRECT-A:ILCE-6000'), findsOneWidget);

    // "已加入，立即连接" gets the same quick answer, not a long retry loop.
    await tester.tap(find.byKey(const ValueKey('connect-manual-confirm')));
    await settle();
    expect(controller.isConnected, isFalse);
    expect(find.text('还没有找到相机'), findsOneWidget);

    // Joined in Settings: coming back connects with no extra tap.
    joined = true;
    await returnToApp();
    expect(controller.isConnected, isTrue);
    expect(controller.pairingPhase, PairingPhase.paired);
    expect(find.byKey(const ValueKey('connect-manual-confirm')), findsNothing);
    expect(find.text('最近拍摄'), findsOneWidget);

    // Flutter verifies this debug variable before teardown callbacks run.
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('iOS connects in one tap when already on the camera Wi-Fi', (
    tester,
  ) async {
    await _phoneSize(tester);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    final controller = CameraController(
      settings: AppSettings(
        ddUrl: 'http://camera/DmsDesc.xml',
        cameras: [
          PairedCamera(
            ssid: 'DIRECT-A:ILCE-6000',
            ddUrl: 'http://camera/DmsDesc.xml',
            source: PairingSource.manual,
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
      pairingService: FakePairingService(
        capabilities: const PairingCapabilities(
          nfc: false,
          wifiJoin: false,
          secureStorage: true,
        ),
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrap(ConnectPage(controller: controller)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('connect-primary')));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    // No detour through Settings when the camera already answers.
    expect(controller.isConnected, isTrue);
    expect(
      find.byKey(const ValueKey('connect-join-credentials')),
      findsNothing,
    );
    expect(find.text('最近拍摄'), findsOneWidget);

    debugDefaultTargetPlatformOverride = null;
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
    expect(_headerTitleSize(tester), AppText.title.fontSize);

    final deviceMore = find.byKey(const ValueKey('header-device-more'));
    expect(deviceMore, findsOneWidget);
    expect(
      find.descendant(of: deviceMore, matching: _byGlyph(AppGlyph.more)),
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
    // §4.2: the toast names the loss; the action offers the reconnect.
    expect(find.text('与相机的连接已断开'), findsOneWidget);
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
    // Only the scrolling settings page has content behind the capsule here.
    expect(find.byKey(const ValueKey('bottom-nav-surface')), findsOneWidget);
    Finder navBlur() => find.descendant(
      of: find.byKey(const ValueKey('bottom-nav')),
      matching: find.byType(BackdropFilter),
    );
    expect(navBlur(), findsNothing);

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    expect(navBlur(), findsNothing);

    await tester.tap(find.byKey(const ValueKey('nav-settings')));
    await tester.pumpAndSettle();
    expect(navBlur(), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-connect')));
    await tester.pumpAndSettle();
    expect(navBlur(), findsNothing);
    // Taps keep the scale feedback but must not paint a ripple over the
    // content behind the frosted capsule.
    expect(
      find.descendant(
        of: find.byType(AppFloatingTabBar),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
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

  testWidgets('add camera offers a distinct Nikon PTP/IP entry', (
    tester,
  ) async {
    await _phoneSize(tester);
    final pairing = FakePairingService();
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pairing-manual')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('pairing-brand-nikon')));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('pairing-ptp-address-field')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('pairing-ssid-field')),
      'NIKON-WIFI',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pairing-password-field')),
      'NIKON1234',
    );
    await tester.enterText(
      find.byKey(const ValueKey('pairing-ptp-address-field')),
      'ptp://192.168.1.1:15740',
    );
    await tester.ensureVisible(find.byKey(const ValueKey('pairing-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pairing-submit')));
    await tester.pumpAndSettle();

    expect(controller.activeCamera?.adapterId, CameraBrand.nikon);
    expect(controller.activeCamera?.ddUrl, 'ptp://192.168.1.1:15740');
    expect(pairing.savedPasswords['NIKON-WIFI'], 'NIKON1234');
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
        find.descendant(of: deviceEntry, matching: _byGlyph(AppGlyph.more)),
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

  testWidgets('poster imports only the currently displayed photo', (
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
    await _settlePoster(tester);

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
    final dateTop = tester
        .getTopLeft(find.byKey(const ValueKey('poster-date')))
        .dy;
    // 34 above the seam, plus the block that holds the 58pt numeral, the
    // lens line and the details.
    expect(dateTop, closeTo(page.height * 2 / 3 - 34 - 115, 2));
    expect(find.byKey(const ValueKey('poster-date')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-strip')), findsOneWidget);
    expect(find.byKey(const ValueKey('recent-photo-0')), findsOneWidget);

    expect(find.text('导入'), findsOneWidget);
    expect(controller.downloadTasks, isEmpty);

    final strip = tester.widget<ListView>(
      find.byKey(const ValueKey('recent-strip')),
    );
    final delegate = strip.childrenDelegate as SliverChildBuilderDelegate;
    expect(delegate.childCount, 6);

    // Leave a different photo selected in the shared queue.
    await tester.tap(find.byKey(const ValueKey('poster-select-photo')));
    await tester.tap(find.byKey(const ValueKey('recent-photo-1')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('poster-import')));
    await tester.pumpAndSettle();

    expect(find.text('导入 1 张照片'), findsOneWidget);
    await tester.tap(find.text('开始导入'));
    // Let the sheet leave, but stop before the header's completed state
    // switches back to the pending count.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(controller.downloadTasks.single.photo.filename, 'DSC101.JPG');
    expect(controller.selectedPhotos.single.filename, 'DSC100.JPG');
    // The user stays on the poster and opens the queue from the same header.
    expect(find.byType(DownloadPage), findsNothing);
    final transfer = find.byKey(const ValueKey('header-downloads'));
    expect(transfer, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('app-header')),
        matching: transfer,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: transfer, matching: find.text('已完成')),
      findsOneWidget,
    );
    await tester.tap(transfer);
    await tester.pumpAndSettle();
    expect(find.byType(DownloadPage), findsOneWidget);
    // The transfer entry includes the other, still unsubmitted photo.
    expect(find.text('待下载'), findsOneWidget);
    expect(find.text('DSC100.JPG'), findsOneWidget);
    expect(find.text('DSC101.JPG'), findsOneWidget);
    expect(find.text('下载完成'), findsOneWidget);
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
    await _settlePoster(tester);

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
        hasLongPressAction: true,
        isButton: true,
        isSelected: true,
        hasSelectedState: true,
        isImage: true,
        hasTapAction: true,
      ),
    );
  });

  testWidgets('the poster captions the current photo with its EXIF', (
    tester,
  ) async {
    await _phoneSize(tester);
    final preview = File('test/fixtures/DSC03235_sm.jpg').readAsBytesSync();
    final requested = <String>[];
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
      photoMeta: PhotoMetaService(
        cache: const NoopThumbCache(),
        loader: (key, url) async {
          requested.add(key);
          return preview;
        },
      ),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        testPhoto(filename: 'DSC03235.JPG'),
        testPhoto(),
      ],
    );
    await _settlePoster(tester);

    // The lens gets its own frosted serif line; the camera details sit in the
    // small sans line under it.
    expect(find.text('E PZ 16-50mm F3.5-5.6 OSS'), findsOneWidget);
    expect(find.text('21:19 ISO400 F5.6 1/80 50mm'), findsOneWidget);
    final page = tester.getRect(find.byKey(const ValueKey('poster-page')));
    final action = tester.getRect(find.byKey(const ValueKey('poster-import')));
    final meta = tester.getRect(find.byKey(const ValueKey('poster-meta')));
    expect(action.bottom, closeTo(meta.bottom, 1));
    expect(meta.right, lessThan(action.left));
    expect(
      action.right,
      closeTo(page.right - AppSizes.pageHorizontalPadding, 1),
    );
    final lens = tester.widget<FrostedPosterText>(
      find.byKey(const ValueKey('poster-lens')),
    );
    expect(lens.text, 'E PZ 16-50mm F3.5-5.6 OSS');
    expect(lens.style.fontFamily, 'Didot');
    // Android has no Didot, so the bundled Prata takes the second hop.
    // `Georgia` must stay out of the list: Android's font config aliases it to
    // `serif`, which used to swallow the line into Noto Serif.
    expect(lens.style.fontFamilyFallback, kPosterSerifFallback);
    final date = tester.widget<FrostedPosterText>(
      find.byKey(const ValueKey('poster-date')),
    );
    expect(date.style.fontFamilyFallback, kPosterSerifFallback);
    expect(lens.frosted, isTrue);
    // The count is no longer one of the photo lines.
    expect(find.text('2 张照片'), findsNothing);
    expect(requested, contains('item-DSC03235.JPG|JPEG_SM'));

    // Swiping asks for the next photo's own EXIF and keeps the line.
    await tester.drag(
      find.byKey(const ValueKey('poster-pages')),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    expect(requested, contains('item-DSC03230.JPG|JPEG_SM'));
    expect(find.text('E PZ 16-50mm F3.5-5.6 OSS'), findsOneWidget);
    expect(find.text('21:19 ISO400 F5.6 1/80 50mm'), findsOneWidget);
  });

  testWidgets(
    'the poster moves exposure into the lens line when no lens was recorded',
    (tester) async {
      await _phoneSize(tester);
      final controller = CameraController(
        settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
        settingsStore: MemorySettingsStore(),
        downloader: NoopDownloader(),
        clientFactory: (_) => FakeDlnaClient(),
        wifiNameService: const NoopWifiNameService(),
        photoMeta: _FixedPhotoMeta(
          PhotoExif(
            takenAt: DateTime(2026, 11, 2, 21, 19, 13),
            iso: 400,
            aperture: 5.6,
            shutterSeconds: 1 / 80,
            focalMillimeters: 50,
          ),
        ),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(IemApp(controller: controller));
      await tester.pumpAndSettle();
      controller.debugSeed(
        phase: ConnectionPhase.connected,
        device: testDevice(),
        photos: [testPhoto(filename: 'DSC03235.JPG')],
      );
      await _settlePoster(tester);

      expect(find.byKey(const ValueKey('poster-lens')), findsNothing);
      final exposure = tester.widget<FrostedPosterText>(
        find.byKey(const ValueKey('poster-exposure')),
      );
      expect(exposure.text, 'ISO400 1/80 F5.6');
      expect(exposure.style.fontFamily, 'Didot');
      expect(exposure.frosted, isTrue);
      // The third line is the clock alone; ISO and the exposure stay on the
      // serif line instead of repeating below.
      final meta = tester.widget<Text>(
        find.byKey(const ValueKey('poster-meta')),
      );
      expect(meta.data, '21:19');
      expect(find.text('21:19 ISO400 F5.6 1/80 50mm'), findsNothing);
    },
  );

  testWidgets(
    'the recent strip appends six photos at a time after a user swipe to the end',
    (tester) async {
      await _phoneSize(tester);
      final controller = buildTestController();
      addTearDown(controller.dispose);
      controller.debugSeed(
        phase: ConnectionPhase.connected,
        photos: [for (var i = 0; i < 38; i++) testPhoto(filename: 'REC$i.JPG')],
      );
      await tester.pumpWidget(IemApp(controller: controller));
      await _settlePoster(tester);

      final strip = find.byKey(const ValueKey('recent-strip'));
      int count() =>
          tester.widget<ListView>(strip).childrenDelegate.estimatedChildCount!;
      expect(count(), 6);
      await tester.drag(strip, const Offset(-50, 0));
      await tester.pumpAndSettle();
      expect(count(), 6);

      final position = tester.widget<ListView>(strip).controller!.position;
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(count(), 6);
      position.jumpTo(0);
      await tester.pumpAndSettle();

      for (final expected in [12, 18, 24, 30, 36, 38, 38]) {
        // Position near the end without relying on a particular fling distance.
        position.jumpTo(position.maxScrollExtent - 60);
        await tester.pumpAndSettle();
        await tester.drag(strip, const Offset(-95, 0));
        await tester.pumpAndSettle();
        expect(count(), expected);
      }
    },
  );

  testWidgets('home and album share one editable pending download queue', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      photos: [
        testPhoto(filename: 'DSC03233.JPG'),
        testPhoto(filename: 'DSC03232.JPG'),
      ],
    );
    await tester.pumpWidget(IemApp(controller: controller));
    await _settlePoster(tester);

    final queue = find.byKey(const ValueKey('header-downloads'));
    await tester.tap(find.byKey(const ValueKey('poster-select-photo')));
    await tester.pumpAndSettle();
    expect(controller.selectedCount, 1);
    expect(tester.widget<GlassPill>(queue).semanticLabel, '下载，1 张待下载照片');
    expect(
      find.descendant(of: queue, matching: find.text('待下载')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: queue, matching: find.text('1')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();
    await tester.longPress(_albumTile('DSC03232.JPG'));
    await tester.pumpAndSettle();
    expect(controller.selectedCount, 2);
    await tester.tap(find.byKey(const ValueKey('selection-cancel')));
    await tester.pumpAndSettle();
    expect(controller.selectionMode, isFalse);
    await tester.tap(queue);
    await tester.pumpAndSettle();

    expect(find.byType(DownloadPage), findsOneWidget);
    expect(find.text('待下载'), findsOneWidget);
    expect(find.text('DSC03233.JPG'), findsOneWidget);
    expect(find.text('DSC03232.JPG'), findsOneWidget);
    await tester.tap(find.byTooltip('移除 DSC03233.JPG'));
    await tester.pumpAndSettle();
    expect(find.text('DSC03233.JPG'), findsNothing);
    expect(find.text('下载 1 张'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('queue-clear-selection')));
    await tester.pumpAndSettle();
    expect(controller.selectedCount, 0);
    expect(controller.downloadTasks, isEmpty);
    expect(find.text('待下载'), findsNothing);
    expect(find.text('暂无下载任务'), findsWidgets);
  });

  testWidgets('the header download entry carries progress across tabs', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);
    final photo = testPhoto();
    controller.debugSeed(phase: ConnectionPhase.connected, photos: [photo]);
    await tester.pumpWidget(IemApp(controller: controller));
    await _settlePoster(tester);

    final entry = find.byKey(const ValueKey('header-downloads'));
    final idleEntry = tester.element(entry);
    expect(
      find.descendant(of: entry, matching: find.byType(Text)),
      findsNothing,
    );
    expect(tester.widget<GlassPill>(entry).semanticLabel, '下载');
    controller.debugSeedDownloadTasks([
      DownloadTask(id: 'transfer', photo: photo, res: photo.original!)
        ..status = DownloadStatus.downloading
        ..progress = 0.5
        ..received = 50
        ..total = 100,
    ]);
    await tester.pump(Motion.busyDelay);
    await tester.pumpAndSettle();

    void expectProgressInHeader() {
      expect(entry, findsOneWidget);
      expect(tester.element(entry), same(idleEntry));
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('app-header')),
          matching: entry,
        ),
        findsOneWidget,
      );
      final ring = find.descendant(
        of: entry,
        matching: find.byType(ProgressRing),
      );
      expect(tester.widget<ProgressRing>(ring).value, 0.5);
      expect(
        find.descendant(of: entry, matching: find.text('下载中')),
        findsOneWidget,
      );
    }

    expectProgressInHeader();
    for (final tab in ['nav-album', 'nav-settings']) {
      await tester.tap(find.byKey(ValueKey(tab)));
      await tester.pumpAndSettle();
      expectProgressInHeader();
    }
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.byType(DownloadPage), findsOneWidget);
    expect(find.text(photo.filename), findsOneWidget);
  });

  testWidgets('the recent heading omits the count and keeps the link aligned', (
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
    await _settlePoster(tester);

    expect(find.text('最近拍摄'), findsOneWidget);
    expect(find.text('6 张'), findsNothing);
    expect(find.text('6 张照片'), findsNothing);
    // The link's own content ends on the page gutter, not 8dp inside it.
    final page = tester.getRect(find.byKey(const ValueKey('poster-page')));
    final chevron = tester.getRect(_byGlyph(AppGlyph.chevron));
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
    // The poster's edge frost comes from the photo, not the live backdrop.
    // The tab bar sits on a smooth tint here, but still blurs other tabs.
    final tabBlur = find.descendant(
      of: find.byKey(const ValueKey('bottom-nav-surface')),
      matching: find.byType(BackdropFilter),
    );
    expect(tabBlur, findsNothing);
    // The top frost stops around the title instead of covering a third of
    // the photo.
    final page = tester.getSize(find.byKey(const ValueKey('poster-page')));
    expect(
      tester.getSize(find.byKey(const ValueKey('poster-top-frost'))).height,
      closeTo(page.height / 4, 0.5),
    );
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('header-title')))
          .style
          ?.color,
      AppColors.ink,
    );
  });

  testWidgets('the frosted poster title survives tab transitions', (
    tester,
  ) async {
    // Regression: the poster converted the header title's position during
    // build, while the tab fade-through still had an unlaid-out
    // FractionalTranslation above it ("RenderBox was not laid out").
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await controller.addCamera(
      const CameraCredentials(
        ssid: 'DIRECT-7A2B:ILCE-6000',
        password: 'A1B2C3D4',
        modelName: 'ILCE-6000',
      ),
    );
    await tester.pump();
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [testPhoto()],
    );
    for (var round = 0; round < 2; round++) {
      for (final tab in [
        'nav-album',
        'nav-connect',
        'nav-settings',
        'nav-connect',
      ]) {
        await tester.tap(find.byKey(ValueKey(tab)));
        for (var frame = 0; frame < 24; frame++) {
          await tester.pump(const Duration(milliseconds: 16));
          expect(tester.takeException(), isNull);
        }
      }
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('poster-header-title')), findsOneWidget);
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

  testWidgets('the connect card keeps scanning until the first page lands', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController(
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
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrap(ConnectPage(controller: controller)));
    await tester.pumpAndSettle();

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      albumLoading: true,
    );
    await tester.pump();

    // Reading the first photos is the last stage of the connection: the card
    // keeps its scan animation and staged list instead of yielding to a
    // skeleton, so the wait never swaps to a second loading treatment.
    final card = tester.widget<AfBrackets>(
      find.byKey(const ValueKey('connect-af')),
    );
    expect(card.state, AfState.hunt);
    expect(find.text('正在连接相机'), findsOneWidget);
    expect(
      tester
          .widget<PulseDot>(
            find.descendant(
              of: find.byKey(const ValueKey('connect-step-album')),
              matching: find.byType(PulseDot),
            ),
          )
          .tone,
      DotTone.busy,
    );
    expect(find.text('最近拍摄'), findsNothing);
    expect(find.textContaining('正在同步最近拍摄'), findsNothing);

    // The empty album hands the page back once the read is done.
    controller.debugSeed(albumLoading: false);
    await tester.pump();
    expect(find.text('最近拍摄'), findsOneWidget);
    expect(find.text('相机里还没有照片'), findsOneWidget);

    // A camera with photos goes straight to the poster instead. The poster
    // was already there at rest (no attempt was watched), so there is no
    // lock hold: only the setup swap, which finishes within `base`.
    controller.debugSeed(photos: [testPhoto()]);
    await tester.pump();
    await tester.pump(Motion.base);
    expect(find.byKey(const ValueKey('poster-page')), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-af')), findsNothing);
  });

  testWidgets('the album stays on the darkroom canvas in every state', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    Color surface() => tester
        .widget<ColoredBox>(find.byKey(const ValueKey('album-surface')))
        .color;
    Color? titleColor() => tester
        .widget<Text>(find.byKey(const ValueKey('header-title')))
        .style
        ?.color;

    // One surface family (§3.1): no light-to-night flip when photos land.
    expect(surface(), AppColors.canvas);
    expect(titleColor(), AppColors.ink);
    expect(find.byType(HeaderBackdrop), findsOneWidget);

    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
    );
    await tester.pumpAndSettle();
    expect(surface(), AppColors.canvas);

    controller.debugSeed(
      photos: [
        testPhoto(filename: 'DSC03233.JPG'),
        testPhoto(filename: 'DSC03232.JPG'),
      ],
    );
    await tester.pumpAndSettle();
    expect(surface(), AppColors.canvas);
    expect(titleColor(), AppColors.ink);
    expect(find.byKey(const ValueKey('header-select')), findsOneWidget);
  });

  testWidgets('the album is a three-column wall under serif date headings', (
    tester,
  ) async {
    await _phoneSize(tester);
    final controller = buildTestController();
    addTearDown(controller.dispose);
    // Dates are built around the current year, so the "name the year once it
    // changes" rule is exercised whenever this runs.
    final year = DateTime.now().year;
    final newer = DateTime(year, 11, 2);
    final older = DateTime(year - 1, 9, 25);
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      albumLoading: false,
    );
    controller.debugSeedDateGroups({
      newer: [
        testPhoto(filename: 'DSC03233.JPG', bucketTitle: '$year-11-2'),
        testPhoto(filename: 'DSC03232.JPG', bucketTitle: '$year-11-2'),
        testPhoto(filename: 'DSC03231.JPG', bucketTitle: '$year-11-2'),
      ],
      older: [
        testPhoto(filename: 'DSC03230.JPG', bucketTitle: '${year - 1}-9-25'),
      ],
    });

    await tester.pumpWidget(IemApp(controller: controller));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-album')));
    await tester.pumpAndSettle();

    // One heading per day, in the poster's serif and its month/day form.
    final heading = tester.widget<Text>(find.text('11/2'));
    expect(heading.style?.fontFamily, kPosterSerifFamily);
    expect(heading.style?.fontFamilyFallback, kPosterSerifFallback);
    expect(heading.style?.color, AppColors.ink);
    expect(find.text('9/25'), findsOneWidget);
    // The year stays out of the way until it changes.
    expect(find.text('${_weekdays[newer.weekday - 1]} · 3 张'), findsOneWidget);
    expect(
      find.text('${year - 1} · ${_weekdays[older.weekday - 1]} · 1 张'),
      findsOneWidget,
    );

    // Pictures only: no filename or size captions under the thumbnails.
    expect(find.textContaining('DSC0323'), findsNothing);
    expect(find.textContaining('MB'), findsNothing);

    // Three square tiles share a row inside the page gutter.
    final first = tester.getRect(_albumTile('DSC03233.JPG'));
    final third = tester.getRect(_albumTile('DSC03231.JPG'));
    expect(first.left, AppSizes.pageHorizontalPadding);
    expect(third.right, closeTo(390 - AppSizes.pageHorizontalPadding, 0.01));
    expect(third.top, first.top);
    expect(first.width, closeTo(first.height, 0.01));
    // The heading sits on the same left edge as the grid, give or take the
    // serif's optical trim.
    expect(
      tester.getTopLeft(find.text('11/2')).dx,
      closeTo(AppSizes.pageHorizontalPadding, 2.5),
    );
    // The older day starts below the newer day's grid.
    expect(tester.getTopLeft(find.text('9/25')).dy, greaterThan(first.bottom));
  });

  testWidgets('raw photos carry a small Raw tag on their album tile', (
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
        testPhoto(filename: 'DSC03234.ARW'),
      ],
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: _albumTile('DSC03234.ARW'),
        matching: find.text('Raw'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: _albumTile('DSC03233.JPG'),
        matching: find.text('Raw'),
      ),
      findsNothing,
    );
    // The tag is a corner mark, not a caption under the picture.
    final tile = tester.getRect(_albumTile('DSC03234.ARW'));
    final badge = tester.getRect(
      find.descendant(
        of: _albumTile('DSC03234.ARW'),
        matching: find.text('Raw'),
      ),
    );
    expect(tile.contains(badge.center), isTrue);
    expect(badge.center.dx, lessThan(tile.center.dx));
    expect(badge.center.dy, greaterThan(tile.center.dy));
  });

  testWidgets('album selection is paper, and the tab bar carries the actions', (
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
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('selection-action-bar')), findsNothing);
    expect(
      tester.widget<AppFloatingTabBar>(find.byType(AppFloatingTabBar)).actions,
      isNull,
    );

    await tester.longPress(_albumTile('DSC03233.JPG'));
    await tester.pumpAndSettle();

    // The capsule swaps its tabs for 完成 · 全选 · 下载 N 张 (§4.2).
    expect(
      tester.widget<AppFloatingTabBar>(find.byType(AppFloatingTabBar)).actions,
      isNotNull,
    );
    expect(find.text('下载 1 张'), findsOneWidget);
    // The header turns into the rolling selection count.
    expect(_headerTitle(tester), '已选择');
    expect(
      find.byKey(const ValueKey('header-selection-count')),
      findsOneWidget,
    );

    // Selection is shown with paper, never a hue: a dark tick on a paper
    // disc, popped in.
    final check = tester.widget<GlyphIcon>(
      find.descendant(
        of: _albumTile('DSC03233.JPG'),
        matching: _byGlyph(AppGlyph.check),
      ),
    );
    expect(check.color, AppColors.onPaper);
    // Nothing dims the photographs being chosen between.
    expect(
      find.descendant(
        of: _albumTile('DSC03232.JPG'),
        matching: find.byWidgetPredicate(
          (w) => w is ColoredBox && w.color == const Color(0x61000000),
        ),
      ),
      findsNothing,
    );

    // Finishing restores the tabs and keeps selected photos queued.
    await tester.tap(find.byKey(const ValueKey('selection-cancel')));
    await tester.pumpAndSettle();
    expect(controller.selectionMode, isFalse);
    expect(
      tester.widget<AppFloatingTabBar>(find.byType(AppFloatingTabBar)).actions,
      isNull,
    );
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

    expect(_albumTile('DSC03233.JPG'), findsOneWidget);
    expect(_albumTile('DSC03230.JPG'), findsOneWidget);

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
    expect(_albumTile('DSC03230.JPG'), findsOneWidget);
    expect(_albumTile('DSC03233.JPG'), findsNothing);
    expect(_headerSubtitle(tester), '2026-9-25 · 1 张');

    await tester.tap(find.byKey(const ValueKey('album-date-filter-clear')));
    await tester.pumpAndSettle();

    expect(controller.selectedDate, isNull);
    expect(find.byKey(const ValueKey('album-date-filter-bar')), findsNothing);
    expect(_albumTile('DSC03233.JPG'), findsOneWidget);
    expect(_albumTile('DSC03230.JPG'), findsOneWidget);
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
      AppSizes.headerTopGap +
          AppSizes.headerHeight +
          AppSizes.albumContentTopGap,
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

    expect(_albumTile('DSC03233.JPG'), findsOneWidget);
    expect(_albumTile('DSC03232.JPG'), findsOneWidget);
    // The thumbnail no longer carries a "原图预览" badge; tapping the tile is
    // the documented way into the preview.
    expect(find.text('原图预览'), findsNothing);

    await tester.tap(_albumTile('DSC03233.JPG'));
    await tester.pumpAndSettle();

    // Full file details now live in the info sheet, leaving the image clear.
    // Originals do not load over the network in this widget test.
    expect(find.byTooltip('关闭预览'), findsOneWidget);
    await tester.tap(find.byTooltip('照片信息'));
    await tester.pumpAndSettle();
    expect(find.text('DSC03233.JPG'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭照片信息'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭预览'));
    await tester.pumpAndSettle();

    await tester.longPress(_albumTile('DSC03233.JPG'));
    await tester.pump();
    expect(controller.selectionMode, isTrue);
    expect(controller.selectedCount, 1);

    // In selection mode a tap toggles instead of opening the preview.
    await tester.tap(_albumTile('DSC03232.JPG'));
    await tester.pump();
    expect(controller.selectedCount, 2);
    expect(find.byTooltip('关闭预览'), findsNothing);
    expect(controller.isPhotoSelected(controller.photos[1].id), isTrue);

    await tester.tap(_albumTile('DSC03232.JPG'));
    await tester.pump();
    expect(controller.selectedCount, 1);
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
      tester.getCenter(_albumTile('DSC03233.JPG')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.selectionMode, isTrue);
    expect(controller.selectedCount, 1);

    // Dragging across a second thumbnail paints it. The selection bar shifts
    // the grid down, so the target is measured after the bar appeared.
    await gesture.moveTo(tester.getCenter(_albumTile('DSC03232.JPG')));
    await tester.pump();
    expect(controller.selectedCount, 2);
    expect(controller.isPhotoSelected('item-DSC03232.JPG'), isTrue);

    // The run ends with the finger.
    await gesture.up();
    await tester.pump();
    expect(controller.selectedCount, 2);

    // Holding a selected thumbnail wipes the run instead: the tile under the
    // finger is deselected immediately and the drag deselects the next one.
    await tester.tap(_albumTile('DSC03231.JPG'));
    await tester.pump();
    expect(controller.selectedCount, 3);

    final wipe = await tester.startGesture(
      tester.getCenter(_albumTile('DSC03233.JPG')),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(controller.selectedCount, 2);
    await wipe.moveTo(tester.getCenter(_albumTile('DSC03232.JPG')));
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

    await tester.longPress(_albumTile('DSC03233.JPG'));
    await tester.pump();
    await tester.tap(_albumTile('DSC03232.JPG'));
    await tester.pump();

    expect(find.text('已选择 2 张照片'), findsOneWidget);
    // The primary action sits in the tab-bar capsule, under the thumb.
    await tester.tap(find.byKey(const ValueKey('selection-download')));
    await tester.pumpAndSettle();

    expect(find.text('下载 2 张照片'), findsOneWidget);
    expect(find.text('开始下载'), findsOneWidget);
    expect(find.text('预计大小'), findsOneWidget);
    // The sheet shows the quality and the count in the card below, so the
    // prose only names the destination instead of repeating them.
    expect(find.text('照片将保存到系统相册。'), findsOneWidget);
    expect(find.textContaining('同时下载'), findsNothing);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('下载 2 张照片'), findsNothing);
    expect(controller.selectionMode, isTrue);

    await tester.tap(find.byKey(const ValueKey('selection-cancel')));
    await tester.pumpAndSettle();
    expect(controller.selectionMode, isFalse);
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

    await tester.tap(find.byKey(const ValueKey('quality-standard')));
    await tester.pumpAndSettle();
    expect(controller.settings.quality, TransferQuality.standard);
    expect(
      tester
          .widget<Text>(
            find.byKey(const ValueKey('settings-quality-description')),
          )
          .data,
      TransferQuality.standard.description,
    );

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
    final addressField = find.byKey(const ValueKey('camera-address-field'));
    await tester.enterText(addressField, 'invalid');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('请输入以 http://、https:// 或 ptp:// 开头的完整地址'), findsOneWidget);
    expect(tester.widget<TextField>(addressField).decoration?.errorText, '');
    expect(controller.ddUrl, isNot('invalid'));

    await tester.enterText(
      addressField,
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
    expect(find.byType(AboutPage), findsOneWidget);
    expect(find.text('Relay'), findsOneWidget);
    expect(find.text('未连接'), findsOneWidget);
    await tester.tap(find.byTooltip('返回设置'));
    await tester.pumpAndSettle();
    expect(find.byType(AboutPage), findsNothing);
    expect(find.text('关于我们'), findsOneWidget);
  });
}

/// Finds a [GlyphIcon] showing [glyph] (the app no longer uses Material
/// [Icon]s, so `find.byIcon` cannot match them).
Finder _byGlyph(AppGlyph glyph) =>
    find.byWidgetPredicate((w) => w is GlyphIcon && w.glyph == glyph);

/// A camera the phone cannot reach yet (not on its Wi-Fi).
class _UnreachableClient extends FakeDlnaClient {
  @override
  Future<DeviceDescription> connect() async =>
      throw const SocketException('No route to host');
}
