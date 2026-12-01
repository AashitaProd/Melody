import '../core/core.dart';

/// Limits from the API's `SongLyricsSchema` / `CreateSongInputSchema`.
abstract final class LyricLimits {
  static const titleMax = 120;
  static const lineMax = 200;
  static const linesMax = 80;
  static const thoughtsMin = 3;
  static const thoughtsMax = 2000;
  static const instrumentsMax = 8;
}

/// Everything the Create flow collects (thought → lyrics → style); [toInput]
/// turns it into the `POST /api/songs/draft` body.
class CreateSongForm {
  String thoughts = '';
  Mood mood = Mood.romantic;
  Genre genre = Genre.pop;
  Language language = Language.english;
  Tempo tempo = Tempo.medium;
  Rhythm rhythm = Rhythm.auto;
  bool light = false;
  bool isDuet = true;
  final Set<Instrument> instruments = {};
  bool ownVoice = false;

  /// The suggestion the user picked, edited or the lyrics they typed. Null
  /// lets the AI write them.
  SongLyrics? lyrics;

  /// Long enough to ask for lyric suggestions.
  bool get canSuggest => thoughts.trim().length >= LyricLimits.thoughtsMin;

  /// Adds or removes [i]; returns false when adding would pass the limit.
  bool toggleInstrument(Instrument i) {
    if (instruments.remove(i)) return true;
    if (instruments.length >= LyricLimits.instrumentsMax) return false;
    instruments.add(i);
    return true;
  }

  /// The request for `POST /api/songs/draft`. [ownVoiceAllowed] is false
  /// when the profile has no voice recording (own voice is then not sent).
  CreateSongInput toInput({bool ownVoiceAllowed = true}) {
    final clean = cleanLyrics(lyrics, isDuet: isDuet);
    return CreateSongInput(
      thoughts: thoughtsFor(thoughts, clean),
      mood: mood,
      genre: genre,
      language: language,
      isDuet: isDuet,
      tempo: tempo,
      rhythm: rhythm,
      light: light,
      lyrics: clean,
      // Stable (enum) order, so the same choice always sends the same body.
      instruments: [
        for (final i in Instrument.values)
          if (instruments.contains(i)) i,
      ],
      ownVoice: ownVoice && ownVoiceAllowed,
    );
  }

  void reset() {
    thoughts = '';
    mood = Mood.romantic;
    genre = Genre.pop;
    language = Language.english;
    tempo = Tempo.medium;
    rhythm = Rhythm.auto;
    light = false;
    isDuet = true;
    instruments.clear();
    ownVoice = false;
    lyrics = null;
  }
}

/// `thoughts` is required (3+ characters) even when the user brings their own
/// lyrics: use the thought when there is one, else the title (with the first
/// line when the title is very short).
String thoughtsFor(String thoughts, SongLyrics? lyrics) {
  final t = thoughts.trim();
  if (t.length >= LyricLimits.thoughtsMin || lyrics == null) return _cap(t, LyricLimits.thoughtsMax);
  final title = lyrics.title.trim();
  if (title.length >= LyricLimits.thoughtsMin) return title;
  final first = lyrics.lines.isEmpty ? '' : lyrics.lines.first.text.trim();
  return _cap([title, first].where((s) => s.isNotEmpty).join(': '), LyricLimits.thoughtsMax);
}

String _cap(String s, int max) => s.length <= max ? s : s.substring(0, max);

/// Lyrics ready to send: trimmed, empty lines dropped, within the API's
/// limits. A solo song sings every line, so its lines are [Part.both] (as the
/// AI writes them). Null when [lyrics] is null.
SongLyrics? cleanLyrics(SongLyrics? lyrics, {required bool isDuet}) {
  if (lyrics == null) return null;
  final lines = <LyricDraftLine>[
    for (final l in lyrics.lines)
      if (l.text.trim().isNotEmpty)
        LyricDraftLine(
          section: l.section,
          text: _cap(l.text.trim().replaceAll(RegExp(r'\s+'), ' '), LyricLimits.lineMax),
          part: isDuet ? l.part : Part.both,
        ),
  ];
  return SongLyrics(
    title: _cap(lyrics.title.trim(), LyricLimits.titleMax),
    lines: lines.length > LyricLimits.linesMax ? lines.sublist(0, LyricLimits.linesMax) : lines,
  );
}

/// Why [lyrics] can't be used yet, or null when they're fine.
String? lyricsProblem(SongLyrics? lyrics) {
  if (lyrics == null) return 'Pick or write your lyrics first';
  if (lyrics.title.trim().isEmpty) return 'Give your song a title';
  if (!lyrics.lines.any((l) => l.text.trim().isNotEmpty)) return 'Write at least one line';
  return null;
}
