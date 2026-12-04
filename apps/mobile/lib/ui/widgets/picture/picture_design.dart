// The lyric picture's design as the server keeps it (`picture` on a song,
// saved with `PUT /api/songs/:id/picture`). The client's own shape; the photo
// itself is never in it, only whether one was used.
import 'dart:convert';
import 'dart:ui' show Color, Offset;

import 'package:flutter/painting.dart' show FontStyle, FontWeight, TextStyle;
import 'package:google_fonts/google_fonts.dart';

import '../../theme.dart' show useGoogleFonts;

/// A font the picture can be written in. [id] is what the design stores (the
/// web app's font ids, so a draft opens the same on both).
class PictureFont {
  const PictureFont(this.id, this.label, this.google, {this.weight = FontWeight.w700, this.bold = FontWeight.w900, this.sample = 'Aa'});

  final String id;
  final String label;

  /// The Google Fonts family; null is the app's own font.
  final String? google;

  /// The weight of the lyrics, and of bold words.
  final FontWeight weight;
  final FontWeight bold;
  final String sample;

  /// [base] in this font.
  TextStyle apply(TextStyle base) {
    final family = google ?? 'Inter';
    if (!useGoogleFonts) return base;
    try {
      return GoogleFonts.getFont(family, textStyle: base);
    } catch (_) {
      return base;
    }
  }
}

const pictureFonts = [
  PictureFont('sans', 'Clean', null),
  PictureFont('playfair', 'Elegant', 'Playfair Display', weight: FontWeight.w600, bold: FontWeight.w800, sample: 'Song'),
  PictureFont('kalam', 'Handwritten', 'Kalam', weight: FontWeight.w400, bold: FontWeight.w700, sample: 'गीत'),
  PictureFont('tiro', 'Classic', 'Tiro Devanagari Hindi', weight: FontWeight.w400, bold: FontWeight.w700, sample: 'गीत'),
  PictureFont('noto-deva', 'Clean', 'Noto Sans Devanagari', weight: FontWeight.w600, bold: FontWeight.w800, sample: 'गीत'),
  PictureFont('nastaliq', 'Nastaliq', 'Noto Nastaliq Urdu', weight: FontWeight.w400, bold: FontWeight.w700, sample: 'گیت'),
  PictureFont('gulzar', 'Gulzar', 'Gulzar', weight: FontWeight.w400, bold: FontWeight.w700, sample: 'گیت'),
  PictureFont('naskh', 'Naskh', 'Noto Naskh Arabic', weight: FontWeight.w400, bold: FontWeight.w700, sample: 'گیت'),
];

/// The script lyrics are written in, which decides the fonts on offer.
enum LyricScript { latin, devanagari, urdu }

LyricScript scriptOf(Iterable<String> texts) {
  final all = texts.join(' ');
  if (RegExp('[\u0600-\u06FF]').hasMatch(all)) return LyricScript.urdu;
  if (RegExp('[\u0900-\u097F]').hasMatch(all)) return LyricScript.devanagari;
  return LyricScript.latin;
}

const _fontsFor = {
  LyricScript.devanagari: ['noto-deva', 'tiro', 'kalam'],
  LyricScript.urdu: ['naskh', 'nastaliq', 'gulzar'],
  LyricScript.latin: ['sans', 'playfair', 'kalam'],
};

/// The fonts offered for [script]; the first is the default.
List<PictureFont> fontsFor(LyricScript script) => [for (final id in _fontsFor[script]!) pictureFonts.firstWhere((f) => f.id == id)];

/// The font to draw with: [id] if it suits [script], else the script's first.
PictureFont pictureFont(String? id, LyricScript script) {
  final list = fontsFor(script);
  return list.firstWhere((f) => f.id == id, orElse: () => list.first);
}

/// Colours offered for the words and the panel.
const pictureColors = [
  Color(0xFFFFFFFF),
  defaultPanelColor,
  Color(0xFFFFD54A),
  Color(0xFFFF4F81),
  Color(0xFFE8344A),
  Color(0xFF9B6BFF),
  Color(0xFF4FC3F7),
  Color(0xFF34C759),
  Color(0xFFF5E6C8),
];

/// The lyric size, as a share (percent) of the biggest that fits.
const double pictureMinSize = 60;
const double pictureMaxSize = 100;

/// The panel's colour until one is chosen.
const defaultPanelColor = Color(0xFF111114);

String colorHex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Color? parseHex(Object? v) {
  if (v is! String) return null;
  if (!RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(v)) return null;
  final n = int.tryParse(v.substring(1), radix: 16);
  return n == null ? null : Color(0xFF000000 | n);
}

/// A styled run of one line: characters [start, end) (UTF-16, whole words).
class PictureMark {
  const PictureMark({required this.line, required this.start, required this.end, this.color, this.bold = false, this.italic = false});

  /// The lyric line's id.
  final String line;
  final int start;
  final int end;
  final Color? color;
  final bool bold;
  final bool italic;

  bool get plain => color == null && !bold && !italic;

  Map<String, dynamic> toJson() => {
    'line': line,
    'start': start,
    'end': end,
    if (color != null) 'color': colorHex(color!),
    if (bold) 'bold': true,
    if (italic) 'italic': true,
  };

  static PictureMark? tryParse(Object? j) {
    if (j is! Map) return null;
    final line = j['line'];
    final start = j['start'], end = j['end'];
    if (line is! String || start is! int || end is! int || end <= start || start < 0 || end > 2000) return null;
    final m = PictureMark(
      line: line,
      start: start,
      end: end,
      color: parseHex(j['color']),
      bold: j['bold'] == true,
      italic: j['italic'] == true,
    );
    // "auto" colour (the picture's own ink) and nothing else: nothing to draw.
    return m.plain ? null : m;
  }
}

/// One character's style while marks are edited.
typedef _CharStyle = ({Color? color, bool bold, bool italic});

/// A change to apply to the selected words.
sealed class MarkEdit {
  const MarkEdit();
}

class SetColor extends MarkEdit {
  const SetColor(this.color);
  final Color? color;
}

class SetBold extends MarkEdit {
  const SetBold(this.on);
  final bool on;
}

class SetItalic extends MarkEdit {
  const SetItalic(this.on);
  final bool on;
}

class ClearStyle extends MarkEdit {
  const ClearStyle();
}

/// [start, end) widened to whole words of [text] (and trimmed of the spaces
/// at either end), so a script's letters are never split. Null when the
/// selection holds no word.
(int, int)? snapToWords(String text, int start, int end) {
  if (start > end) (start, end) = (end, start);
  start = start.clamp(0, text.length);
  end = end.clamp(0, text.length);
  bool space(int i) => RegExp(r'\s').hasMatch(text[i]);
  final caret = start == end;
  while (start < end && space(start)) {
    start++;
  }
  while (end > start && space(end - 1)) {
    end--;
  }
  if (start >= end) {
    // A caret inside a word picks that word; a selection of only spaces picks nothing.
    if (!caret) return null;
    if (start < text.length && !space(start)) {
      end = start + 1;
    } else if (start > 0 && !space(start - 1)) {
      start = start - 1;
      end = start + 1;
    } else {
      return null;
    }
  }
  while (start > 0 && !space(start - 1)) {
    start--;
  }
  while (end < text.length && !space(end)) {
    end++;
  }
  return (start, end);
}

/// The marks of one line after [edit] is applied to [start, end) of [text].
/// Marks come back normalised: sorted, not overlapping, plain runs dropped.
List<PictureMark> editMarks(List<PictureMark> marks, String line, String text, int start, int end, MarkEdit edit) {
  final chars = List<_CharStyle>.filled(text.length, (color: null, bold: false, italic: false));
  for (final m in marks.where((m) => m.line == line)) {
    for (var i = m.start; i < m.end && i < text.length; i++) {
      final c = chars[i];
      chars[i] = (color: m.color ?? c.color, bold: c.bold || m.bold, italic: c.italic || m.italic);
    }
  }
  for (var i = start; i < end && i < text.length; i++) {
    final c = chars[i];
    chars[i] = switch (edit) {
      SetColor(:final color) => (color: color, bold: c.bold, italic: c.italic),
      SetBold(:final on) => (color: c.color, bold: on, italic: c.italic),
      SetItalic(:final on) => (color: c.color, bold: c.bold, italic: on),
      ClearStyle() => (color: null, bold: false, italic: false),
    };
  }
  final out = <PictureMark>[];
  var i = 0;
  while (i < chars.length) {
    var j = i + 1;
    while (j < chars.length && chars[j] == chars[i]) {
      j++;
    }
    final c = chars[i];
    final m = PictureMark(line: line, start: i, end: j, color: c.color, bold: c.bold, italic: c.italic);
    if (!m.plain) out.add(m);
    i = j;
  }
  return [...marks.where((m) => m.line != line), ...out];
}

/// Whether every character of [start, end) is bold (or italic).
bool marksAll(List<PictureMark> marks, String line, int start, int end, bool Function(PictureMark m) test) {
  for (var i = start; i < end; i++) {
    if (!marks.any((m) => m.line == line && m.start <= i && i < m.end && test(m))) return false;
  }
  return end > start;
}

/// What is behind the words: nothing, or a solid panel.
enum BackdropType { none, opaque }

/// Everything about the picture that can be saved: the web app's
/// `SongPictureDesign`, so a draft opens the same on the phone and the web.
class PictureDesign {
  const PictureDesign({
    this.shape = 'portrait',
    this.lines,
    this.split = false,
    this.to = '',
    this.from = '',
    this.message = '',
    this.position,
    this.font,
    this.size = 100,
    this.color,
    this.blur = 20,
    this.light = 30,
    this.focus = const Offset(0.5, 0.5),
    this.backdrop = BackdropType.none,
    this.backdropColor = defaultPanelColor,
    this.marks = const [],
    this.photo = false,
    this.extra = const {},
  });

  final String shape;

  /// The chosen lines' ids; null: the picture's default choice.
  final List<String>? lines;
  final bool split;
  final String to;
  final String from;
  final String message;

  /// Where the middle of the lyrics sits, as fractions of the picture; null: centred.
  final Offset? position;

  /// The font's id; null: the plain one of the lyrics' script.
  final String? font;

  /// 60 to 100: a share of the biggest size that fits.
  final double size;

  /// The words' colour; null: dark or light by the background.
  final Color? color;
  final double blur;
  final double light;
  final Offset focus;
  final BackdropType backdrop;
  final Color backdropColor;
  final List<PictureMark> marks;

  /// Whether the picture had a photo (the photo itself stays on the device).
  final bool photo;

  /// Saved fields this app doesn't use (the web's `kind`), kept as they were.
  final Map<String, dynamic> extra;

  static const _keep = Object();

  PictureDesign copyWith({
    String? shape,
    Object? lines = _keep,
    bool? split,
    String? to,
    String? from,
    String? message,
    Object? position = _keep,
    String? font,
    double? size,
    Object? color = _keep,
    double? blur,
    double? light,
    Offset? focus,
    BackdropType? backdrop,
    Color? backdropColor,
    List<PictureMark>? marks,
    bool? photo,
  }) => PictureDesign(
    shape: shape ?? this.shape,
    lines: identical(lines, _keep) ? this.lines : lines as List<String>?,
    split: split ?? this.split,
    to: to ?? this.to,
    from: from ?? this.from,
    message: message ?? this.message,
    position: identical(position, _keep) ? this.position : position as Offset?,
    font: font ?? this.font,
    size: size ?? this.size,
    color: identical(color, _keep) ? this.color : color as Color?,
    blur: blur ?? this.blur,
    light: light ?? this.light,
    focus: focus ?? this.focus,
    backdrop: backdrop ?? this.backdrop,
    backdropColor: backdropColor ?? this.backdropColor,
    marks: marks ?? this.marks,
    photo: photo ?? this.photo,
    extra: extra,
  );

  Map<String, dynamic> toJson() => {
    ...extra,
    'v': 1,
    'lines': ?lines,
    'split': split,
    'shape': shape,
    'to': to,
    'from': from,
    'message': message,
    'focus': {'x': _round(focus.dx), 'y': _round(focus.dy)},
    'blur': blur.roundToDouble(),
    'light': light.roundToDouble(),
    'font': ?font,
    'size': size.roundToDouble(),
    'color': color == null ? null : colorHex(color!),
    'pos': position == null ? null : {'x': _round(position!.dx), 'y': _round(position!.dy)},
    'backdrop': backdrop.name,
    'backdropColor': colorHex(backdropColor),
    'marks': [for (final m in marks) m.toJson()],
    'photo': photo,
  };

  /// Size of [toJson] as the server counts it (UTF-8 JSON).
  int get jsonBytes => utf8.encode(jsonEncode(toJson())).length;

  static const _known = {
    'v', 'lines', 'split', 'shape', 'to', 'from', 'message', 'focus', 'blur', 'light', 'font', 'size', 'color', //
    'pos', 'backdrop', 'backdropColor', 'marks', 'photo',
  };

  /// Reads a saved design; anything missing or odd takes its default.
  factory PictureDesign.fromJson(Map<String, dynamic> j) {
    double num_(Object? v, double lo, double hi, double d) => v is num && v.isFinite ? v.toDouble().clamp(lo, hi) : d;
    Offset? point(Object? v) =>
        v is Map && v['x'] is num && v['y'] is num ? Offset(num_(v['x'], 0, 1, 0.5), num_(v['y'], 0, 1, 0.5)) : null;
    String str(Object? v, int max) => v is String ? (v.length > max ? v.substring(0, max) : v) : '';
    final shape = j['shape'];
    final lines = j['lines'];
    final marks = j['marks'];
    return PictureDesign(
      shape: shape == 'square' || shape == 'story' ? shape as String : 'portrait',
      lines: lines is List ? [for (final l in lines) if (l is String) l] : null,
      split: j['split'] == true,
      to: str(j['to'], 40),
      from: str(j['from'], 40),
      message: str(j['message'], 120),
      position: point(j['pos']),
      font: j['font'] is String ? j['font'] as String : null,
      size: num_(j['size'], pictureMinSize, pictureMaxSize, 100),
      color: parseHex(j['color']),
      blur: num_(j['blur'], 0, 100, 20),
      light: num_(j['light'], 0, 100, 30),
      focus: point(j['focus']) ?? const Offset(0.5, 0.5),
      backdrop: j['backdrop'] == 'opaque' ? BackdropType.opaque : BackdropType.none,
      backdropColor: parseHex(j['backdropColor']) ?? defaultPanelColor,
      marks: [
        if (marks is List)
          for (final m in marks.take(300)) ?PictureMark.tryParse(m),
      ],
      photo: j['photo'] == true,
      extra: {
        for (final e in j.entries)
          if (!_known.contains(e.key)) e.key: e.value,
      },
    );
  }

  static double _round(double v) => (v * 1000).round() / 1000;
}

/// The text style of a run, with its mark's colour, weight and slant.
TextStyle markStyle(TextStyle base, PictureMark m, PictureFont font) => base.copyWith(
  color: m.color,
  fontWeight: m.bold ? font.bold : null,
  fontStyle: m.italic ? FontStyle.italic : null,
);
