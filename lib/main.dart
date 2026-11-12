import 'dart:async';

import 'package:flutter/material.dart';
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
    return MaterialApp(
      title: AppConfig.appName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: 1,
        maxScaleFactor: 1.3,
        child: child!,
      ),
      home: AppSurface(child: HomeShell(controller: _controller)),
    );
  }
}
