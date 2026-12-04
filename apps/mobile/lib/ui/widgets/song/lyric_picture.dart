// Port of apps/web/src/lib/lyricPicture.ts: draws a photo, a dedication and
// lyrics on a canvas. Runs on the device only: the photo is never uploaded.
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../core/core.dart';
import '../common.dart';
import '../picture/picture_design.dart';

enum PictureShape {
  square('Square', 1080, 1080),
  portrait('Portrait', 1080, 1350),
  story('Story', 1080, 1920);

  const PictureShape(this.label, this.width, this.height);
  final String label;
  final double width;
  final double height;
}

/// Everything on the picture.
class LyricPictureSpec {
  const LyricPictureSpec({
    required this.shape,
    required this.title,
    required this.sections,
    required this.accent,
    required this.accent2,
    this.photo,
    this.photoLuminance,
    this.focus = const Offset(0.5, 0.5),
    this.blur = 20,
    this.light = 30,
    this.to = '',
    this.from = '',
    this.message = '',
    this.fontFamily,
    this.font,
    this.lineIds,
    this.marks = const [],
    this.position,
    this.size = 100,
    this.fontColor,
    this.backdrop = BackdropType.none,
    this.backdropColor = defaultPanelColor,
  });

  final PictureShape shape;
  final String title;

  /// The chosen lines, one list per section of the song.
  final List<List<String>> sections;

  /// The background without a photo: a diagonal [accent] → [accent2] gradient.
  final Color accent;
  final Color accent2;

  final ui.Image? photo;

  /// Average brightness (0–1) of the part of [photo] in view; decides the ink.
  final double? photoLuminance;

  /// Which part of the photo stays in view when it is cropped, 0 to 1 each way.
  final Offset focus;

  /// 0 (sharp) to 100.
  final double blur;

  /// 0 (dark) to 100 (light); 50 leaves the photo as it is.
  final double light;
  final String to;
  final String from;
  final String message;
  final String? fontFamily;

  /// The chosen font; null: [fontFamily] at the usual weights.
  final PictureFont? font;

  /// The ids of [sections]' lines, in the same order; [marks] need them.
  final List<List<String>>? lineIds;

  /// Coloured, bold or slanted words.
  final List<PictureMark> marks;

  /// Where the middle of the lyrics sits, as fractions of the picture; null:
  /// centred between the dedication and the names.
  final Offset? position;

  /// Lyric size: 60 to 100, a share of the biggest that fits.
  final double size;

  /// Colour of the words; null: dark or light, by what is behind them.
  final Color? fontColor;

  /// A solid panel behind the words, or none.
  final BackdropType backdrop;
  final Color backdropColor;

  LyricPictureSpec withSections(List<List<String>> s, [List<List<String>>? ids]) => LyricPictureSpec(
    shape: shape,
    title: title,
    sections: s,
    accent: accent,
    accent2: accent2,
    photo: photo,
    photoLuminance: photoLuminance,
    focus: focus,
    blur: blur,
    light: light,
    to: to,
    from: from,
    message: message,
    fontFamily: fontFamily,
    font: font,
    lineIds: ids,
    marks: marks,
    position: position,
    size: size,
    fontColor: fontColor,
    backdrop: backdrop,
    backdropColor: backdropColor,
  );
}

const double _pad = 96;
const double _maxSize = 76;
const double _minSize = 30;

/// Blur radius at full strength, in picture pixels.
const double _maxSigma = 72;

/// Where a photo of [iw]×[ih] is cut to fill [w]×[h].
Rect coverCrop(double iw, double ih, double w, double h, Offset focus) {
  final scale = math.max(w / iw, h / ih);
  final sw = w / scale;
  final sh = h / scale;
  return Rect.fromLTWH((iw - sw) * focus.dx, (ih - sh) * focus.dy, sw, sh);
}

/// Perceived brightness (0–1) of a colour, as the web measures it.
double perceivedLuminance(Color c) => 0.299 * c.r + 0.587 * c.g + 0.114 * c.b;

/// Whether the background (photo or gradient, after the light/dark shade) needs dark letters.
bool pictureIsLight(LyricPictureSpec p) => pictureLuminance(p) > 0.58;

/// Brightness (0–1) of the background, after the light/dark shade.
double pictureLuminance(LyricPictureSpec p) {
  var lum = p.photo != null && p.photoLuminance != null
      ? p.photoLuminance!
      : (perceivedLuminance(p.accent) + perceivedLuminance(p.accent2)) / 2;
  final shade = (p.light - 50) / 50;
  return shade < 0 ? lum * (1 + shade * 0.85) : lum + (1 - lum) * shade * 0.85;
}

void _paintBackground(Canvas canvas, LyricPictureSpec p, double w, double h) {
  final rect = Rect.fromLTWH(0, 0, w, h);
  final photo = p.photo;
  if (photo == null) {
    canvas.drawRect(rect, Paint()..shader = ui.Gradient.linear(Offset.zero, Offset(w, h), [p.accent, p.accent2]));
  } else {
    final src = coverCrop(photo.width.toDouble(), photo.height.toDouble(), w, h, p.focus);
    final paint = Paint()..filterQuality = FilterQuality.high;
    canvas.drawImageRect(photo, src, rect, paint);
    final sigma = p.blur / 100 * _maxSigma;
    if (sigma > 0.5) {
      canvas.save();
      canvas.clipRect(rect);
      // Drawn larger than the picture so the blurred edges don't fade to nothing.
      final grow = sigma * 2;
      final scale = rect.width / src.width;
      final bigSrc = src
          .inflate(grow / scale)
          .intersect(Rect.fromLTWH(0, 0, photo.width.toDouble(), photo.height.toDouble()));
      final bigDst = Rect.fromLTRB(
        (bigSrc.left - src.left) * scale,
        (bigSrc.top - src.top) * scale,
        w + (bigSrc.right - src.right) * scale,
        h + (bigSrc.bottom - src.bottom) * scale,
      );
      canvas.drawImageRect(
        photo,
        bigSrc,
        bigDst,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
      );
      canvas.restore();
    }
  }
  final shade = (p.light - 50) / 50;
  canvas.drawRect(
    rect,
    Paint()..color = shade < 0 ? Color.fromRGBO(0, 0, 0, -shade * 0.85) : Color.fromRGBO(255, 255, 255, shade * 0.85),
  );
}

/// Space kept between the lyrics (or their panel) and the picture's edge.
const double _edge = 36;

/// The panel's padding around the words.
const double _panelPad = 36;

/// The middle of a lyric block of [block] size placed at [centre] (fractions),
/// moved so the block stays inside a [w]×[h] picture.
Offset clampLyricCentre(Offset centre, Size block, double w, double h) {
  final ex = _edge + block.width / 2;
  final ey = _edge + block.height / 2;
  double fit(double v, double lo, double hi) => lo > hi ? (lo + hi) / 2 : v.clamp(lo, hi);
  return Offset(fit(centre.dx * w, ex, w - ex) / w, fit(centre.dy * h, ey, h - ey) / h);
}

/// Draws the picture [p] at its full size (scale the canvas for a smaller
/// copy). False when the lyrics don't fit, even at the smallest size.
/// [onLyrics] learns where the lyrics went (with their panel), in picture pixels.
bool paintLyricPicture(Canvas canvas, LyricPictureSpec p, {void Function(Rect lyrics)? onLyrics}) {
  final w = p.shape.width;
  final h = p.shape.height;
  _paintBackground(canvas, p, w, h);

  // On a panel the words read on the panel's colour; else on the background.
  final panel = p.backdrop == BackdropType.opaque;
  final light = panel ? perceivedLuminance(p.backdropColor) > 0.58 : pictureIsLight(p);
  final ink = p.fontColor ?? (light ? const Color(0xFF1D1D1F) : const Color(0xFFFFFFFF));
  final shadows = panel
      ? const <Shadow>[]
      : [
          Shadow(
            color: perceivedLuminance(ink) < 0.5 ? const Color.fromRGBO(255, 255, 255, 0.75) : const Color.fromRGBO(0, 0, 0, 0.6),
            blurRadius: 22,
          ),
        ];
  final inset = panel ? _panelPad * 0.6 : 0.0;
  final width = w - _pad * 2 - inset * 2;
  final font = p.font;
  final weight = font?.weight ?? FontWeight.w700;
  final panelPaint = Paint()..color = p.backdropColor;

  void drawPanel(Rect r, double pad) =>
      canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(pad), const Radius.circular(30)), panelPaint);

  TextStyle styled(TextStyle s) => font == null ? s : font.apply(s);

  TextStyle style(double size, FontWeight weight, [double alpha = 1]) => styled(
    TextStyle(fontFamily: p.fontFamily, fontSize: size, fontWeight: weight, height: 1.4, color: ink.withValues(alpha: alpha), shadows: shadows),
  );

  TextPainter layout(String text, double size, FontWeight weight, [double alpha = 1]) => TextPainter(
    text: TextSpan(text: text, style: style(size, weight, alpha)),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
    textWidthBasis: TextWidthBasis.longestLine,
  )..layout(maxWidth: width);

  // The dedication sits at the top, the message and the names at the bottom, the lyrics between them.
  var top = _pad + inset;
  if (p.to.trim().isNotEmpty) {
    final tp = layout('For ${p.to.trim()}', 48, FontWeight.w700);
    final at = Offset((w - tp.width) / 2, top);
    if (panel) drawPanel(at & tp.size, 24);
    tp.paint(canvas, at);
    top += tp.height + 40 + inset;
    tp.dispose();
  }

  final foot = <(TextPainter, double)>[
    if (p.message.trim().isNotEmpty) (layout(p.message.trim(), 38, FontWeight.w500), 18),
    if (p.from.trim().isNotEmpty) (layout('From ${p.from.trim()}', 38, FontWeight.w700), 18),
    (layout('${p.title} · Melody', 28, FontWeight.w500, 0.85), 12),
  ];
  final footHeight = foot.fold<double>(0, (s, f) => s + f.$2 + f.$1.height);
  var y = h - _pad * 0.75 - footHeight - inset;
  final bottom = y - 30 - inset;
  if (panel) {
    final fw = foot.fold<double>(0, (m, f) => math.max(m, f.$1.width));
    drawPanel(Rect.fromLTWH((w - fw) / 2, y + foot.first.$2, fw, footHeight - foot.first.$2), 24);
  }
  for (final (tp, gap) in foot) {
    y += gap;
    tp.paint(canvas, Offset((w - tp.width) / 2, y));
    y += tp.height;
    tp.dispose();
  }

  TextStyle lyricStyle(double size) =>
      TextStyle(fontFamily: p.fontFamily, fontSize: size, fontWeight: weight, height: 1.4, color: ink, shadows: shadows);

  TextSpan lyricSpan(String text, String? id, double size) {
    final base = lyricStyle(size);
    final marks = id == null
        ? const <PictureMark>[]
        : (p.marks.where((m) => m.line == id && m.start < text.length).toList()..sort((a, b) => a.start - b.start));
    if (marks.isEmpty) return TextSpan(text: text, style: styled(base));
    final face = font ?? const PictureFont('', '', null);
    final runs = <TextSpan>[];
    var at = 0;
    for (final m in marks) {
      final start = math.max(m.start, at);
      final end = math.min(m.end, text.length);
      if (end <= start) continue;
      if (start > at) runs.add(TextSpan(text: text.substring(at, start), style: styled(base)));
      runs.add(TextSpan(text: text.substring(start, end), style: styled(markStyle(base, m, face))));
      at = end;
    }
    if (at < text.length) runs.add(TextSpan(text: text.substring(at), style: styled(base)));
    return TextSpan(children: runs);
  }

  final keep = [
    for (var i = 0; i < p.sections.length; i++)
      if (p.sections[i].isNotEmpty) i,
  ];
  final sections = [for (final i in keep) p.sections[i]];
  if (sections.isEmpty) return true;
  final ids = p.lineIds == null ? null : [for (final i in keep) i < p.lineIds!.length ? p.lineIds![i] : const <String>[]];
  final room = bottom - top;

  ({List<List<TextPainter>> laid, double height, double width, double widest}) measure(double size) {
    final laid = [
      for (var i = 0; i < sections.length; i++)
        [
          for (var j = 0; j < sections[i].length; j++)
            TextPainter(
              text: lyricSpan(sections[i][j], ids != null && j < ids[i].length ? ids[i][j] : null, size),
              textAlign: TextAlign.center,
              textDirection: TextDirection.ltr,
              textWidthBasis: TextWidthBasis.longestLine,
            )..layout(maxWidth: width),
        ],
    ];
    var height = 0.0, blockWidth = 0.0;
    for (var i = 0; i < laid.length; i++) {
      if (i > 0) height += size * 0.9;
      for (var j = 0; j < laid[i].length; j++) {
        if (j > 0) height += size * 0.2;
        height += laid[i][j].height;
        blockWidth = math.max(blockWidth, laid[i][j].width);
      }
    }
    return (laid: laid, height: height, width: blockWidth, widest: _widestWord(sections, styled(lyricStyle(size))));
  }

  void dispose(List<List<TextPainter>> laid) {
    for (final s in laid) {
      for (final tp in s) {
        tp.dispose();
      }
    }
  }

  // The biggest size that fits, then the share of it the user asked for.
  var fitSize = _minSize;
  for (var size = _maxSize; size >= _minSize; size -= 2) {
    final m = measure(size);
    dispose(m.laid);
    if (m.height <= room && m.widest <= width) {
      fitSize = size;
      break;
    }
  }
  final size = math.max(_minSize * 0.6, fitSize * (p.size.clamp(60, 100) / 100));
  final m = measure(size);
  final Offset centre;
  if (p.position case final at?) {
    final pad = panel ? _panelPad : 0.0;
    final c = clampLyricCentre(at, Size(m.width + pad * 2, m.height + pad * 2), w, h);
    centre = Offset(c.dx * w, c.dy * h);
  } else {
    centre = Offset(w / 2, top + math.max(0, (room - m.height) / 2) + m.height / 2);
  }
  final rect = Rect.fromCenter(center: centre, width: m.width, height: m.height);
  if (panel) drawPanel(rect, _panelPad);
  onLyrics?.call(panel ? rect.inflate(_panelPad) : rect);
  var at = rect.top;
  for (var i = 0; i < m.laid.length; i++) {
    if (i > 0) at += size * 0.9;
    for (var j = 0; j < m.laid[i].length; j++) {
      if (j > 0) at += size * 0.2;
      final tp = m.laid[i][j];
      tp.paint(canvas, Offset(rect.left + (m.width - tp.width) / 2, at));
      at += tp.height;
    }
  }
  dispose(m.laid);
  return m.height <= room + 0.5 && m.widest <= width + 0.5;
}

double _widestWord(List<List<String>> sections, TextStyle style) {
  var widest = 0.0;
  for (final s in sections) {
    for (final line in s) {
      for (final word in line.split(RegExp(r'\s+'))) {
        if (word.isEmpty) continue;
        final tp = TextPainter(
          text: TextSpan(text: word, style: style),
          textDirection: TextDirection.ltr,
        )..layout();
        widest = math.max(widest, tp.width);
        tp.dispose();
      }
    }
  }
  return widest;
}

/// The picture as a PNG, at full size. Also returns whether the lyrics fit.
Future<({Uint8List png, bool fits})> renderLyricPicture(LyricPictureSpec p) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final fits = paintLyricPicture(canvas, p);
  final picture = recorder.endRecording();
  final image = await picture.toImage(p.shape.width.round(), p.shape.height.round());
  picture.dispose();
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return (png: data!.buffer.asUint8List(), fits: fits);
}

/// Average perceived brightness (0–1) of the part of [photo] that fills a
/// picture of [shape] at [focus].
Future<double> photoLuminance(ui.Image photo, PictureShape shape, Offset focus) async {
  const n = 16;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final src = coverCrop(photo.width.toDouble(), photo.height.toDouble(), shape.width, shape.height, focus);
  canvas.drawImageRect(photo, src, const Rect.fromLTWH(0, 0, 16, 16), Paint());
  final picture = recorder.endRecording();
  final tiny = await picture.toImage(n, n);
  picture.dispose();
  final data = await tiny.toByteData(format: ui.ImageByteFormat.rawRgba);
  tiny.dispose();
  if (data == null) return 0.5;
  var sum = 0.0;
  for (var i = 0; i < data.lengthInBytes; i += 4) {
    sum += 0.299 * data.getUint8(i) + 0.587 * data.getUint8(i + 1) + 0.114 * data.getUint8(i + 2);
  }
  return sum / (n * n) / 255;
}

/// A file name that keeps Hindi letters: "Tum-Hi-Ho-songmate-2.png".
String pictureFileName(String title, {int? page, String ext = 'png'}) {
  final name = title.replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), '-').replaceAll(RegExp(r'^-+|-+$'), '');
  return '${name.isEmpty ? 'lyrics' : name}-songmate${page != null ? '-$page' : ''}.$ext';
}

/// One paragraph of a song for the picture maker.
class LyricSection {
  const LyricSection({required this.label, required this.chorus, required this.lines});
  final String label;
  final bool chorus;
  final List<({String id, String text})> lines;
}

/// The song's non-empty lines, in runs of one section ("Verse 1", "Chorus", "Verse 2").
List<LyricSection> lyricSections(Song song) {
  final groups = <(SectionKind, List<LyricLine>)>[];
  for (final l in song.lines) {
    if (l.text.trim().isEmpty) continue;
    if (groups.isNotEmpty && groups.last.$1 == l.section) {
      groups.last.$2.add(l);
    } else {
      groups.add((l.section, [l]));
    }
  }
  final total = <SectionKind, int>{};
  for (final g in groups) {
    total[g.$1] = (total[g.$1] ?? 0) + 1;
  }
  final seen = <SectionKind, int>{};
  return [
    for (final g in groups)
      () {
        final n = seen[g.$1] = (seen[g.$1] ?? 0) + 1;
        final label = sectionLabel[g.$1] ?? capitalize(g.$1.name);
        return LyricSection(
          label: (total[g.$1] ?? 0) > 1 ? '$label $n' : label,
          chorus: g.$1 == SectionKind.chorus,
          lines: [for (final l in g.$2) (id: l.id, text: l.text.trim())],
        );
      }(),
  ];
}
