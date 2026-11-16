import '../../app/app_glyphs.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../app/app_theme.dart';
import '../../app/motion.dart';
import '../../core/exif/exif_summary.dart';
import '../../core/images/thumb_image.dart';
import '../../state/album_photo.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/glass_pill.dart';
import '../../widgets/motion_widgets.dart';
import '../../widgets/poster_style.dart';
import '../../widgets/transfer_pill.dart';
import '../album/download_flow.dart';
import '../album/photo_preview_page.dart';
import 'frosted_poster_text.dart';
import 'poster_tint.dart';

/// How much of the window the poster owns. Two thirds makes the page read as
/// "one photo" first and "a list" second.
const double kPosterRatio = 2 / 3;

// The strip previews the newest shots up to the user's 「最近拍摄张数」; the
// poster imports the same set, so the button can never disagree with what the
// carousel shows. The count is a preference: AppSettings.recentPhotoLimit.

/// Poster meta shares the page gutter with every other row, so the date, the
/// import pill and the header actions sit on one line.
const double _kMetaSide = AppSizes.pageHorizontalPadding;

/// The photo keeps running this far below the two-thirds line before it
/// dissolves. Without a tail the picture stops on a visible "detail ends
/// here" edge even when the colours match.
const double kPosterTail = 90;

/// Blur at the bottom of the tail, in logical pixels.
const double kTailBlurSigma = 22;

/// How far above the seam the darkening starts. It has to reach back past the
/// date, which is the only text sitting on the sharp part of the photo.
const double _kFadeLeadIn = 340;

/// Large serif digits carry a left side bearing the small sans meta line does
/// not, so the date is nudged left to sit optically on the same edge.
const double _kDateOpticalTrim = 4;
const double _kMetaBottom = 34;
const double _kDateSize = 58;
const double _kDateLineHeight = _kDateSize * 1.02;

/// The lens sits directly under the date as a second serif line, sharing the
/// photo's frosted fill. 21pt keeps even a long zoom name on one line on a
/// 360dp phone.
const double _kDateLensGap = 6;
const double _kLensSize = 21;
const double _kLensLineHeight = _kLensSize * 1.15;

/// Camera details (time, ISO, aperture, shutter, focal length) under the lens.
const double _kLensInfoGap = 8;
const double _kSubSize = 11;
const double _kSubLineHeight = _kSubSize * 1.3;

/// Reserved for the date, the lens line and the details. The date and the lens
/// are laid out at their own sizes (no text scaling) so the frosted shader can
/// be aligned to a constant origin; the details may scale up to 1.2, so the
/// block is sized for that case plus a point of slack.
const double _kDateBlockHeight =
    _kDateLineHeight +
    _kDateLensGap +
    _kLensLineHeight +
    _kLensInfoGap +
    _kSubLineHeight * 1.2 +
    1;

// The serif stack is shared with the album's date headings: see
// lib/widgets/poster_style.dart.

const TextStyle _kLensStyle = TextStyle(
  fontFamily: kPosterSerifFamily,
  fontFamilyFallback: kPosterSerifFallback,
  fontSize: _kLensSize,
  fontWeight: FontWeight.w400,
  height: 1.15,
  letterSpacing: 0.2,
);

/// Whether the poster date is filled with the photo's own blurred slice.
///
/// How long the poster's connection entrance takes from the moment it starts
/// until every line and strip tile has come to rest.
@visibleForTesting
const Duration kPosterEntranceSpan = _Entrance.span;

/// The connection entrance (§5.8 connected → poster), timed from the moment
/// the first photo starts to develop: the date, then the lens and readout,
/// then the import pill, then 最近拍摄 and its tiles one after another. Every
/// beat drifts in on [Motion.glide] (a soft landing with a ~2 % overshoot)
/// while its opacity eases in on [Motion.settle]; under reduced motion each
/// beat is a plain 150 ms fade.
abstract final class _Entrance {
  static const date = Duration(milliseconds: 260);
  static const lens = Duration(milliseconds: 360);
  static const pill = Duration(milliseconds: 440);
  static const heading = Duration(milliseconds: 500);
  static const _firstTile = 580;
  static const _tileStep = 60;
  static const tiles = 6;
  static const lineDuration = Duration(milliseconds: 520);
  static const _tileMs = 560;
  static const tileDuration = Duration(milliseconds: _tileMs);

  static Duration tile(int i) =>
      Duration(milliseconds: _firstTile + _tileStep * i.clamp(0, tiles - 1));

  /// When the whole cascade has come to rest (with a little slack).
  static const span = Duration(
    milliseconds: _firstTile + _tileStep * (tiles - 1) + _tileMs + 100,
  );

  static Widget rise({
    required bool play,
    required Duration at,
    required Widget child,
    Offset offset = const Offset(0, 14),
    double scale = 1,
    Duration duration = lineDuration,
    bool instant = false,
  }) => Rise(
    play: play,
    delay: at,
    duration: duration,
    offset: offset,
    scale: scale,
    curve: Motion.glide,
    instant: instant,
    child: child,
  );
}

/// Production style. Set to false to fall back to the cheap variant (white
/// glyphs, no offscreen composite) — e.g. from a startup check that flags a
/// low-end GPU. Both paths are wired, so the switch is one assignment.
bool posterDateFrosted = true;

/// Builds the poster's image provider. Tests swap it for a provider whose
/// load they control, to exercise the entrance at any loading speed.
@visibleForTesting
ImageProvider<Object> Function({
  required String id,
  required String profile,
  required String url,
})
posterImageResolver = posterImageFor;

/// How long the poster's details wait for the opening photo before they
/// enter on their own. A camera on a weak link can take seconds to hand over
/// the first frame; the date and the import action should not wait that long.
/// The photo still develops in whenever it lands.
const Duration kPosterRevealPatience = Duration(milliseconds: 1200);

/// The connect tab once a camera is connected and its album has landed: a
/// full-bleed poster carousel over a strip of the newest frames.
class PosterPage extends StatefulWidget {
  const PosterPage({super.key, required this.controller, this.onBrowseAll});

  final CameraController controller;
  final VoidCallback? onBrowseAll;

  @override
  State<PosterPage> createState() => _PosterPageState();
}

class _PosterPageState extends State<PosterPage> {
  final PageController _pager = PageController();
  final ScrollController _strip = ScrollController();
  int _index = 0;
  double _thumbSide = 120;

  /// Colour sampled from the photos' bottom edges, dimmed. The sheet under
  /// the poster starts from it so the photo fades in without a seam. One
  /// value drives both the field and the fade (§5.3), and it follows the
  /// pager every frame: while the finger drags, the colour lerps between the
  /// two neighbours' samples instead of waiting for the page to settle.
  final ValueNotifier<Color> _tint = ValueNotifier(AppColors.canvas);

  /// The opening photo's entrance (§5.4) is keyed to the image, not to this
  /// page mounting. The poster decodes at [kPosterDecodeWidth], a separate
  /// cache entry from the strip's thumbnails, so its first frame always lands
  /// some time after mount: a few milliseconds from the disk cache, seconds
  /// over the camera's Wi-Fi. An animation started at mount would finish on
  /// an empty slot and the photo would then pop in unanimated.
  ///
  /// [_revealStarted]: the photo began developing (or will never load), so
  /// the details may follow. [_revealDone]: the develop finished; it never
  /// replays for a rebuild, a page swipe or a cached image.
  bool _revealStarted = false;
  bool _revealDone = false;

  /// The page the poster opened on. Only this frame develops in; swiping to
  /// another page is navigation, not an arrival.
  late final int _revealIndex = _index;
  Timer? _revealPatience;

  void _markRevealStarted() {
    _revealPatience?.cancel();
    _revealPatience = null;
    if (_revealStarted || !mounted) return;
    setState(() => _revealStarted = true);
    // Strip tiles first built after this (by scrolling) appear at rest.
    _entranceTimer = Timer(_Entrance.span, () {
      if (mounted) setState(() => _entranceDone = true);
    });
  }

  /// Whether the connection entrance has finished playing.
  bool _entranceDone = false;
  Timer? _entranceTimer;

  void _markRevealed() {
    _markRevealStarted();
    if (_revealDone || !mounted) return;
    setState(() => _revealDone = true);
  }

  final Map<String, Color> _tints = {};
  final Set<String> _resolving = {};

  List<AlbumPhoto> get _photos => widget.controller.photos
      .take(widget.controller.recentPhotoLimit)
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _pager.addListener(_applyTint);
    _revealPatience = Timer(kPosterRevealPatience, _markRevealStarted);
    _syncTint();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _pager.removeListener(_applyTint);
    _revealPatience?.cancel();
    _entranceTimer?.cancel();
    _tint.dispose();
    _pager.dispose();
    _strip.dispose();
    super.dispose();
  }

  /// The album can grow or shrink under us; keep the page index inside.
  void _onControllerChanged() {
    final count = _photos.length;
    if (count == 0) return;
    if (_index >= count) {
      setState(() => _index = count - 1);
      _syncTint();
    }
  }

  void _selectPage(int index) {
    final count = _photos.length;
    if (count == 0) return;
    final target = index.clamp(0, count - 1).toInt();
    if (_pager.hasClients) {
      if (Motion.reduced(context)) {
        _pager.jumpToPage(target);
      } else {
        _pager.animateToPage(
          target,
          duration: Motion.move,
          curve: Motion.settle,
        );
      }
    }
    setState(() => _index = target);
    _keepThumbVisible(target);
    _syncTint();
  }

  /// Opens the viewer on [index], paging through the same batch the strip
  /// shows; closing flies the photo back into the poster frame.
  Future<void> _openViewer(int index) async {
    final photos = _photos;
    if (index < 0 || index >= photos.length) return;
    await Navigator.of(context).push(
      PhotoPreviewPage.route(
        controller: widget.controller,
        photos: photos,
        initialIndex: index,
        heroPrefix: 'poster-photo',
        onBeforeClose: (id) async {
          final i = _photos.indexWhere((photo) => photo.id == id);
          if (i >= 0 && i != _index) {
            if (_pager.hasClients) _pager.jumpToPage(i);
            _onPageChanged(i);
            await WidgetsBinding.instance.endOfFrame;
          }
        },
      ),
    );
  }

  void _onPageChanged(int index) {
    setState(() => _index = index);
    _keepThumbVisible(index);
    _syncTint();
  }

  /// Slides the strip so the current frame stays on screen — the strip is the
  /// carousel's index, not a second scroller with its own position.
  void _keepThumbVisible(int index) {
    if (!_strip.hasClients) return;
    final extent = _thumbSide + 8;
    final max = _strip.position.maxScrollExtent;
    final target = (index * extent).clamp(0.0, max).toDouble();
    if (Motion.reduced(context)) {
      _strip.jumpTo(target);
      return;
    }
    _strip.animateTo(target, duration: Motion.move, curve: Motion.settle);
  }

  /// Resolves the current page's tint and its neighbours', so a swipe in
  /// either direction already has both colours to lerp between.
  void _syncTint() {
    final photos = _photos;
    if (photos.isEmpty) return;
    final i = _index.clamp(0, photos.length - 1).toInt();
    for (final j in [i, i - 1, i + 1]) {
      if (j < 0 || j >= photos.length) continue;
      final photo = photos[j];
      final preview = photo.preview;
      if (preview == null) continue;
      final key = '${photo.id}|${preview.profile}';
      if (_tints.containsKey(key) || !_resolving.add(key)) continue;
      PosterTint.resolve(
        key,
        posterImageResolver(
          id: photo.id,
          profile: preview.profile,
          url: preview.url,
        ),
      ).then((sample) {
        _resolving.remove(key);
        if (!mounted || sample == null) return;
        _tints[key] = PosterTint.fieldColor(sample);
        _applyTint();
      });
    }
    _applyTint();
  }

  Color? _tintAt(int i) {
    final photos = _photos;
    if (i < 0 || i >= photos.length) return null;
    final preview = photos[i].preview;
    if (preview == null) return null;
    return _tints['${photos[i].id}|${preview.profile}'];
  }

  void _applyTint() {
    final page = _pager.hasClients && _pager.position.haveDimensions
        ? (_pager.page ?? _index.toDouble())
        : _index.toDouble();
    final lower = page.floor();
    final t = page - lower;
    final a = _tintAt(lower) ?? _tintAt(_index);
    final b = _tintAt(lower + 1) ?? a;
    if (a == null) return;
    _tint.value = Color.lerp(a, b, t)!;
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos;
    final index = _index.clamp(0, math.max(0, photos.length - 1)).toInt();
    final navInset = AppSizes.bottomNavInset(context);

    // The photo keeps the top two thirds, where a camera frame actually
    // composes; the bottom third is a colour sheet sampled from the photo's
    // own last rows. The split is measured against the space this page gets.
    return LayoutBuilder(
      key: const ValueKey('poster-page'),
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final photoHeight = size.height * kPosterRatio;
        // Tall enough to carry the status bar and the title, short enough to
        // leave the photo mostly sharp below them.
        final band = math.min(size.height / 4, photoHeight * 0.45);
        final tail = math.min(kPosterTail, photoHeight * 0.2);

        return Stack(
          children: [
            Positioned.fill(
              child: ValueListenableBuilder<Color>(
                valueListenable: _tint,
                builder: (context, color, _) => _Field(
                  color: color,
                  // Stay flat under the whole tail: the fade ends on exactly
                  // this colour, so the hand-off has no step.
                  flatUntil: (photoHeight + tail) / math.max(1, size.height),
                ),
              ),
            ),
            // The photo is taller than its composed area: the last [kPosterTail]
            // run under the heading and dissolve there.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: photoHeight + tail,
              child: _PosterPager(
                photos: photos,
                pager: _pager,
                onPageChanged: _onPageChanged,
                // Only the frame the poster opens on develops in; later
                // pages are a swipe, not an arrival.
                revealIndex: _revealIndex,
                revealDone: _revealDone,
                onRevealStarted: _markRevealStarted,
                onRevealed: _markRevealed,
                onOpen: _openViewer,
              ),
            ),
            // Out-of-focus tail: strongest at the bottom, so the picture goes
            // soft instead of stopping.
            Positioned(
              top: photoHeight - 60,
              left: 0,
              right: 0,
              height: tail + 60,
              child: const IgnorePointer(child: _TailBlur()),
            ),
            // The picture ends by becoming the sheet's colour instead of
            // stopping on an edge. Stops are pinned to the date and the seam
            // so the text never lands in a weak part of the ramp.
            Positioned(
              top: photoHeight - _kFadeLeadIn,
              left: 0,
              right: 0,
              height: _kFadeLeadIn + tail,
              child: IgnorePointer(
                child: ValueListenableBuilder<Color>(
                  valueListenable: _tint,
                  builder: (context, color, _) => _PhotoFade(
                    color: color,
                    dateAt:
                        (_kFadeLeadIn - _kMetaBottom - _kDateBlockHeight) /
                        (_kFadeLeadIn + tail),
                    seamAt: _kFadeLeadIn / (_kFadeLeadIn + tail),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: band,
              child: const IgnorePointer(child: _TopFrost()),
            ),
            Positioned(
              left: AppSizes.pageHorizontalPadding,
              right: AppSizes.pageHorizontalPadding,
              top: photoHeight - _kMetaBottom - _kDateBlockHeight,
              // The details follow the photo line by line (date, lens and
              // readout, import pill), 260 ms into its develop, or after
              // [kPosterRevealPatience] when the photo is slow.
              child: AnimatedBuilder(
                animation: _pager,
                builder: (context, child) {
                  // While the finger drags, the details step aside in
                  // proportion (1 − 2.2 × fraction) and return on settle;
                  // the new page's details arrive with them.
                  var fraction = 0.0;
                  if (_pager.hasClients && _pager.position.haveDimensions) {
                    final page = _pager.page ?? _index.toDouble();
                    fraction = (page - page.round()).abs();
                  }
                  final opacity = (1 - 2.2 * fraction).clamp(0.0, 1.0);
                  return Opacity(
                    opacity: opacity,
                    alwaysIncludeSemantics: true,
                    child: child,
                  );
                },
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.2,
                  child: _PosterMeta(
                    controller: widget.controller,
                    photos: photos,
                    index: index,
                    posterSize: Size(size.width, photoHeight),
                    entrance: _revealStarted,
                  ),
                ),
              ),
            ),
            Positioned(
              top: photoHeight,
              left: 0,
              right: 0,
              bottom: 0,
              child: _RecentSection(
                photos: photos,
                index: index,
                strip: _strip,
                bottomInset: navInset,
                onSelect: _selectPage,
                onBrowseAll: widget.onBrowseAll,
                onThumbSide: (side) => _thumbSide = side,
                entrance: _revealStarted,
                entranceDone: _entranceDone,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// The soft, blurred end of the photo: one graduated blur pass over the tail,
/// strongest where the picture finally dissolves.
class _TailBlur extends StatelessWidget {
  const _TailBlur();

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: ProgressiveBlur(
        maxSigma: kTailBlurSigma,
        direction: ProgressiveBlurDirection.bottomToTop,
        falloff: 1.3,
      ),
    );
  }
}

/// Fades the photo into the sheet colour above the seam, and all the way below
/// it. [dateAt] and [seamAt] are fractions of the band, so the ramp keeps the
/// same relationship to the text on every window height.
class _PhotoFade extends StatelessWidget {
  const _PhotoFade({
    required this.color,
    required this.dateAt,
    required this.seamAt,
  });

  final Color color;
  final double dateAt;
  final double seamAt;

  @override
  Widget build(BuildContext context) {
    final dateStop = dateAt.clamp(0.05, 0.85);
    final seamStop = math.max(seamAt, dateStop + 0.05).clamp(0.1, 0.95);
    return DecoratedBox(
      key: const ValueKey('poster-photo-fade'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color.withValues(alpha: 0),
            color.withValues(alpha: 0.58),
            color.withValues(alpha: 0.76),
            color,
          ],
          stops: [0, dateStop, seamStop, 1],
        ),
      ),
    );
  }
}

/// The sheet under the photo. Its top colour is the photo's own last colour,
/// so the fade above it is invisible; it deepens towards the page bottom.
class _Field extends StatelessWidget {
  const _Field({required this.color, required this.flatUntil});

  final Color color;

  /// Fraction of the page where the sheet may start deepening. Above it the
  /// sheet holds the sampled colour, because the photo is still fading into
  /// that exact value.
  final double flatUntil;

  @override
  Widget build(BuildContext context) {
    final flat = flatUntil.clamp(0.0, 0.98);
    return DecoratedBox(
      key: const ValueKey('poster-field'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color, color, Color.lerp(color, Colors.black, 0.72)!],
          stops: [0, flat, 1],
        ),
      ),
    );
  }
}

/// The photo carousel itself, inside the top two thirds.
class _PosterPager extends StatelessWidget {
  const _PosterPager({
    required this.photos,
    required this.pager,
    required this.onPageChanged,
    required this.revealIndex,
    required this.revealDone,
    required this.onRevealStarted,
    required this.onRevealed,
    required this.onOpen,
  });

  final List<AlbumPhoto> photos;
  final PageController pager;
  final ValueChanged<int> onOpen;
  final ValueChanged<int> onPageChanged;
  final int revealIndex;
  final bool revealDone;
  final VoidCallback onRevealStarted;
  final VoidCallback onRevealed;

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      key: const ValueKey('poster-pages'),
      controller: pager,
      itemCount: photos.length,
      onPageChanged: onPageChanged,
      // Tap the photo → viewer (§4.2 Poster). The frame flies as a Hero under
      // its own tag, so it never collides with the album tile kept mounted in
      // the other tab.
      itemBuilder: (context, i) => Semantics(
        button: true,
        label: '查看大图',
        child: GestureDetector(
          key: ValueKey('poster-open-$i'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onOpen(i),
          child: Hero(
            tag: 'poster-photo-${photos[i].id}',
            transitionOnUserGestures: true,
            flightShuttleBuilder: photoHeroShuttle,
            child: _PosterImage(
              photo: photos[i],
              reveal: !revealDone && i == revealIndex,
              onRevealStarted: onRevealStarted,
              onRevealed: onRevealed,
            ),
          ),
        ),
      ),
    );
  }
}

/// Frosted band behind the status bar and the device title.
class _TopFrost extends StatelessWidget {
  const _TopFrost();

  @override
  Widget build(BuildContext context) {
    return Stack(
      key: const ValueKey('poster-top-frost'),
      fit: StackFit.expand,
      children: [
        ClipRect(
          child: ProgressiveBlur(
            maxSigma: 46,
            direction: ProgressiveBlurDirection.topToBottom,
            falloff: 1.15,
          ),
        ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0x57000000),
                Color(0x42000000),
                Color(0x21000000),
                Color(0x0A000000),
                Color(0x00000000),
              ],
              stops: [0, 0.18, 0.46, 0.74, 1],
            ),
          ),
        ),
      ],
    );
  }
}

class _PosterImage extends StatelessWidget {
  const _PosterImage({
    required this.photo,
    this.reveal = false,
    this.onRevealStarted,
    this.onRevealed,
  });

  final AlbumPhoto photo;

  /// Play the develop-in when this photo's first frame arrives.
  final bool reveal;
  final VoidCallback? onRevealStarted;
  final VoidCallback? onRevealed;

  @override
  Widget build(BuildContext context) {
    final preview = photo.preview;
    if (preview == null) {
      // Nothing will ever load: do not hold the entrance open for it.
      if (reveal) _skipReveal();
      return const ColoredBox(
        key: ValueKey('poster-image'),
        color: Color(0xFF141414),
        child: SizedBox.expand(),
      );
    }
    return ColoredBox(
      key: const ValueKey('poster-image'),
      color: const Color(0xFF141414),
      // The develop scales the photo down from 1.05; keep the overshoot
      // inside this page instead of over its neighbour.
      child: ClipRect(
        child: Image(
          image: posterImageResolver(
            id: photo.id,
            profile: preview.profile,
            url: preview.url,
          ),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          // `frame` stays null until the first frame is decoded, then
          // carries its index. `wasSynchronouslyLoaded` is true when the
          // image was already decoded in memory. Either way the reveal gets
          // `loaded` only once there is a picture to develop.
          frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
            if (!reveal) return child;
            return _PosterReveal(
              loaded: frame != null || wasSynchronouslyLoaded,
              onStart: onRevealStarted,
              onDone: onRevealed,
              child: child,
            );
          },
          errorBuilder: (context, error, stackTrace) {
            if (reveal) _skipReveal();
            return const SizedBox.expand();
          },
        ),
      ),
    );
  }

  void _skipReveal() {
    final done = onRevealed;
    if (done == null) return;
    // Called from build: report after the frame, not during it.
    WidgetsBinding.instance.addPostFrameCallback((_) => done());
  }
}

/// The opening photo's entrance (§5.4 "connect → poster"): hidden until its
/// first frame is decoded, then over [Motion.develop] on the emphasised
/// curve it scales 1.05 → 1 while exposure and saturation come up like a
/// print in the developer tray; opacity reaches full in the first 30 %.
///
/// The controller only starts on [loaded], so the animation can never run
/// ahead of the image. It also waits while its tickers are muted (the
/// connect tab is behind another tab), so a photo that lands while the user
/// is elsewhere still develops when they come back instead of being skipped
/// in the background. Reduced motion keeps a 150 ms fade.
class _PosterReveal extends StatefulWidget {
  const _PosterReveal({
    required this.loaded,
    required this.child,
    this.onStart,
    this.onDone,
  });

  final bool loaded;
  final Widget child;
  final VoidCallback? onStart;
  final VoidCallback? onDone;

  @override
  State<_PosterReveal> createState() => _PosterRevealState();
}

class _PosterRevealState extends State<_PosterReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Motion.develop,
  );

  /// The forward has been scheduled; never schedule twice.
  bool _scheduled = false;
  bool _tickerEnabled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _controller.duration = Motion.reduced(context)
        ? Motion.reducedFade
        : Motion.develop;
    _maybeStart();
  }

  @override
  void didUpdateWidget(_PosterReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeStart();
  }

  void _maybeStart() {
    if (_scheduled || !widget.loaded || !_tickerEnabled) return;
    _scheduled = true;
    // Start after this frame: the decoded image is laid out and painted
    // hidden first, so the first visible frame is the animation's first
    // frame rather than a fully exposed flash.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onStart?.call();
      _controller.forward(from: 0).whenCompleteOrCancel(() {
        if (mounted) widget.onDone?.call();
      });
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = Motion.reduced(context);
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        // Same structure in every state, so the image never remounts
        // between "waiting" and "developing".
        final raw = _controller.value;
        final t = reduced ? raw : Motion.emph.transform(raw);
        final opacity = reduced ? raw : (raw / 0.3).clamp(0.0, 1.0);
        final scale = reduced ? 1.0 : 1.05 - 0.05 * t;
        return Opacity(
          key: const ValueKey('poster-reveal'),
          opacity: opacity,
          child: Transform.scale(
            scale: scale,
            child: ColorFiltered(
              colorFilter: ColorFilter.matrix(
                reduced || raw >= 1 ? _kIdentityMatrix : developMatrix(t),
              ),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

const List<double> _kIdentityMatrix = [
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0,
];

class _PosterMeta extends StatelessWidget {
  const _PosterMeta({
    required this.controller,
    required this.photos,
    required this.index,
    required this.posterSize,
    this.entrance = true,
  });

  final CameraController controller;
  final List<AlbumPhoto> photos;
  final int index;
  final Size posterSize;

  /// Plays the connection entrance ([_Entrance]) once this turns true.
  final bool entrance;

  String get _date {
    if (photos.isEmpty) return '';
    final date = photos[index].bucketDate ?? DateTime.now();
    return '${date.month}/${date.day}';
  }

  @override
  Widget build(BuildContext context) {
    final photo = photos.isEmpty ? null : photos[index];
    final preview = photo?.preview;
    // The frosted fill needs each line's top-left inside the poster. The block
    // is pinned there and lays its text out from the top, so both the layout
    // and the shaders read the same values.
    final origin = Offset(
      _kMetaSide,
      posterSize.height - _kMetaBottom - _kDateBlockHeight,
    );
    final lensOrigin = Offset(
      _kMetaSide,
      origin.dy + _kDateLineHeight + _kDateLensGap,
    );
    return SizedBox(
      height: _kDateBlockHeight,
      child: Row(
        // The action is the footer of the info stack: its bottom edge lands on
        // the details' bottom edge, beside it rather than below it.
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Entrance.rise(
                  play: entrance,
                  at: _Entrance.date,
                  offset: const Offset(0, 18),
                  child: preview != null
                      ? Transform.translate(
                          offset: const Offset(-_kDateOpticalTrim, 0),
                          child: FrostedPosterText(
                            key: const ValueKey('poster-date'),
                            text: _date,
                            style: const TextStyle(
                              fontFamily: kPosterSerifFamily,
                              fontFamilyFallback: kPosterSerifFallback,
                              fontSize: _kDateSize,
                              fontWeight: FontWeight.w400,
                              height: 1.02,
                              letterSpacing: 0.5,
                            ),
                            provider: posterImageFor(
                              id: photo!.id,
                              profile: preview.profile,
                              url: preview.url,
                            ),
                            posterSize: posterSize,
                            origin: Offset(
                              origin.dx - _kDateOpticalTrim,
                              origin.dy,
                            ),
                            frosted: posterDateFrosted,
                            sliceKey: '${photo.id}|${preview.profile}',
                          ),
                        )
                      : Text(
                          _date,
                          key: const ValueKey('poster-date'),
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(
                            color: AppColors.ink,
                            fontSize: _kDateSize,
                            height: 1.02,
                          ),
                        ),
                ),
                const SizedBox(height: _kDateLensGap),
                Expanded(
                  child: _Entrance.rise(
                    play: entrance,
                    at: _Entrance.lens,
                    offset: const Offset(0, 14),
                    child: _PosterMetaLine(
                      controller: controller,
                      photo: photo,
                      count: photos.length,
                      posterSize: posterSize,
                      lensOrigin: lensOrigin,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          _Entrance.rise(
            play: entrance,
            at: _Entrance.pill,
            offset: const Offset(0, 12),
            scale: 0.9,
            child: AnimatedOpacity(
              // §5.8 "connection lost": nothing can be imported until the
              // camera is back, so the action dims and stops answering.
              opacity: controller.isConnected ? 1 : 0.4,
              duration: Motion.of(context, Motion.fast),
              child: GlassPill(
                key: const ValueKey('poster-import'),
                onTap: photos.isEmpty || !controller.isConnected
                    ? null
                    : () {
                        TransferLaunch.from(context);
                        startPhotoDownloadFlow(
                          context,
                          controller,
                          photos,
                          import: true,
                        );
                      },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const GlyphIcon(
                      AppGlyph.arrow,
                      size: 15,
                      color: AppColors.ink,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '导入最近',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                        color: AppColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The lens and camera readout under the date.
///
/// The lens is a second frosted serif line, so the two most distinctive parts
/// of the frame — when and with what — share the same photo-derived colour.
/// Its column is narrower than the poster because the import action shares the
/// bottom row; a lens model that is too long is scaled down by a [FittedBox]
/// instead of ending in an ellipsis. The details stay in the small sans line
/// below, whose bottom edge is also the pill's. Both read the EXIF of the same
/// `JPEG_SM` preview the poster is already painting, so a swiped-to photo
/// gains its readout without another transfer. Until (or unless) the metadata
/// lands, the old count keeps the bottom line honest.
class _PosterMetaLine extends StatefulWidget {
  const _PosterMetaLine({
    required this.controller,
    required this.photo,
    required this.count,
    required this.posterSize,
    required this.lensOrigin,
  });

  final CameraController controller;
  final AlbumPhoto? photo;
  final int count;
  final Size posterSize;
  final Offset lensOrigin;

  @override
  State<_PosterMetaLine> createState() => _PosterMetaLineState();
}

class _PosterMetaLineState extends State<_PosterMetaLine> {
  static String? _keyFor(AlbumPhoto? photo) {
    final preview = photo?.preview;
    return preview == null ? null : '${photo!.id}|${preview.profile}';
  }

  @override
  void initState() {
    super.initState();
    _requestMeta();
  }

  @override
  void didUpdateWidget(_PosterMetaLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_keyFor(oldWidget.photo) != _keyFor(widget.photo)) {
      _requestMeta();
    }
  }

  void _requestMeta() {
    final preview = widget.photo?.preview;
    final key = _keyFor(widget.photo);
    if (key == null || preview == null) return;
    unawaited(widget.controller.photoMeta.ensure(key: key, url: preview.url));
  }

  @override
  Widget build(BuildContext context) {
    final key = _keyFor(widget.photo);
    final preview = widget.photo?.preview;
    return ListenableBuilder(
      listenable: widget.controller.photoMeta,
      builder: (context, _) {
        final exif = key == null
            ? null
            : widget.controller.photoMeta.exifFor(key);
        final lens = photoExifLensLine(exif);
        final camera = photoExifCameraLine(exif);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: _kLensLineHeight,
              child: lens != null && preview != null
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.topLeft,
                      child: FrostedPosterText(
                        key: const ValueKey('poster-lens'),
                        text: lens,
                        style: _kLensStyle,
                        provider: posterImageFor(
                          id: widget.photo!.id,
                          profile: preview.profile,
                          url: preview.url,
                        ),
                        posterSize: widget.posterSize,
                        origin: widget.lensOrigin,
                        frosted: posterDateFrosted,
                        sliceKey: '${widget.photo!.id}|${preview.profile}',
                      ),
                    )
                  : null,
            ),
            const SizedBox(height: _kLensInfoGap),
            const Spacer(),
            Text(
              camera ?? '${widget.count} 张照片',
              key: const ValueKey('poster-meta'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: _kSubSize,
                height: 1.3,
                letterSpacing: 0.2,
                color: AppColors.ink.withValues(alpha: 0.82),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _RecentSection extends StatelessWidget {
  const _RecentSection({
    required this.photos,
    required this.index,
    required this.strip,
    required this.bottomInset,
    required this.onSelect,
    required this.onBrowseAll,
    required this.onThumbSide,
    this.entrance = true,
    this.entranceDone = true,
  });

  /// Plays the cascade once this turns true: heading, then each tile.
  final bool entrance;

  /// The cascade has played; tiles built later appear at rest.
  final bool entranceDone;

  final List<AlbumPhoto> photos;
  final int index;
  final ScrollController strip;
  final double bottomInset;
  final ValueChanged<int> onSelect;
  final VoidCallback? onBrowseAll;

  /// Reports the square the strip actually got, so the carousel can scroll it
  /// to the right offset without guessing the heading's height.
  final ValueChanged<double> onThumbSide;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Entrance.rise(
            play: entrance,
            at: _Entrance.heading,
            offset: const Offset(0, 14),
            child: AppSectionHead(
              title: '最近拍摄',
              hint: '${photos.length} 张',
              large: true,
              padding: const EdgeInsets.fromLTRB(
                AppSizes.pageHorizontalPadding,
                14,
                AppSizes.pageHorizontalPadding,
                10,
              ),
              // The heading sits on the photo's field colour, not the canvas.
              titleColor: AppColors.ink,
              hintColor: AppColors.ink.withValues(alpha: 0.62),
              trailing: AppTextButton(
                key: const ValueKey('recent-browse-all'),
                label: '查看全部',
                color: AppColors.ink,
                flat: true,
                height: 30,
                // Only the left side is padded: the link's own content has to end
                // on the page gutter, like it does in the design, instead of
                // sitting 8dp inside it.
                padding: const EdgeInsets.only(left: 10),
                onPressed: onBrowseAll,
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '查看全部',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: 2),
                    GlyphIcon(AppGlyph.chevron, size: 16),
                  ],
                ),
              ),
            ),
          ),
          // The strip takes whatever the heading leaves; its tiles stay square
          // and capped, so a short window shrinks the strip instead of
          // overflowing the column.
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final side = constraints.maxHeight.clamp(64.0, 168.0);
                onThumbSide(side);
                return Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    height: side,
                    child: ListView.separated(
                      key: const ValueKey('recent-strip'),
                      controller: strip,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSizes.pageHorizontalPadding,
                      ),
                      physics: const BouncingScrollPhysics(),
                      itemCount: photos.length,
                      separatorBuilder: (context, i) =>
                          const SizedBox(width: 8),
                      // Each tile slides in from the right a beat after the
                      // last, so the strip fills like a contact sheet being
                      // laid down. Tiles past the first screen, or built by
                      // scrolling later, are simply there.
                      itemBuilder: (context, i) => _Entrance.rise(
                        play: entrance,
                        at: _Entrance.tile(i),
                        offset: const Offset(26, 0),
                        scale: 0.92,
                        duration: _Entrance.tileDuration,
                        instant: entranceDone || i >= _Entrance.tiles,
                        child: _RecentThumb(
                          key: ValueKey('recent-photo-$i'),
                          photo: photos[i],
                          side: side,
                          selected: i == index,
                          onTap: () => onSelect(i),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentThumb extends StatelessWidget {
  const _RecentThumb({
    super.key,
    required this.photo,
    required this.side,
    required this.selected,
    required this.onTap,
  });

  final AlbumPhoto photo;
  final double side;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final preview = photo.preview;
    final radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      selected: selected,
      label: '照片 ${photo.filename}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Stack(
          children: [
            AnimatedOpacity(
              opacity: selected ? 1 : 0.64,
              duration: Motion.fast,
              child: AnimatedContainer(
                duration: Motion.fast,
                curve: Motion.swap,
                width: side,
                height: side,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: AppColors.raised,
                ),
                child: preview == null
                    ? const SizedBox.expand()
                    : Image(
                        image: thumbImageFor(
                          id: photo.id,
                          profile: preview.profile,
                          url: preview.url,
                        ),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        filterQuality: FilterQuality.low,
                        errorBuilder: (context, error, stackTrace) =>
                            const SizedBox.expand(),
                      ),
              ),
            ),
            if (selected)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 8,
                child: Center(child: PosterSelectionMark()),
              ),
          ],
        ),
      ),
    );
  }
}
