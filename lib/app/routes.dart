import 'package:flutter/material.dart';

import 'motion.dart';

/// Shared-axis X route (§5.4): the new page arrives from +28 dp and fades in
/// over the shell on the emphasised curve; the pop leaves faster on the exit
/// curve. Reduced motion keeps only the fade.
///
/// The shell itself stays put: the photo viewer is also a page route but is
/// transparent, so a shell that drifted with every push would vanish behind
/// it.
class SharedAxisRoute<T> extends PageRouteBuilder<T> {
  SharedAxisRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: Motion.move,
        reverseTransitionDuration: Motion.base,
        pageBuilder: (context, _, _) => builder(context),
        transitionsBuilder: _transition,
      );

  static Widget _transition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final reduced = Motion.reduced(context);
    final forward = animation.status != AnimationStatus.reverse;
    final curved = CurvedAnimation(
      parent: animation,
      curve: forward ? Motion.emph : Motion.exit,
    );
    if (reduced) return FadeTransition(opacity: animation, child: child);
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (context, child) => Opacity(
        opacity: curved.value.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(28 * (1 - curved.value), 0),
          child: child,
        ),
      ),
    );
  }
}
