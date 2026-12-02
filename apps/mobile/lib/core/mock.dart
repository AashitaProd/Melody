// Dart port of packages/shared/src/mock.ts.
//
// Mock data + a local song draft generator so the app works end-to-end
// before the real AI backend is connected. The app now drafts through the API.
import 'dart:math' as math;

import 'js_compat.dart';
import 'types.dart';

// ---------- melody builder ----------

const _major = [0, 2, 4, 5, 7, 9, 11, 12, 14];

/// Deterministic pseudo-random generator (Park–Miller) so mock melodies are
/// stable between renders. Identical sequence to the TS `seeded`.
double Function() seeded(int seed) {
  var s = seed % 2147483647;
  if (s <= 0) s += 2147483646;
  return () {
    s = (s * 16807) % 2147483647;
    return s / 2147483647;
  };
}

/// Same as the TS `hash`: 32-bit Java-style string hash, made positive.
int hashString(String str) {
  var h = 0;
  for (var i = 0; i < str.length; i++) {
    h = toInt32(h * 31 + str.codeUnitAt(i));
  }
  return h.abs() + 1;
}

final _ws = RegExp(r'\s+');

/// Builds a simple singable melody for a line: one note per syllable-ish chunk.
List<MelodyNote> melodyFor(
  String text,
  int startMs,
  int endMs,
  int rootMidi,
  int seed,
) {
  final rand = seeded(seed);
  final words = text.split(_ws).where((w) => w.isNotEmpty).toList();
  final count = math.max(3, math.min(10, words.length));
  final span = endMs - startMs - 200;
  final dur = (span / count).floor();
  var degree = (rand() * 4).floor() + 2;
  final notes = <MelodyNote>[];
  for (var i = 0; i < count; i++) {
    degree = math.max(
      0,
      math.min(_major.length - 1, degree + jsRound(rand() * 2 - 1)),
    );
    final isLast = i == count - 1;
    notes.add(
      MelodyNote(
        midi: rootMidi + _major[isLast ? 0 : degree],
        startMs: startMs + i * dur,
        durMs: isLast ? dur + 150 : dur - 40,
      ),
    );
  }
  return notes;
}

class RawLine {
  final SectionKind section;
  final String text;
  final Part part;
  const RawLine(this.section, this.part, this.text);
}

/// Root note per part: male guide sits an octave-ish below the female guide.
const Map<Part, int> partRoot = {Part.male: 55, Part.female: 64, Part.both: 60};

List<LyricLine> buildLines(String songId, List<RawLine> raw, int bpm) {
  final barMs = (60000 / bpm) * 4;
  var t = barMs * 2; // 2-bar intro
  final out = <LyricLine>[];
  for (var i = 0; i < raw.length; i++) {
    final r = raw[i];
    final len = barMs * 2;
    out.add(
      LyricLine(
        id: '$songId-l$i',
        section: r.section,
        text: r.text,
        part: r.part,
        startMs: jsRound(t),
        endMs: jsRound(t + len),
        notes: melodyFor(
          r.text,
          jsRound(t),
          jsRound(t + len),
          partRoot[r.part]!,
          hashString('$songId$i'),
        ),
      ),
    );
    t += len;
  }
  return out;
}

/// Song length = last line end + a 2-bar outro.
/// (TS keeps the fractional ms; the Dart model stores whole ms.)
int _durationFor(List<LyricLine> lines, int bpm) {
  final barMs = (60000 / bpm) * 4;
  return jsRound((lines.isEmpty ? 0 : lines.last.endMs) + barMs * 2);
}

Song _makeSong({
  required String id,
  required String title,
  required String thoughts,
  required Mood mood,
  required Genre genre,
  required Language language,
  required int bpm,
  required String key,
  required bool isDuet,
  required String createdAt,
  required List<String> coverGradient,
  required SongStatus status,
  required List<RawLine> raw,
}) {
  final lines = buildLines(id, raw, bpm);
  return Song(
    id: id,
    title: title,
    thoughts: thoughts,
    mood: mood,
    genre: genre,
    language: language,
    bpm: bpm,
    key: key,
    durationMs: _durationFor(lines, bpm),
    isDuet: isDuet,
    createdAt: createdAt,
    coverGradient: coverGradient,
    lines: lines,
    status: status,
  );
}

// ---------- mock songs ----------

const _v = SectionKind.verse;
const _c = SectionKind.chorus;
const _b = SectionKind.bridge;
const _o = SectionKind.outro;
const _m = Part.male;
const _f = Part.female;
const _both = Part.both;

final List<Song> mockSongs = [
  _makeSong(
    id: 'song-1',
    title: 'Baarish Ki Baatein',
    thoughts:
        'Two people who met on a rainy evening in Mumbai and keep thinking about it',
    mood: Mood.romantic,
    genre: Genre.bollywood,
    language: Language.hinglish,
    bpm: 84,
    key: 'G major',
    isDuet: true,
    createdAt: '2026-11-29T18:20:00Z',
    coverGradient: ['#FF4F81', '#9B6BFF'],
    status: SongStatus.ready,
    raw: const [
      RawLine(_v, _m, 'Bheegi si shaam thi, tum mile the wahan'),
      RawLine(_v, _m, 'Rain on the window, I still feel it now'),
      RawLine(_v, _f, 'Chhatri ke neeche, do dil the jawaan'),
      RawLine(_v, _f, 'You said my name like you already knew how'),
      RawLine(_c, _both, 'Baarish ki baatein, yaadon mein hain'),
      RawLine(_c, _both, 'Every drop says we were meant to be'),
      RawLine(_c, _m, 'Tu jo paas ho, toh sab kuch sahi'),
      RawLine(_c, _f, 'Stay a little longer here with me'),
      RawLine(_b, _f, 'If the clouds go, will you stay?'),
      RawLine(_b, _m, 'Har mausam mein, tere saath hi'),
      RawLine(_o, _both, 'Baarish ki baatein, bas tum aur main'),
    ],
  ),
  _makeSong(
    id: 'song-2',
    title: 'Midnight Drive',
    thoughts: 'Driving alone at night after a long week, feeling free',
    mood: Mood.energetic,
    genre: Genre.pop,
    language: Language.english,
    bpm: 112,
    key: 'A minor',
    isDuet: true,
    createdAt: '2026-11-27T22:05:00Z',
    coverGradient: ['#4F8CFF', '#3DDC97'],
    status: SongStatus.ready,
    raw: const [
      RawLine(_v, _f, 'City lights are fading in the mirror'),
      RawLine(_v, _f, 'Windows down, the air is getting clearer'),
      RawLine(_v, _m, 'Monday to Friday, I was someone else'),
      RawLine(_v, _m, 'Tonight I am finding my way back to myself'),
      RawLine(_c, _both, 'Midnight drive, nothing on my mind'),
      RawLine(_c, _both, 'Leaving all the noise behind'),
      RawLine(_c, _f, 'Turn it up and let it play'),
      RawLine(_c, _m, 'We will find the light of day'),
    ],
  ),
  _makeSong(
    id: 'song-3',
    title: 'Maa Ki Chai',
    thoughts: 'Missing my mother’s morning tea since I moved to another city',
    mood: Mood.nostalgic,
    genre: Genre.acoustic,
    language: Language.hindi,
    bpm: 76,
    key: 'D major',
    isDuet: false,
    createdAt: '2026-11-20T07:40:00Z',
    coverGradient: ['#FF9A4F', '#FF4F81'],
    status: SongStatus.ready,
    raw: const [
      RawLine(_v, _both, 'Subah ki dhoop mein, adrak ki khushboo'),
      RawLine(_v, _both, 'Maa ki awaaz thi, uth ja tu'),
      RawLine(_c, _both, 'Maa ki chai, woh pyaar bhari'),
      RawLine(_c, _both, 'Sheher naya, par yaad wahi'),
    ],
  ),
];

const mockProfile = VoiceProfile(
  userId: 'me',
  lowestMidi: 46, // A#2
  highestMidi: 70, // A#4
  comfortLowMidi: 48, // C3
  comfortHighMidi: 67, // G4
  voiceType: VoiceType.baritone,
  stability: 72,
  accuracy: 68,
  consentVerified: true,
  updatedAt: '2026-11-30T10:00:00Z',
);

class MockUser {
  final String id;
  final String name;
  final String plan; // 'free' | 'pro'
  final int songCredits;
  final int streakDays;
  const MockUser({
    required this.id,
    required this.name,
    required this.plan,
    required this.songCredits,
    required this.streakDays,
  });
}

const mockUser = MockUser(
  id: 'me',
  name: 'Rustam',
  plan: 'free',
  songCredits: 3,
  streakDays: 5,
);

const List<Take> mockTakes = [
  Take(
    id: 'take-1',
    songId: 'song-1',
    choice: SingChoice.male,
    createdAt: '2026-11-30T09:12:00Z',
    durationMs: 62000,
    score: TakeScore(
      overall: 74,
      pitch: 71,
      timing: 82,
      stability: 69,
      lines: [],
      trickySpots: ['song-1-l6', 'song-1-l9'],
      tips: [
        'You tend to go flat on longer notes — support with more breath and think "up" as you hold.',
      ],
    ),
  ),
  Take(
    id: 'take-2',
    songId: 'song-2',
    choice: SingChoice.male,
    createdAt: '2026-11-28T21:40:00Z',
    durationMs: 54000,
    score: TakeScore(
      overall: 66,
      pitch: 61,
      timing: 78,
      stability: 64,
      lines: [],
      trickySpots: ['song-2-l3'],
      tips: [],
    ),
  ),
];

const List<Exercise> mockDailyPlan = [
  Exercise(
    id: 'ex-1',
    kind: ExerciseKind.warmup,
    title: 'Lip trills',
    description:
        'Slide gently from your lowest comfortable note to the top and back.',
    minutes: 2,
    done: true,
  ),
  Exercise(
    id: 'ex-2',
    kind: ExerciseKind.pitch,
    title: 'Match the note',
    description: 'Hear a note in your range and hold it steady for 4 seconds.',
    minutes: 3,
  ),
  Exercise(
    id: 'ex-3',
    kind: ExerciseKind.trickySpot,
    title: '“Tu jo paas ho…”',
    description: 'You were flat by ~35 cents here. Loop it at 0.85× speed.',
    minutes: 4,
    songId: 'song-1',
    lineId: 'song-1-l6',
  ),
  Exercise(
    id: 'ex-4',
    kind: ExerciseKind.range,
    title: 'Stretch to A4',
    description:
        'Five-note scales, moving up a semitone each time, stopping before strain.',
    minutes: 3,
  ),
  Exercise(
    id: 'ex-5',
    kind: ExerciseKind.breath,
    title: '4-7-8 breathing',
    description: 'Builds support for long chorus notes.',
    minutes: 2,
  ),
];

const _progressMinutes = [8, 12, 0, 15, 10, 6, 20, 14, 0, 9, 16, 11, 18, 13];

final List<ProgressPoint> mockProgress = List.generate(14, (i) {
  final d = DateTime.utc(2026, 11, 17 + i); // TS: Date.UTC(2026, 10, 17 + i)
  return ProgressPoint(
    date: isoNow(d).substring(0, 10),
    accuracy: jsRound(55 + i * 1.1 + math.sin(i) * 4),
    rangeSemitones: 21 + (i / 5).floor(),
    minutes: _progressMinutes[i],
  );
});

// ---------- draft generator (stand-in for the AI lyrics API) ----------

const tempoBpm = {Tempo.slow: 76, Tempo.medium: 96, Tempo.fast: 118};

const _gradients = [
  ['#FF4F81', '#9B6BFF'],
  ['#4F8CFF', '#3DDC97'],
  ['#FF9A4F', '#FF4F81'],
  ['#9B6BFF', '#4F8CFF'],
];

const _stop = {
  'with',
  'that',
  'this',
  'from',
  'about',
  'when',
  'have',
  'been',
  'after',
  'since',
  'still',
  'they',
  'them',
  'were',
  'what',
  'mein',
  'hain',
};

final _nonLetter = RegExp(r'[^\p{L}\s]', unicode: true);

String titleFrom(String thoughts) {
  final words = thoughts
      .replaceAll(_nonLetter, '')
      .split(_ws)
      .where((w) => w.length > 3 && !_stop.contains(w.toLowerCase()))
      .take(3)
      .toList();
  if (words.isEmpty) return 'Untitled Song';
  return words
      .map((w) => w[0].toUpperCase() + w.substring(1).toLowerCase())
      .join(' ');
}

/// Four verse lines, then four chorus lines (same text as packages/shared/src/mock.ts).
List<String> _draftLines(Language language, String topic) => switch (language) {
    Language.hindi => const [
      'Dil mein chhupi hai ik kahaani',
      'Thodi nayi, thodi purani',
      'Maine bhi sun li woh ankahi',
      'Jo baat hothon pe thi ruki',
      'Yeh geet hai apna, gaao zara',
      'Dil ko dil se milao zara',
      'Jo bhi ho, main yahin rahun',
      'Har saal yehi geet kahun',
    ],
    Language.hinglish => const [
      'Dil mein playing hai ek song',
      'Tere bina sab lage wrong',
      'Feel mujhe bhi hota hai',
      'Dil yeh kahan ab sota hai',
      'This is our song, gaao zara',
      'Heart se heart milao zara',
      'Jo bhi ho, I will be here',
      'Gaate rahenge year after year',
    ],
    Language.punjabi => const [
      'Dil vich lukki ik kahani',
      'Thodi navi, thodi purani',
      'Main vi sun layi gall anjaani',
      'Bullan te jo si ruk jaani',
      'Eh geet hai saada, gaa lo yaar',
      'Dil nu dil naal laa lo yaar',
      'Jo vi hove, main naal rahaan',
      'Har saal eho geet kahaan',
    ],
    Language.english => [
      'I keep on thinking of $topic',
      'Every little moment plays again inside my head',
      'I feel it too, the words we never said',
      'Holding on to every colour, every thread',
      'This is our song, sing it out loud',
      'Hearts on the beat above the crowd',
      'Whatever comes, I will be here',
      'And I will sing it year after year',
    ],
  };

/// Creates a local draft song from the user's thoughts. The app uses
/// `POST /api/songs/draft` (see `ApiClient.draftSong`); this offline version is
/// kept for tests and previews.
Song draftSong(CreateSongInput input, {DateTime? now}) {
  final at = now ?? DateTime.now();
  final id = 'song-${at.millisecondsSinceEpoch}';
  final first = input.thoughts.trim().split(RegExp(r'[.,!?\n]')).first;
  final sliced = first.length > 48 ? first.substring(0, 48) : first;
  final topic = sliced.isEmpty ? 'this feeling' : sliced;
  final duet = input.isDuet;
  final m = duet ? Part.male : Part.both;
  final f = duet ? Part.female : Part.both;
  final text = _draftLines(input.language, topic.toLowerCase());
  final parts = [m, m, f, f, _both, _both, m, f];
  final raw = [for (var i = 0; i < text.length; i++) RawLine(i < 4 ? _v : _c, parts[i], text[i])];
  final bpm = tempoBpm[input.tempo]!;
  final lines = buildLines(id, raw, bpm);
  return Song(
    id: id,
    title: titleFrom(input.thoughts),
    thoughts: input.thoughts,
    mood: input.mood,
    genre: input.genre,
    language: input.language,
    bpm: bpm,
    key: 'C major',
    isDuet: input.isDuet,
    createdAt: isoNow(at),
    coverGradient: _gradients[hashString(id) % _gradients.length],
    lines: lines,
    durationMs: _durationFor(lines, bpm),
    status: SongStatus.draft,
  );
}

/// Recomputes timings + melody after lyrics are edited.
Song relayoutSong(Song song) {
  final lines = buildLines(
    song.id,
    song.lines.map((l) => RawLine(l.section, l.part, l.text)).toList(),
    song.bpm,
  );
  return song.copyWith(lines: lines, durationMs: _durationFor(lines, song.bpm));
}

const moods = Mood.values;
const genres = Genre.values;
const languages = Language.values;

const moodEmoji = {
  Mood.happy: '😊',
  Mood.sad: '😢',
  Mood.romantic: '💕',
  Mood.energetic: '⚡',
  Mood.calm: '🌙',
  Mood.nostalgic: '📼',
  Mood.hopeful: '🌅',
};
