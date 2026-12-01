// Dart port of packages/shared/src/types.ts.
//
// Field names and enum wire values match the TypeScript models exactly so the
// JSON produced here is the same shape the website and the future API use.

/// Which singer a lyric line belongs to in a duet.
enum Part {
  male,
  female,
  both;

  static Part fromJson(String v) => Part.values.byName(v);
  String toJson() => name;
}

/// What the user chose to sing in the studio.
enum SingChoice {
  male,
  female,
  both,
  solo;

  static SingChoice fromJson(String v) => SingChoice.values.byName(v);
  String toJson() => name;
}

enum SectionKind {
  intro,
  verse,
  prechorus,
  chorus,
  bridge,
  outro;

  static SectionKind fromJson(String v) => SectionKind.values.byName(v);
  String toJson() => name;
}

enum VoiceType {
  bass,
  baritone,
  tenor,
  alto,
  mezzo,
  soprano;

  static VoiceType fromJson(String v) => VoiceType.values.byName(v);
  String toJson() => name;
}

enum Mood {
  happy,
  sad,
  romantic,
  energetic,
  calm,
  nostalgic,
  hopeful;

  static Mood fromJson(String v) => Mood.values.byName(v);
  String toJson() => name;
}

enum Genre {
  pop,
  bollywood,
  acoustic,
  rnb,
  rock,
  lofi,
  edm,

  /// The classical ghazal; the other ghazal styles have their own arrangement.
  ghazal,
  filmiGhazal,
  modernGhazal,
  sufiGhazal;

  /// Unknown genres (from a newer server) show as pop instead of failing the whole song.
  static Genre fromJson(String v) => Genre.values.asNameMap()[v] ?? Genre.pop;
  String toJson() => name;

  bool get isGhazal =>
      this == ghazal ||
      this == filmiGhazal ||
      this == modernGhazal ||
      this == sufiGhazal;
}

/// The groove the music is played in: Hindustani taals (keherwa 8, dadra 6,
/// rupak 7, teentaal 16 beats) or a western feel. [auto] lets the genre decide.
enum Rhythm {
  auto,
  keherwa,
  dadra,
  rupak,
  teentaal,
  straight,
  swing,
  waltz;

  static Rhythm fromJson(Object? v) =>
      v is String ? Rhythm.values.asNameMap()[v] ?? Rhythm.auto : Rhythm.auto;
  String toJson() => name;
}

enum Language {
  english,
  hindi,
  hinglish,
  punjabi;

  static Language fromJson(String v) => Language.values.byName(v);
  String toJson() => name;
}

enum Tempo {
  slow,
  medium,
  fast;

  static Tempo fromJson(String v) => Tempo.values.byName(v);
  String toJson() => name;
}

enum SongStatus {
  draft,
  generating,
  ready;

  static SongStatus fromJson(String v) => SongStatus.values.byName(v);
  String toJson() => name;
}

enum Verdict {
  great,
  good,
  sharp,
  flat,
  late,
  missed;

  static Verdict fromJson(String v) => Verdict.values.byName(v);
  String toJson() => name;
}

enum ExerciseKind {
  warmup('warmup'),
  range('range'),
  pitch('pitch'),
  breath('breath'),
  trickySpot('tricky-spot');

  const ExerciseKind(this.wire);

  /// The value used in JSON (`'tricky-spot'` is not a valid Dart identifier).
  final String wire;

  static ExerciseKind fromJson(String v) =>
      ExerciseKind.values.firstWhere((k) => k.wire == v);
  String toJson() => wire;
}

/// One target note of the melody, used for the pitch line and scoring.
class MelodyNote {
  final int midi;
  final int startMs;
  final int durMs;

  const MelodyNote({
    required this.midi,
    required this.startMs,
    required this.durMs,
  });

  int get endMs => startMs + durMs;

  factory MelodyNote.fromJson(Map<String, dynamic> j) => MelodyNote(
    midi: (j['midi'] as num).toInt(),
    startMs: (j['startMs'] as num).toInt(),
    durMs: (j['durMs'] as num).toInt(),
  );

  Map<String, dynamic> toJson() => {
    'midi': midi,
    'startMs': startMs,
    'durMs': durMs,
  };
}

class LyricLine {
  final String id;
  final SectionKind section;
  final String text;
  final Part part;
  final int startMs;
  final int endMs;
  final List<MelodyNote> notes;

  const LyricLine({
    required this.id,
    required this.section,
    required this.text,
    required this.part,
    required this.startMs,
    required this.endMs,
    required this.notes,
  });

  LyricLine copyWith({String? text, Part? part, SectionKind? section}) =>
      LyricLine(
        id: id,
        section: section ?? this.section,
        text: text ?? this.text,
        part: part ?? this.part,
        startMs: startMs,
        endMs: endMs,
        notes: notes,
      );

  factory LyricLine.fromJson(Map<String, dynamic> j) => LyricLine(
    id: j['id'] as String,
    section: SectionKind.fromJson(j['section'] as String),
    text: j['text'] as String,
    part: Part.fromJson(j['part'] as String),
    startMs: (j['startMs'] as num).toInt(),
    endMs: (j['endMs'] as num).toInt(),
    notes: (j['notes'] as List)
        .map((n) => MelodyNote.fromJson(n as Map<String, dynamic>))
        .toList(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'section': section.toJson(),
    'text': text,
    'part': part.toJson(),
    'startMs': startMs,
    'endMs': endMs,
    'notes': notes.map((n) => n.toJson()).toList(),
  };
}

/// Audio URLs once generated (instrumental + per-part guide vocals).
class SongAudio {
  final String? instrumental;
  final String? maleVocal;
  final String? femaleVocal;
  final String? full;

  const SongAudio({
    this.instrumental,
    this.maleVocal,
    this.femaleVocal,
    this.full,
  });

  factory SongAudio.fromJson(Map<String, dynamic> j) => SongAudio(
    instrumental: j['instrumental'] as String?,
    maleVocal: j['maleVocal'] as String?,
    femaleVocal: j['femaleVocal'] as String?,
    full: j['full'] as String?,
  );

  Map<String, dynamic> toJson() => {
    if (instrumental != null) 'instrumental': instrumental,
    if (maleVocal != null) 'maleVocal': maleVocal,
    if (femaleVocal != null) 'femaleVocal': femaleVocal,
    if (full != null) 'full': full,
  };
}

class Song {
  final String id;
  final String title;
  final String thoughts;
  final Mood mood;
  final Genre genre;
  final Language language;
  final int bpm;

  /// Musical key, e.g. "G major".
  final String key;
  final int durationMs;
  final bool isDuet;
  final Rhythm rhythm;

  /// Light, soft arrangement: gentle vocals, few instruments, little percussion.
  final bool light;
  final String createdAt;

  /// Two hex colours, e.g. `['#FF4F81', '#9B6BFF']`.
  final List<String> coverGradient;
  final List<LyricLine> lines;
  final SongStatus status;
  final SongAudio? audio;

  const Song({
    required this.id,
    required this.title,
    required this.thoughts,
    required this.mood,
    required this.genre,
    required this.language,
    required this.bpm,
    required this.key,
    required this.durationMs,
    required this.isDuet,
    this.rhythm = Rhythm.auto,
    this.light = false,
    required this.createdAt,
    required this.coverGradient,
    required this.lines,
    required this.status,
    this.audio,
  });

  Song copyWith({
    String? title,
    String? key,
    int? durationMs,
    bool? isDuet,
    List<LyricLine>? lines,
    SongStatus? status,
    SongAudio? audio,
  }) => Song(
    id: id,
    title: title ?? this.title,
    thoughts: thoughts,
    mood: mood,
    genre: genre,
    language: language,
    bpm: bpm,
    key: key ?? this.key,
    durationMs: durationMs ?? this.durationMs,
    isDuet: isDuet ?? this.isDuet,
    rhythm: rhythm,
    light: light,
    createdAt: createdAt,
    coverGradient: coverGradient,
    lines: lines ?? this.lines,
    status: status ?? this.status,
    audio: audio ?? this.audio,
  );

  factory Song.fromJson(Map<String, dynamic> j) => Song(
    id: j['id'] as String,
    title: j['title'] as String,
    thoughts: j['thoughts'] as String,
    mood: Mood.fromJson(j['mood'] as String),
    genre: Genre.fromJson(j['genre'] as String),
    language: Language.fromJson(j['language'] as String),
    bpm: (j['bpm'] as num).toInt(),
    key: j['key'] as String,
    durationMs: (j['durationMs'] as num).toInt(),
    isDuet: j['isDuet'] as bool,
    rhythm: Rhythm.fromJson(j['rhythm']),
    light: j['light'] as bool? ?? false,
    createdAt: j['createdAt'] as String,
    coverGradient: (j['coverGradient'] as List).cast<String>(),
    lines: (j['lines'] as List)
        .map((l) => LyricLine.fromJson(l as Map<String, dynamic>))
        .toList(),
    status: SongStatus.fromJson(j['status'] as String),
    audio: j['audio'] == null
        ? null
        : SongAudio.fromJson(j['audio'] as Map<String, dynamic>),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'thoughts': thoughts,
    'mood': mood.toJson(),
    'genre': genre.toJson(),
    'language': language.toJson(),
    'bpm': bpm,
    'key': key,
    'durationMs': durationMs,
    'isDuet': isDuet,
    'rhythm': rhythm.toJson(),
    'light': light,
    'createdAt': createdAt,
    'coverGradient': coverGradient,
    'lines': lines.map((l) => l.toJson()).toList(),
    'status': status.toJson(),
    if (audio != null) 'audio': audio!.toJson(),
  };
}

class CreateSongInput {
  final String thoughts;
  final Mood mood;
  final Genre genre;
  final Language language;
  final bool isDuet;
  final Tempo tempo;
  final Rhythm rhythm;
  final bool light;

  const CreateSongInput({
    required this.thoughts,
    required this.mood,
    required this.genre,
    required this.language,
    required this.isDuet,
    required this.tempo,
    this.rhythm = Rhythm.auto,
    this.light = false,
  });

  Map<String, dynamic> toJson() => {
    'thoughts': thoughts,
    'mood': mood.toJson(),
    'genre': genre.toJson(),
    'language': language.toJson(),
    'isDuet': isDuet,
    'tempo': tempo.toJson(),
    'rhythm': rhythm.toJson(),
    'light': light,
  };
}

class VoiceProfile {
  final String userId;
  final int lowestMidi;
  final int highestMidi;

  /// Comfortable range is a bit narrower than the absolute range.
  final int comfortLowMidi;
  final int comfortHighMidi;
  final VoiceType voiceType;

  /// 0..100 — how steady sustained notes are.
  final int stability;

  /// 0..100 — average pitch accuracy over recent takes.
  final int accuracy;
  final bool consentVerified;

  /// The voice test's consent-phrase recording, once uploaded
  /// (`PUT /api/profile/voice/consent-audio`).
  final String? consentAudioUrl;
  final String updatedAt;

  const VoiceProfile({
    required this.userId,
    required this.lowestMidi,
    required this.highestMidi,
    required this.comfortLowMidi,
    required this.comfortHighMidi,
    required this.voiceType,
    required this.stability,
    required this.accuracy,
    required this.consentVerified,
    this.consentAudioUrl,
    required this.updatedAt,
  });

  VoiceProfile copyWith({
    int? lowestMidi,
    int? highestMidi,
    int? comfortLowMidi,
    int? comfortHighMidi,
    VoiceType? voiceType,
    int? stability,
    int? accuracy,
    bool? consentVerified,
    String? updatedAt,
  }) => VoiceProfile(
    userId: userId,
    lowestMidi: lowestMidi ?? this.lowestMidi,
    highestMidi: highestMidi ?? this.highestMidi,
    comfortLowMidi: comfortLowMidi ?? this.comfortLowMidi,
    comfortHighMidi: comfortHighMidi ?? this.comfortHighMidi,
    voiceType: voiceType ?? this.voiceType,
    stability: stability ?? this.stability,
    accuracy: accuracy ?? this.accuracy,
    consentVerified: consentVerified ?? this.consentVerified,
    consentAudioUrl: consentAudioUrl,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  factory VoiceProfile.fromJson(Map<String, dynamic> j) => VoiceProfile(
    userId: j['userId'] as String,
    lowestMidi: (j['lowestMidi'] as num).toInt(),
    highestMidi: (j['highestMidi'] as num).toInt(),
    comfortLowMidi: (j['comfortLowMidi'] as num).toInt(),
    comfortHighMidi: (j['comfortHighMidi'] as num).toInt(),
    voiceType: VoiceType.fromJson(j['voiceType'] as String),
    stability: (j['stability'] as num).toInt(),
    accuracy: (j['accuracy'] as num).toInt(),
    consentVerified: j['consentVerified'] as bool,
    consentAudioUrl: j['consentAudioUrl'] as String?,
    updatedAt: j['updatedAt'] as String,
  );

  Map<String, dynamic> toJson() => {
    'userId': userId,
    'lowestMidi': lowestMidi,
    'highestMidi': highestMidi,
    'comfortLowMidi': comfortLowMidi,
    'comfortHighMidi': comfortHighMidi,
    'voiceType': voiceType.toJson(),
    'stability': stability,
    'accuracy': accuracy,
    'consentVerified': consentVerified,
    if (consentAudioUrl != null) 'consentAudioUrl': consentAudioUrl,
    'updatedAt': updatedAt,
  };
}

/// One pitch reading captured while singing.
class PitchSample {
  final int tMs;

  /// Detected frequency in Hz, or null when silent/unvoiced.
  final double? hz;

  const PitchSample({required this.tMs, required this.hz});

  factory PitchSample.fromJson(Map<String, dynamic> j) => PitchSample(
    tMs: (j['tMs'] as num).toInt(),
    hz: (j['hz'] as num?)?.toDouble(),
  );

  Map<String, dynamic> toJson() => {'tMs': tMs, 'hz': hz};
}

class LineScore {
  final String lineId;
  final int accuracy; // 0..100
  final int timing; // 0..100
  final int avgCentsOff; // signed, + = sharp
  final Verdict verdict;

  const LineScore({
    required this.lineId,
    required this.accuracy,
    required this.timing,
    required this.avgCentsOff,
    required this.verdict,
  });

  factory LineScore.fromJson(Map<String, dynamic> j) => LineScore(
    lineId: j['lineId'] as String,
    accuracy: (j['accuracy'] as num).toInt(),
    timing: (j['timing'] as num).toInt(),
    avgCentsOff: (j['avgCentsOff'] as num).toInt(),
    verdict: Verdict.fromJson(j['verdict'] as String),
  );

  Map<String, dynamic> toJson() => {
    'lineId': lineId,
    'accuracy': accuracy,
    'timing': timing,
    'avgCentsOff': avgCentsOff,
    'verdict': verdict.toJson(),
  };
}

class TakeScore {
  final int overall;
  final int pitch;
  final int timing;
  final int stability;
  final List<LineScore> lines;
  final List<String> trickySpots; // lineIds
  final List<String> tips;

  const TakeScore({
    required this.overall,
    required this.pitch,
    required this.timing,
    required this.stability,
    required this.lines,
    required this.trickySpots,
    required this.tips,
  });

  factory TakeScore.fromJson(Map<String, dynamic> j) => TakeScore(
    overall: (j['overall'] as num).toInt(),
    pitch: (j['pitch'] as num).toInt(),
    timing: (j['timing'] as num).toInt(),
    stability: (j['stability'] as num).toInt(),
    lines: (j['lines'] as List)
        .map((l) => LineScore.fromJson(l as Map<String, dynamic>))
        .toList(),
    trickySpots: (j['trickySpots'] as List).cast<String>(),
    tips: (j['tips'] as List).cast<String>(),
  );

  Map<String, dynamic> toJson() => {
    'overall': overall,
    'pitch': pitch,
    'timing': timing,
    'stability': stability,
    'lines': lines.map((l) => l.toJson()).toList(),
    'trickySpots': trickySpots,
    'tips': tips,
  };
}

class Take {
  final String id;
  final String songId;
  final SingChoice choice;
  final String createdAt;
  final int durationMs;
  final TakeScore? score;
  final String? audioUrl;

  const Take({
    required this.id,
    required this.songId,
    required this.choice,
    required this.createdAt,
    required this.durationMs,
    this.score,
    this.audioUrl,
  });

  factory Take.fromJson(Map<String, dynamic> j) => Take(
    id: j['id'] as String,
    songId: j['songId'] as String,
    choice: SingChoice.fromJson(j['choice'] as String),
    createdAt: j['createdAt'] as String,
    durationMs: (j['durationMs'] as num).toInt(),
    score: j['score'] == null
        ? null
        : TakeScore.fromJson(j['score'] as Map<String, dynamic>),
    audioUrl: j['audioUrl'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'songId': songId,
    'choice': choice.toJson(),
    'createdAt': createdAt,
    'durationMs': durationMs,
    if (score != null) 'score': score!.toJson(),
    if (audioUrl != null) 'audioUrl': audioUrl,
  };
}

class Exercise {
  final String id;
  final ExerciseKind kind;
  final String title;
  final String description;
  final int minutes;

  /// Notes to sing, generated for the user's comfortable range.
  final List<MelodyNote>? notes;
  final String? songId;
  final String? lineId;
  final bool? done;

  const Exercise({
    required this.id,
    required this.kind,
    required this.title,
    required this.description,
    required this.minutes,
    this.notes,
    this.songId,
    this.lineId,
    this.done,
  });

  Exercise copyWith({bool? done}) => Exercise(
    id: id,
    kind: kind,
    title: title,
    description: description,
    minutes: minutes,
    notes: notes,
    songId: songId,
    lineId: lineId,
    done: done ?? this.done,
  );

  factory Exercise.fromJson(Map<String, dynamic> j) => Exercise(
    id: j['id'] as String,
    kind: ExerciseKind.fromJson(j['kind'] as String),
    title: j['title'] as String,
    description: j['description'] as String,
    minutes: (j['minutes'] as num).toInt(),
    notes: (j['notes'] as List?)
        ?.map((n) => MelodyNote.fromJson(n as Map<String, dynamic>))
        .toList(),
    songId: j['songId'] as String?,
    lineId: j['lineId'] as String?,
    done: j['done'] as bool?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.toJson(),
    'title': title,
    'description': description,
    'minutes': minutes,
    if (notes != null) 'notes': notes!.map((n) => n.toJson()).toList(),
    if (songId != null) 'songId': songId,
    if (lineId != null) 'lineId': lineId,
    if (done != null) 'done': done,
  };
}

class ProgressPoint {
  final String date; // YYYY-MM-DD
  final int accuracy;
  final int rangeSemitones;
  final int minutes;

  const ProgressPoint({
    required this.date,
    required this.accuracy,
    required this.rangeSemitones,
    required this.minutes,
  });

  factory ProgressPoint.fromJson(Map<String, dynamic> j) => ProgressPoint(
    date: j['date'] as String,
    accuracy: (j['accuracy'] as num).toInt(),
    rangeSemitones: (j['rangeSemitones'] as num).toInt(),
    minutes: (j['minutes'] as num).toInt(),
  );

  Map<String, dynamic> toJson() => {
    'date': date,
    'accuracy': accuracy,
    'rangeSemitones': rangeSemitones,
    'minutes': minutes,
  };
}
