import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'frosted_fill.dart';

/// Draws one line of poster text with the photo's own colours.
///
/// Production style ([frosted] = true): the glyphs are filled with the *same
/// photo*, blurred and milked with white. The date and the lens line therefore
/// carry the picture's own colour instead of sitting on top of it as flat
/// white stickers. The blurred slice is composited once per photo and shared
/// by both lines, so paging only swaps a shader — it never blends per frame.
///
/// Performance fallback ([frosted] = false): plain white glyphs drawn with
/// [BlendMode.overlay]. No offscreen composite, no shader, but the contrast
/// depends on what is behind the text.
class FrostedPosterText extends StatefulWidget {
  const FrostedPosterText({
    super.key,
    required this.text,
    required this.style,
    required this.provider,
    required this.posterSize,
    required this.origin,
    this.frosted = true,
    this.overflow = TextOverflow.clip,
    this.sliceKey,
    this.imageFit = BoxFit.cover,
  });

  final String text;

  /// Typography for this line. Must not carry a [TextStyle.color]: the frosted
  /// variant paints the glyphs with a shader instead.
  final TextStyle style;

  /// The poster image. Its blurred slice becomes the glyph fill.
  final ImageProvider provider;

  /// Size of the poster box the image is laid out in.
  final Size posterSize;

  /// The viewer preserves the whole frame with contain; the poster crops with
  /// cover. The glyph shader must follow the same centred image transform.
  final BoxFit imageFit;

  /// Top-left of this text inside [posterSize], in logical pixels.
  final Offset origin;

  final bool frosted;

  /// How a line too long for the poster ends. The date is short by design; the
  /// lens model can be long, so it passes [TextOverflow.ellipsis].
  final TextOverflow overflow;

  /// Identifies the composited fill shared by the lines of one photo. The date
  /// and the lens pass the same `objectId|profile`, so they reuse one slice
  /// instead of blurring the picture twice.
  final Object? sliceKey;

  @override
  State<FrostedPosterText> createState() => _FrostedPosterTextState();
}

class _FrostedPosterTextState extends State<FrostedPosterText> {
  ui.Image? _slice;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(covariant FrostedPosterText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider ||
        oldWidget.sliceKey != widget.sliceKey ||
        oldWidget.frosted != widget.frosted) {
      _resolve();
    }
  }

  @override
  void dispose() {
    _detach();
    _slice?.dispose();
    super.dispose();
  }

  void _detach() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _listener = null;
    _stream = null;
  }

  void _resolve() {
    _detach();
    if (!widget.frosted) {
      if (_slice != null) {
        _slice!.dispose();
        _slice = null;
      }
      return;
    }
    final provider = widget.provider;
    final stream = provider.resolve(ImageConfiguration.empty);
    _stream = stream;
    _listener = ImageStreamListener(_onImage, onError: _onError);
    stream.addListener(_listener!);
  }

  void _onError(Object error, StackTrace? stackTrace) {
    // The poster keeps its plain-white date when the thumbnail cannot load.
  }

  Future<void> _onImage(ImageInfo info, bool synchronousCall) async {
    // Pages can be swiped faster than a composite finishes; the newest request
    // wins and older results are dropped instead of painted out of order.
    final generation = ++_generation;
    final source = info.image.clone();
    try {
      final slice = await FrostedFill.composeShared(
        widget.sliceKey ?? widget.provider,
        source,
      );
      if (!mounted || generation != _generation) {
        slice.dispose();
        return;
      }
      setState(() {
        _slice?.dispose();
        _slice = slice;
      });
    } catch (_) {
      // Fall through to the plain text; a failed composite must not break the
      // page.
    } finally {
      source.dispose();
    }
  }

  /// Maps the poster's image pixels onto this text's local coordinates: the
  /// text is laid out exactly where it sits in the poster, so the shader has
  /// to undo that offset and repeat the image's cover-fit transform.
  Matrix4 _sliceMatrix(ui.Image slice) {
    final imageWidth = slice.width.toDouble();
    final imageHeight = slice.height.toDouble();
    final poster = widget.posterSize;
    final scale = widget.imageFit == BoxFit.contain
        ? math.min(poster.width / imageWidth, poster.height / imageHeight)
        : math.max(poster.width / imageWidth, poster.height / imageHeight);
    final dx = (poster.width - imageWidth * scale) / 2;
    final dy = (poster.height - imageHeight * scale) / 2;
    return Matrix4.identity()
      ..translateByDouble(dx - widget.origin.dx, dy - widget.origin.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  TextStyle _resolveBaseStyle() {
    final textTheme = DefaultTextStyle.of(context).style;
    return textTheme.merge(widget.style);
  }

  @override
  Widget build(BuildContext context) {
    final base = _resolveBaseStyle();
    final slice = _slice;
    if (!widget.frosted || slice == null) {
      final paint = Paint()
        ..color = Colors.white
        ..isAntiAlias = true;
      if (!widget.frosted) paint.blendMode = BlendMode.overlay;
      return Text(
        widget.text,
        maxLines: 1,
        softWrap: false,
        overflow: widget.overflow,
        // The line is pinned to a fixed origin inside the poster so the
        // frosted shader can be aligned; scaling it would move the fill.
        textScaler: TextScaler.noScaling,
        style: _withoutColor(base, foreground: paint),
      );
    }
    final paint = Paint()
      ..isAntiAlias = true
      ..shader = ui.ImageShader(
        slice,
        TileMode.clamp,
        TileMode.clamp,
        _sliceMatrix(slice).storage,
        filterQuality: FilterQuality.medium,
      );
    return Text(
      widget.text,
      maxLines: 1,
      softWrap: false,
      overflow: widget.overflow,
      textScaler: TextScaler.noScaling,
      style: _withoutColor(base, foreground: paint),
    );
  }

  /// [TextStyle] rejects a colour next to a foreground paint, so the shader
  /// style is rebuilt field by field from the resolved text style.
  ///
  /// Every typographic field has to be listed here: rebuilding the style drops
  /// whatever is left out, and the loss is silent. `fontVariations` in
  /// particular is how a variable face gets its weight on Android, so losing
  /// it would pin the poster to the font's default instance.
  TextStyle _withoutColor(TextStyle base, {required Paint foreground}) {
    return TextStyle(
      inherit: base.inherit,
      fontFamily: base.fontFamily,
      fontFamilyFallback: base.fontFamilyFallback,
      fontStyle: base.fontStyle,
      fontSize: base.fontSize,
      fontWeight: base.fontWeight,
      fontFeatures: base.fontFeatures,
      fontVariations: base.fontVariations,
      letterSpacing: base.letterSpacing,
      wordSpacing: base.wordSpacing,
      height: base.height,
      leadingDistribution: base.leadingDistribution,
      locale: base.locale,
      foreground: foreground,
    );
  }
}
