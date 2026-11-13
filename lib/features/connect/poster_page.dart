import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../../app/app_theme.dart';
import '../../core/images/thumb_image.dart';
import '../../state/album_photo.dart';
import '../../state/camera_controller.dart';
import '../../widgets/app_widgets.dart';
import '../../widgets/glass_pill.dart';
import '../album/download_flow.dart';
import 'frosted_date_text.dart';
import 'poster_tint.dart';

/// How much of the window the poster owns. Two thirds makes the page read as
/// "one photo" first and "a list" second.
const double kPosterRatio = 2 / 3;

/// The strip previews this many of the newest shots; the poster imports the
/// same set, so the button can never disagree with what the carousel shows.
const int kRecentLimit = 12;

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
const double _kDateGap = 10;
const double _kSubSize = 11.5;
/// Reserved for the date, its meta line and the glass action: 58 * 1.02 for
/// the digits, [_kDateGap], then 11.5 * 1.3 for the count. The date is laid out
/// at its own size (no text scaling) so the frosted shader can be aligned to a
/// constant origin; the half point of slack keeps the row from overflowing
/// when a fallback serif rounds the line box up.
const double _kDateBlockHeight = 85;

/// Whether the poster date is filled with the photo's own blurred slice.
///
/// Production style. Set to false to fall back to the cheap variant (white
/// glyphs, no offscreen composite) — e.g. from a startup check that flags a
/// low-end GPU. Both paths are wired, so the switch is one assignment.
bool posterDateFrosted = true;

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

  /// Colour sampled from the current photo's bottom edge, dimmed. The sheet
  /// under the poster starts from this, so the photo can fade into it without
  /// leaving a seam.
  Color _fieldColor = const Color(0xFF151311);
  String? _tintKey;

  List<AlbumPhoto> get _photos =>
      widget.controller.photos.take(kRecentLimit).toList(growable: false);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    _syncTint();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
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
      _pager.animateToPage(
        target,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    }
    setState(() => _index = target);
    _keepThumbVisible(target);
    _syncTint();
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
    _strip.animateTo(
      (index * extent).clamp(0.0, max).toDouble(),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _syncTint() {
    final photos = _photos;
    if (photos.isEmpty) return;
    final photo = photos[_index.clamp(0, photos.length - 1).toInt()];
    final preview = photo.preview;
    if (preview == null) return;
    final key = '${photo.id}|${preview.profile}';
    _tintKey = key;
    PosterTint.resolve(
      key,
      posterImageFor(id: photo.id, profile: preview.profile, url: preview.url),
    ).then((sample) {
      if (!mounted || _tintKey != key || sample == null) return;
      setState(() => _fieldColor = PosterTint.fieldColor(sample));
    });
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
        final band = math.min(size.height / 3, photoHeight * 0.55);
        final tail = math.min(kPosterTail, photoHeight * 0.2);

        return Stack(
          children: [
            Positioned.fill(
              child: _Field(
                color: _fieldColor,
                // Stay flat under the whole tail: the fade ends on exactly
                // this colour, so the hand-off has no step.
                flatUntil: (photoHeight + tail) / math.max(1, size.height),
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
                child: _PhotoFade(
                  color: _fieldColor,
                  dateAt: (_kFadeLeadIn - _kMetaBottom - _kDateBlockHeight) /
                      (_kFadeLeadIn + tail),
                  seamAt: _kFadeLeadIn / (_kFadeLeadIn + tail),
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
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2,
                child: _PosterMeta(
                  controller: widget.controller,
                  photos: photos,
                  index: index,
                  posterSize: Size(size.width, photoHeight),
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
    return AnimatedContainer(
      key: const ValueKey('poster-field'),
      duration: const Duration(milliseconds: 320),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            color,
            color,
            Color.lerp(color, Colors.black, 0.72)!,
          ],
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
  });

  final List<AlbumPhoto> photos;
  final PageController pager;
  final ValueChanged<int> onPageChanged;

  @override
  Widget build(BuildContext context) {
    return PageView.builder(
      key: const ValueKey('poster-pages'),
      controller: pager,
      itemCount: photos.length,
      onPageChanged: onPageChanged,
      itemBuilder: (context, i) => _PosterImage(photo: photos[i]),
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
  const _PosterImage({required this.photo});

  final AlbumPhoto photo;

  @override
  Widget build(BuildContext context) {
    final preview = photo.preview;
    return ColoredBox(
      color: const Color(0xFF141414),
      child: preview == null
          ? const SizedBox.expand()
          : Image(
              image: posterImageFor(
                id: photo.id,
                profile: preview.profile,
                url: preview.url,
              ),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              filterQuality: FilterQuality.medium,
              errorBuilder: (context, error, stackTrace) =>
                  const SizedBox.expand(),
            ),
    );
  }
}

class _PosterMeta extends StatelessWidget {
  const _PosterMeta({
    required this.controller,
    required this.photos,
    required this.index,
    required this.posterSize,
  });

  final CameraController controller;
  final List<AlbumPhoto> photos;
  final int index;
  final Size posterSize;

  String get _date {
    if (photos.isEmpty) return '';
    final date = photos[index].bucketDate ?? DateTime.now();
    return '${date.month}/${date.day}';
  }

  @override
  Widget build(BuildContext context) {
    final photo = photos.isEmpty ? null : photos[index];
    final preview = photo?.preview;
    // The frosted fill needs the text's top-left inside the poster. This row
    // is pinned there and lays its text out from the top, so both the layout
    // and the shader read the same value.
    final origin = Offset(
      _kMetaSide,
      posterSize.height - _kMetaBottom - _kDateBlockHeight,
    );
    return SizedBox(
      height: _kDateBlockHeight,
      child: Row(
        // Both columns end on the same line: the count under the date and the
        // glass action share a bottom edge.
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (preview != null)
                  Transform.translate(
                    offset: const Offset(-_kDateOpticalTrim, 0),
                    child: FrostedDateText(
                    key: const ValueKey('poster-date'),
                    text: _date,
                    style: const TextStyle(
                      fontFamily: 'Didot',
                      fontFamilyFallback: ['Bodoni 72', 'Songti SC', 'Georgia'],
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
                  ),
                  )
                else
                  Text(
                    _date,
                    key: const ValueKey('poster-date'),
                    textScaler: TextScaler.noScaling,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: _kDateSize,
                      height: 1.02,
                    ),
                  ),
                const SizedBox(height: _kDateGap),
                Text(
                  '${photos.length} 张照片',
                  style: TextStyle(
                    fontSize: _kSubSize,
                    height: 1.3,
                    letterSpacing: 0.2,
                    color: Colors.white.withValues(alpha: 0.82),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // The action sits on the same bottom edge as the count.
          GlassPill(
              key: const ValueKey('poster-import'),
              onTap: photos.isEmpty
                  ? null
                  : () => startPhotoDownloadFlow(
                      context,
                      controller,
                      photos,
                      import: true,
                    ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.arrow_downward_rounded,
                    size: 15,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '导入 ${photos.length} 张',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      height: 1.2,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
          ),
        ],
      ),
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
  });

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
          AppSectionHead(
            title: '最近拍摄',
            hint: '${photos.length} 张',
            large: true,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
            // The heading sits on the photo now, not on the page white.
            titleColor: Colors.white,
            hintColor: Colors.white.withValues(alpha: 0.62),
            trailing: AppTextButton(
              key: const ValueKey('recent-browse-all'),
              label: '查看全部',
              color: Colors.white,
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
                  Icon(Icons.chevron_right_rounded, size: 16),
                ],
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
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      physics: const BouncingScrollPhysics(),
                      itemCount: photos.length,
                      separatorBuilder: (context, i) => const SizedBox(width: 8),
                      itemBuilder: (context, i) => _RecentThumb(
                        key: ValueKey('recent-photo-$i'),
                        photo: photos[i],
                        side: side,
                        selected: i == index,
                        onTap: () => onSelect(i),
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
        child: CustomPaint(
          // White, not the accent: blue is the only chromatic thing on a page
          // made of photographs, so it reads as an alert rather than a cursor.
          // The hairline inside it keeps the ring off bright frames, where a
          // bare white ring merges with the picture.
          foregroundPainter: selected
              ? _SelectRingPainter(radius: radius.topLeft.x)
              : null,
          child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          width: side,
          height: side,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: radius,
            color: AppColors.thumbBackdrop,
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
      ),
    );
  }
}

/// The current-frame ring: a translucent white stroke with a hairline just
/// inside it, so it survives both a dark frame and a white plate.
class _SelectRingPainter extends CustomPainter {
  const _SelectRingPainter({required this.radius});

  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final white = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..color = Colors.white.withValues(alpha: 0.52);
    final hairline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.black.withValues(alpha: 0.30);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(1.25),
        Radius.circular(radius - 1.25),
      ),
      white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(2.9),
        Radius.circular(radius - 2.9),
      ),
      hairline,
    );
  }

  @override
  bool shouldRepaint(covariant _SelectRingPainter oldDelegate) =>
      oldDelegate.radius != radius;
}
