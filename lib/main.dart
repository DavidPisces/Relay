import 'dart:async';

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'app/app_surface.dart';
import 'app/app_theme.dart';
import 'app/home_shell.dart';
import 'core/app_config.dart';
import 'state/camera_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The app keeps only two liquid-glass pieces: the progressive header blur
  // and the switches. Pre-warm their shaders before the first frame.
  await LiquidGlassWidgets.initialize();
  runApp(const IemApp());
}

class IemApp extends StatefulWidget {
  const IemApp({super.key, this.controller});

  /// Injectable for tests and previews; the app owns the controller otherwise.
  final CameraController? controller;

  @override
  State<IemApp> createState() => _IemAppState();
}

class _IemAppState extends State<IemApp> {
  late final CameraController _controller =
      widget.controller ?? CameraController();
  late final bool _ownsController = widget.controller == null;

  @override
  void initState() {
    super.initState();
    unawaited(_controller.init());
  }

  @override
  void dispose() {
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LiquidGlassWidgets.wrap(
      // MaterialApp owns ThemeMode; the remaining GlassSwitch pieces follow
      // the app theme rather than the OS brightness.
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: 1,
          maxScaleFactor: 1.3,
          child: child!,
        ),
        home: AppSurface(child: HomeShell(controller: _controller)),
      ),
    );
  }
}
