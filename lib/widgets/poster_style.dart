import 'package:flutter/material.dart';

import '../app/app_theme.dart';

/// The poster's visual language, shared by the album and original viewer.
const String kPosterSerifFamily = 'Didot';

/// Android falls through to the bundled Didone, not Georgia (an alias to
/// Noto Serif on Android). Keep serif only as the last fallback.
const List<String> kPosterSerifFallback = ['PosterSerif', 'serif'];

/// A filled index mark, not a frame around the photograph. The poster strip
/// uses brightness and this small white tab to identify its current frame.
class PosterSelectionMark extends StatelessWidget {
  const PosterSelectionMark({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 26,
      height: 5,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.paper,
          borderRadius: BorderRadius.all(Radius.circular(3)),
          boxShadow: [BoxShadow(color: Color(0x66000000), blurRadius: 6)],
        ),
      ),
    );
  }
}
