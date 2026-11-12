import 'dart:async';

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart'
    hide ProgressiveBlur;
import 'package:progressive_background_blur/progressive_background_blur.dart';

import 'app/app_surface.dart';
import 'app/app_theme.dart';
import 'app/home_shell.dart';
import 'core/app_config.dart';
import 'state/camera_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Precompile the progressive-blur shader so the glass header is already
  // blurred on its first frame. Unsupported platforms make this a no-op.
  try {
    await ProgressiveBlur.precache();
  } catch (_) {
    // The header still paints its scrim; only the blur is skipped.
  }
  // Pre-warm the glass shaders. This is async disk-to-RAM I/O only, but doing
  // it before runApp keeps the first glass overlay from rasterising a
  // placeholder frame.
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
      // MaterialApp owns ThemeMode; without this bridge glass borders and
      // shadows follow the OS brightness instead of the app theme.
      brightnessResolver: Theme.maybeBrightnessOf,
      child: MaterialApp(
        title: AppConfig.appName,
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        builder: (context, child) => Material(
          // Glass widgets are Material-free; Text still needs a Material
          // ancestor to avoid the debug yellow-underline fallback.
          type: MaterialType.transparency,
          child: MediaQuery.withClampedTextScaling(
            minScaleFactor: 1,
            maxScaleFactor: 1.3,
            child: child!,
          ),
        ),
        home: AppSurface(child: HomeShell(controller: _controller)),
      ),
    );
  }
}
