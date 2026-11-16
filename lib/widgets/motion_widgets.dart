import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../app/motion.dart';

/// Press feedback without a ripple (§4.3): scale in over [Motion.tap], back
/// over [Motion.fast]. Under reduced motion the scale is dropped.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.scale = 0.97,
    this.behavior = HitTestBehavior.opaque,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double scale;
  final HitTestBehavior behavior;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down == down) return;
    setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final reduced = Motion.reduced(context);
    return GestureDetector(
      behavior: widget.behavior,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      child: AnimatedScale(
        scale: _down && !reduced ? widget.scale : 1,
        duration: _down ? Motion.tap : Motion.fast,
        curve: Motion.settle,
        child: widget.child,
      ),
    );
  }
}

/// Swaps a child (usually text) with the header-swap spec (§5.4): the old
/// value leaves upward in [Motion.fadeOut], the new one rises in over
/// [Motion.fadeIn]. Keyed on [swapKey] (defaults to the child's key).
class FadeSwap extends StatelessWidget {
  const FadeSwap({
    super.key,
    required this.child,
    this.swapKey,
    this.offset = 6,
    this.alignment = Alignment.centerLeft,
  });

  final Widget child;
  final Object? swapKey;
  final double offset;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return AnimatedSwitcher(
      duration: reduced ? Motion.reducedFade : Motion.fadeIn,
      reverseDuration: Motion.fadeOut,
      switchInCurve: Motion.settle,
      switchOutCurve: Motion.exit,
      layoutBuilder: (current, previous) => Stack(
        alignment: alignment,
        clipBehavior: Clip.none,
        children: [...previous, ?current],
      ),
      transitionBuilder: (child, animation) {
        final incoming = child.key == ValueKey<Object?>(swapKey ?? child.key);
        if (reduced) return FadeTransition(opacity: animation, child: child);
        final dy = incoming ? offset : -offset;
        return FadeTransition(
          opacity: animation,
          child: AnimatedBuilder(
            animation: animation,
            builder: (context, inner) => Transform.translate(
              offset: Offset(0, dy * (1 - animation.value)),
              child: inner,
            ),
            child: child,
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey<Object?>(swapKey ?? child.key),
        child: child,
      ),
    );
  }
}

/// A number that rolls when it changes (§5.6 count roll): the old value
/// slides out, the new one in, direction following the sign of the change.
class RollingCount extends StatefulWidget {
  const RollingCount({
    super.key,
    required this.value,
    required this.style,
    this.format,
  });

  final int value;
  final TextStyle style;
  final String Function(int value)? format;

  @override
  State<RollingCount> createState() => _RollingCountState();
}

class _RollingCountState extends State<RollingCount> {
  int _direction = 1;

  @override
  void didUpdateWidget(RollingCount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _direction = widget.value > oldWidget.value ? 1 : -1;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.format?.call(widget.value) ?? '${widget.value}';
    final style = widget.style.copyWith(fontFeatures: AppText.tabular);
    final reduced = Motion.reduced(context);
    return ClipRect(
      child: AnimatedSwitcher(
        duration: reduced ? Duration.zero : const Duration(milliseconds: 200),
        reverseDuration: reduced ? Duration.zero : Motion.fast,
        switchInCurve: Motion.settle,
        switchOutCurve: Motion.exit,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [...previous, ?current],
        ),
        transitionBuilder: (child, animation) {
          final incoming = child.key == ValueKey(text);
          final from = incoming ? 0.7 * _direction : -0.7 * _direction;
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(0, from),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: Text(text, key: ValueKey(text), style: style),
      ),
    );
  }
}

/// The tab container (§5.4 fade-through). All children stay alive like an
/// [IndexedStack]; on a change the outgoing page fades out in
/// [Motion.fadeOut], then the incoming page fades in while rising 8 dp.
class FadeThroughIndexedStack extends StatefulWidget {
  const FadeThroughIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<FadeThroughIndexedStack> createState() =>
      _FadeThroughIndexedStackState();
}

class _FadeThroughIndexedStackState extends State<FadeThroughIndexedStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.fadeOut + Motion.fadeIn,
    value: 1,
  );
  late int _current = widget.index;
  int? _previous;

  static final double _split =
      Motion.fadeOut.inMilliseconds /
      (Motion.fadeOut + Motion.fadeIn).inMilliseconds;

  @override
  void didUpdateWidget(FadeThroughIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == _current) return;
    _previous = _current;
    _current = widget.index;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = 1;
      _previous = null;
      return;
    }
    _controller.forward(from: 0).whenCompleteOrCancel(() {
      if (mounted) setState(() => _previous = null);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final outT = (t / _split).clamp(0.0, 1.0);
        final inT = ((t - _split) / (1 - _split)).clamp(0.0, 1.0);
        final inEased = Motion.settle.transform(inT);
        final outEased = Motion.exit.transform(outT);
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              _slot(
                i,
                visible: i == _current || i == _previous,
                opacity: i == _current
                    ? (_previous == null ? 1 : inEased)
                    : (i == _previous ? 1 - outEased : 0),
                dy: i == _current && _previous != null ? 8 * (1 - inEased) : 0,
              ),
          ],
        );
      },
    );
  }

  Widget _slot(
    int i, {
    required bool visible,
    required double opacity,
    required double dy,
  }) {
    final active = i == _current;
    return Offstage(
      offstage: !visible,
      child: TickerMode(
        enabled: visible,
        child: IgnorePointer(
          ignoring: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: Opacity(
              opacity: opacity.clamp(0.0, 1.0),
              child: Transform.translate(
                offset: Offset(0, dy),
                child: KeyedSubtree(
                  key: ValueKey('fade-through-$i'),
                  child: widget.children[i],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Photo "develop" (§5.1): opacity comes up over the first 35 %, while
/// brightness and saturation rise from a dim, grey print to the real image.
class Develop extends StatelessWidget {
  const Develop({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.duration = Motion.develop,
    this.curve = Motion.settle,
  });

  final Widget child;
  final Duration delay;
  final Duration duration;
  final Curve curve;

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    final total = reduced
        ? Motion.reducedFade
        : duration + delay;
    final start = reduced || total == Duration.zero
        ? 0.0
        : delay.inMicroseconds / total.inMicroseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      child: child,
      builder: (context, raw, child) {
        final local = start >= 1
            ? raw
            : ((raw - start) / (1 - start)).clamp(0.0, 1.0);
        if (local >= 1) return child!;
        if (reduced) return Opacity(opacity: local, child: child);
        final t = curve.transform(local);
        return Opacity(
          opacity: (local / 0.35).clamp(0.0, 1.0),
          child: ColorFiltered(
            colorFilter: ColorFilter.matrix(developMatrix(t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Brightness .35→1 and saturation .1→1 as one colour matrix.
List<double> developMatrix(double t) {
  final b = 0.35 + 0.65 * t;
  final s = 0.1 + 0.9 * t;
  const lr = 0.2126, lg = 0.7152, lb = 0.0722;
  final sr = (1 - s) * lr, sg = (1 - s) * lg, sb = (1 - s) * lb;
  return [
    (sr + s) * b, sg * b, sb * b, 0, 0, //
    sr * b, (sg + s) * b, sb * b, 0, 0, //
    sr * b, sg * b, (sb + s) * b, 0, 0, //
    0, 0, 0, 1, 0,
  ];
}

enum DotTone { live, warn, danger, busy, idle }

/// Status dot (§3.8): 7 dp. `busy` pings continuously in ink; entering
/// `danger` pings twice. Loops stop under reduced motion.
class PulseDot extends StatefulWidget {
  const PulseDot({super.key, required this.tone, this.size = 7});

  final DotTone tone;
  final double size;

  @override
  State<PulseDot> createState() => _PulseDotState();
}

class _PulseDotState extends State<PulseDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ping = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  Color get _color => switch (widget.tone) {
    DotTone.live => AppColors.live,
    DotTone.warn => AppColors.warn,
    DotTone.danger => AppColors.danger,
    DotTone.busy => AppColors.ink,
    DotTone.idle => AppColors.ink4,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(initial: true);
  }

  @override
  void didUpdateWidget(PulseDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tone != widget.tone) _sync();
  }

  void _sync({bool initial = false}) {
    if (Motion.reduced(context)) {
      _ping.stop();
      _ping.value = 0;
      return;
    }
    if (widget.tone == DotTone.busy) {
      if (!_ping.isAnimating) _ping.repeat();
    } else if (widget.tone == DotTone.danger && !initial) {
      _ping.duration = const Duration(milliseconds: 900);
      _ping.forward(from: 0).whenComplete(() {
        if (mounted && widget.tone == DotTone.danger) {
          _ping.forward(from: 0);
        }
      });
    } else {
      _ping.stop();
      _ping.value = 0;
    }
  }

  @override
  void dispose() {
    _ping.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = _color;
    return SizedBox.square(
      dimension: widget.size,
      child: AnimatedBuilder(
        animation: _ping,
        builder: (context, _) {
          final t = Motion.exit.transform(_ping.value);
          return Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              if (_ping.value > 0)
                Transform.scale(
                  scale: 1 + 2.2 * t,
                  child: Container(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: 0.6 * (1 - t)),
                    ),
                  ),
                ),
              AnimatedContainer(
                duration: Motion.base,
                curve: Motion.swap,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
            ],
          );
        },
      ),
    );
  }
}

enum AfState { idle, hunt, lock, fail }

/// The signature motif (§3.7): four camera focus brackets. They hunt while
/// connecting, snap inward and blink twice on lock, blink three times on a
/// failure.
class AfBrackets extends StatefulWidget {
  const AfBrackets({
    super.key,
    required this.state,
    this.width = 132,
    this.height = 92,
    this.child,
  });

  final AfState state;
  final double width;
  final double height;
  final Widget? child;

  @override
  State<AfBrackets> createState() => _AfBracketsState();
}

class _AfBracketsState extends State<AfBrackets> with TickerProviderStateMixin {
  late final AnimationController _hunt = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  late final AnimationController _blink = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );
  int _blinksLeft = 0;

  @override
  void initState() {
    super.initState();
    _blink.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _blink.reverse();
      } else if (status == AnimationStatus.dismissed && _blinksLeft > 0) {
        _blinksLeft--;
        _blink.forward();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(null);
  }

  @override
  void didUpdateWidget(AfBrackets oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) _sync(oldWidget.state);
  }

  void _sync(AfState? previous) {
    final reduced = Motion.reduced(context);
    if (widget.state == AfState.hunt && !reduced) {
      if (!_hunt.isAnimating) _hunt.repeat(reverse: true);
    } else {
      _hunt.stop();
      _hunt.value = 0;
    }
    if (previous == null || reduced) return;
    if (widget.state == AfState.lock || widget.state == AfState.fail) {
      _blinksLeft = widget.state == AfState.lock ? 1 : 2;
      _blink.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _hunt.dispose();
    _blink.dispose();
    super.dispose();
  }

  Color get _color => switch (widget.state) {
    AfState.idle => AppColors.ink4,
    AfState.hunt => AppColors.ink2,
    AfState.lock => AppColors.live,
    AfState.fail => AppColors.danger,
  };

  @override
  Widget build(BuildContext context) {
    final locked = widget.state == AfState.lock;
    return Semantics(
      label: switch (widget.state) {
        AfState.idle => '相机未连接',
        AfState.hunt => '正在连接相机',
        AfState.lock => '相机已连接',
        AfState.fail => '连接失败',
      },
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.child != null) widget.child!,
            AnimatedBuilder(
              animation: Listenable.merge([_hunt, _blink]),
              builder: (context, _) {
                final huntScale =
                    1 - 0.07 * Motion.swap.transform(_hunt.value);
                return TweenAnimationBuilder<double>(
                  tween: Tween(end: locked ? 1 : 0),
                  duration: Motion.of(context, Motion.move),
                  curve: Motion.emph,
                  builder: (context, lock, _) => Transform.scale(
                    scale: huntScale * (1 - 0.18 * lock),
                    child: Opacity(
                      opacity: 1 - 0.85 * _blink.value,
                      child: TweenAnimationBuilder<Color?>(
                        tween: ColorTween(end: _color),
                        duration: Motion.base,
                        builder: (context, color, _) => CustomPaint(
                          size: Size(widget.width, widget.height),
                          painter: _BracketPainter(color ?? _color),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _BracketPainter extends CustomPainter {
  const _BracketPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const arm = 22.0;
    const r = 4.0;
    final w = size.width - 1, h = size.height - 1;
    void corner(double x, double y, double sx, double sy) {
      final path = Path()
        ..moveTo(x, y + sy * arm)
        ..lineTo(x, y + sy * r)
        ..arcToPoint(
          Offset(x + sx * r, y),
          radius: const Radius.circular(r),
          clockwise: sx * sy > 0,
        )
        ..lineTo(x + sx * arm, y);
      canvas.drawPath(path, paint);
    }

    corner(1, 1, 1, 1);
    corner(w, 1, -1, 1);
    corner(1, h, 1, -1);
    corner(w, h, -1, -1);
  }

  @override
  bool shouldRepaint(_BracketPainter oldDelegate) => oldDelegate.color != color;
}

/// A circular progress ring for the transfer pill and transfer rows.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    this.size = 22,
    this.color = AppColors.paper,
    this.stroke = 2.2,
  });

  final double? value;
  final double size;
  final Color color;
  final double stroke;

  @override
  Widget build(BuildContext context) {
    final value = this.value;
    if (value == null) {
      return SizedBox.square(
        dimension: size,
        child: CircularProgressIndicator(
          strokeWidth: stroke,
          color: color,
          backgroundColor: AppColors.line2,
        ),
      );
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0.0, 1.0)),
      duration: Motion.of(context, Motion.base),
      builder: (context, v, _) => SizedBox.square(
        dimension: size,
        child: CustomPaint(painter: _RingPainter(v, color, stroke)),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.value, this.color, this.stroke);

  final double value;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final track = Paint()
      ..color = AppColors.line2
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(rect, 0, math.pi * 2, false, track);
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color;
}

/// Fades and lifts each child in turn (§5.5 sheet entrance): 12 dp, 80 ms
/// lead plus 30 ms per child, up to six children.
class StaggeredEntrance extends StatelessWidget {
  const StaggeredEntrance({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (index >= 6 || Motion.reduced(context)) return child;
    final delay = 80 + 30 * index;
    final total = Duration(milliseconds: delay + Motion.base.inMilliseconds);
    final start = delay / total.inMilliseconds;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: total,
      child: child,
      builder: (context, raw, child) {
        final t = Motion.settle.transform(
          ((raw - start) / (1 - start)).clamp(0.0, 1.0),
        );
        if (t >= 1) return child!;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 12 * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Text that swaps with the header-swap spec (§5.4) while keeping exactly one
/// widget carrying [textKey]: the outgoing copy is unkeyed, so finders and
/// semantics always see the current value.
class SwapText extends StatefulWidget {
  const SwapText(
    this.text, {
    super.key,
    this.textKey,
    required this.style,
    this.maxLines = 1,
    this.overflow = TextOverflow.ellipsis,
    this.textAlign = TextAlign.left,
  });

  final String text;
  final Key? textKey;
  final TextStyle style;
  final int maxLines;
  final TextOverflow overflow;
  final TextAlign textAlign;

  @override
  State<SwapText> createState() => _SwapTextState();
}

class _SwapTextState extends State<SwapText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.fadeOut + const Duration(milliseconds: 200),
    value: 1,
  );
  String? _previous;

  static const double _split = 90 / 290;

  @override
  void didUpdateWidget(SwapText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text == widget.text) return;
    if (Motion.reduced(context)) {
      _previous = null;
      _controller.value = 1;
      return;
    }
    _previous = oldWidget.text;
    _controller.forward(from: 0).whenCompleteOrCancel(() {
      if (mounted) setState(() => _previous = null);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Text _text(String value, {Key? key}) => Text(
    value,
    key: key,
    maxLines: widget.maxLines,
    overflow: widget.overflow,
    textAlign: widget.textAlign,
    style: widget.style,
  );

  @override
  Widget build(BuildContext context) {
    final current = _text(widget.text, key: widget.textKey);
    if (_previous == null) return current;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = _controller.value;
        final outT = Motion.exit.transform((t / _split).clamp(0.0, 1.0));
        final inT = Motion.settle.transform(
          ((t - _split) / (1 - _split)).clamp(0.0, 1.0),
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (outT < 1)
              ExcludeSemantics(
                child: Opacity(
                  opacity: 1 - outT,
                  child: Transform.translate(
                    offset: Offset(0, -6 * outT),
                    child: _text(_previous!),
                  ),
                ),
              ),
            Opacity(
              opacity: inT,
              child: Transform.translate(
                offset: Offset(0, 6 * (1 - inT)),
                child: current,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Fades its child in while it rises [offset] dp, after [delay] (§5.4 poster
/// meta stagger, §5.5 entrances).
///
/// The entrance starts when [play] first becomes true (on mount by default),
/// so it can be keyed to an event such as a photo finishing its load rather
/// than to the widget mounting. Until then the child is laid out and
/// hit-testable but transparent; its semantics stay available. It runs once.
class Rise extends StatefulWidget {
  const Rise({
    super.key,
    required this.child,
    this.play = true,
    this.delay = Duration.zero,
    this.duration = Motion.base,
    this.offset = const Offset(0, 10),
  });

  final Widget child;
  final bool play;
  final Duration delay;
  final Duration duration;
  final Offset offset;

  @override
  State<Rise> createState() => _RiseState();
}

class _RiseState extends State<Rise> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _maybeStart();
  }

  @override
  void didUpdateWidget(Rise oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeStart();
  }

  void _maybeStart() {
    if (_started || !widget.play) return;
    _started = true;
    if (Motion.reduced(context)) {
      _controller.duration = Motion.reducedFade;
    } else {
      _controller.duration = widget.delay + widget.duration;
    }
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    final total = widget.delay + widget.duration;
    final start = reduced || total == Duration.zero
        ? 0.0
        : widget.delay.inMicroseconds / total.inMicroseconds;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        final raw = _started ? _controller.value : 0.0;
        final local = start >= 1
            ? raw
            : ((raw - start) / (1 - start)).clamp(0.0, 1.0);
        final t = reduced ? local : Motion.settle.transform(local);
        return Opacity(
          opacity: t,
          alwaysIncludeSemantics: true,
          child: Transform.translate(
            offset: reduced ? Offset.zero : widget.offset * (1 - t),
            child: child,
          ),
        );
      },
    );
  }
}

/// Hero shuttle for the photo shared between a grid tile and the viewer
/// (§5.4): the flying copy keeps the destination's content and rounds its
/// corners from the tile's [AppRadius.xs] to the viewer's square edge on the
/// emphasised curve, and back on the way home, so the photo reads as one
/// continuous object instead of a square that snaps round on landing.
Widget photoHeroShuttle(
  BuildContext flightContext,
  Animation<double> animation,
  HeroFlightDirection flightDirection,
  BuildContext fromHeroContext,
  BuildContext toHeroContext,
) {
  final hero = toHeroContext.widget as Hero;
  final curved = CurvedAnimation(
    parent: animation,
    curve: Motion.emph,
    reverseCurve: Motion.emph.flipped,
  );
  return AnimatedBuilder(
    animation: curved,
    child: hero.child,
    builder: (context, child) => ClipRRect(
      borderRadius: BorderRadius.circular(
        AppRadius.xs * (1 - curved.value).clamp(0.0, 1.0),
      ),
      child: child,
    ),
  );
}

/// NFC waiting (§5.8): three rings scale 1 → 2.6 and fade out, 1800 ms each,
/// 600 ms apart, around a small core. Under reduced motion the rings are not
/// drawn; the core alone carries the state.
class NfcWaves extends StatefulWidget {
  const NfcWaves({super.key, this.size = 44, this.child});

  /// Diameter of the core disc; the rings grow out of it.
  final double size;
  final Widget? child;

  @override
  State<NfcWaves> createState() => _NfcWavesState();
}

class _NfcWavesState extends State<NfcWaves>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.reduced(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    final core = Container(
      width: widget.size,
      height: widget.size,
      decoration: const BoxDecoration(
        color: AppColors.raised3,
        shape: BoxShape.circle,
      ),
      child: Center(child: widget.child),
    );
    return SizedBox.square(
      dimension: widget.size * 2.6,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (!reduced)
            for (var i = 0; i < 3; i++)
              AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = (_controller.value + i / 3) % 1.0;
                  final eased = Motion.settle.transform(t);
                  return Transform.scale(
                    scale: 1 + 1.6 * eased,
                    child: Container(
                      width: widget.size,
                      height: widget.size,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.ink.withValues(
                            alpha: 0.35 * (1 - t),
                          ),
                          width: 1.5,
                        ),
                      ),
                    ),
                  );
                },
              ),
          core,
        ],
      ),
    );
  }
}
