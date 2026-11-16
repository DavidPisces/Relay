import 'package:flutter/material.dart';

import 'motion.dart';

/// Shared-axis X route (§5.4): the new page arrives from +28 dp and fades in
/// on the emphasised curve; the pop leaves faster on the exit curve. The
/// shell underneath steps 24 dp the other way and fades out with it, through
/// [delegatedTransition], so only this route moves the shell: the
/// transparent photo viewer provides none, and the shell stays put behind
/// it. Reduced motion keeps only the fades.
class SharedAxisRoute<T> extends PageRouteBuilder<T> {
  SharedAxisRoute({required WidgetBuilder builder, super.settings})
    : super(
        transitionDuration: Motion.enterMove,
        reverseTransitionDuration: Motion.base,
        pageBuilder: (context, _, _) => _EdgeSwipeBack(child: builder(context)),
        transitionsBuilder: _transition,
      );

  @override
  DelegatedTransitionBuilder? get delegatedTransition => _shellExit;

  static Widget? _shellExit(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    bool allowSnapshotting,
    Widget? child,
  ) {
    final reduced = Motion.reduced(context);
    final curved = CurvedAnimation(
      parent: secondaryAnimation,
      curve: Motion.emph,
    );
    return AnimatedBuilder(
      animation: curved,
      child: child,
      builder: (context, child) {
        final t = curved.value.clamp(0.0, 1.0);
        return Opacity(
          opacity: 1 - t,
          child: reduced
              ? child
              : Transform.translate(offset: Offset(-24 * t, 0), child: child),
        );
      },
    );
  }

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

/// Edge swipe back (§5.4 route push): a drag that starts within 28 dp of the
/// leading edge moves the page 1:1 with the finger and pops once it passes
/// 35 % of the width or is flung right; otherwise it settles back. The
/// gesture still follows the finger under reduced motion (it is direct
/// manipulation), and the release does not overshoot.
class _EdgeSwipeBack extends StatefulWidget {
  const _EdgeSwipeBack({required this.child});

  final Widget child;

  @override
  State<_EdgeSwipeBack> createState() => _EdgeSwipeBackState();
}

class _EdgeSwipeBackState extends State<_EdgeSwipeBack>
    with SingleTickerProviderStateMixin {
  static const _edge = 28.0;

  late final AnimationController _settle = AnimationController(
    vsync: this,
    duration: Motion.base,
  )..addListener(() => setState(() => _dx = _settleFrom * (1 - _settle.value)));

  double _dx = 0;
  double _settleFrom = 0;
  bool _tracking = false;

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  void _start(DragStartDetails details) {
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    _tracking = canPop && details.localPosition.dx <= _edge;
    if (_tracking) _settle.stop();
  }

  void _update(DragUpdateDetails details) {
    if (!_tracking) return;
    setState(() => _dx = (_dx + details.delta.dx).clamp(0.0, double.infinity));
  }

  void _end(DragEndDetails details) {
    if (!_tracking) return;
    _tracking = false;
    final width = context.size?.width ?? 1;
    final velocity = details.primaryVelocity ?? 0;
    if (_dx > width * 0.35 || velocity > 700) {
      Navigator.of(context).maybePop();
      return;
    }
    _settleFrom = _dx;
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _start,
      onHorizontalDragUpdate: _update,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: () => _end(DragEndDetails()),
      child: Transform.translate(offset: Offset(_dx, 0), child: widget.child),
    );
  }
}
