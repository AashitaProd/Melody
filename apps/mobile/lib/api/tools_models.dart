// Studio tools, ideas and note data: the shapes of /api/tools/*, /api/ideas
// and /api/transcribe (see packages/shared/src/tools.ts, ideas.ts, midi.ts).

/// A studio tool. Mirrors `ToolId` in packages/shared/src/tools.ts.
enum ToolId {
  singer,
  stems,
  extend,
  remix,
  replace,
  master,
  midi,
  song;

  static ToolId? tryParse(Object? v) {
    for (final t in values) {
      if (t.name == v) return t;
    }
    return null;
  }
}

/// What a tool works on. `name` is filled in by the server.
sealed class ToolSource {
  const ToolSource({this.name});

  final String? name;

  /// Stable id for comparing two sources.
  String get key;

  Map<String, dynamic> toJson();

  static ToolSource fromJson(Map<String, dynamic> j) {
    final name = j['name'] as String?;
    return switch (j['kind']) {
      'song' => ToolSongSource(j['songId'] as String, name: name),
      'upload' => ToolUploadSource(j['uploadId'] as String, name: name),
      'run' => ToolRunSource(j['runId'] as String, j['output'] as String, name: name),
      _ => throw FormatException('Unknown tool source ${j['kind']}'),
    };
  }

  @override
  bool operator ==(Object other) => other is ToolSource && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

class ToolSongSource extends ToolSource {
  const ToolSongSource(this.songId, {super.name});
  final String songId;
  @override
  String get key => 'song:$songId';
  @override
  Map<String, dynamic> toJson() => {'kind': 'song', 'songId': songId, 'name': ?name};
}

class ToolUploadSource extends ToolSource {
  const ToolUploadSource(this.uploadId, {super.name});
  final String uploadId;
  @override
  String get key => 'upload:$uploadId';
  @override
  Map<String, dynamic> toJson() => {'kind': 'upload', 'uploadId': uploadId, 'name': ?name};
}

class ToolRunSource extends ToolSource {
  const ToolRunSource(this.runId, this.output, {super.name});
  final String runId;
  final String output;
  @override
  String get key => 'run:$runId:$output';
  @override
  Map<String, dynamic> toJson() => {'kind': 'run', 'runId': runId, 'output': output, 'name': ?name};
}

enum ToolRunStatus {
  queued,
  running,
  done,
  failed;

  bool get active => this == queued || this == running;
  bool get finished => this == done || this == failed;

  static ToolRunStatus parse(Object? v) =>
      values.firstWhere((s) => s.name == v, orElse: () => ToolRunStatus.failed);
}

/// One file a tool made.
class ToolOutput {
  const ToolOutput({required this.id, required this.label, required this.kind, required this.url, this.durationMs});

  /// Short id, unique within the run: "master", "vocals", "midi".
  final String id;
  final String label;

  /// `'audio'` or `'midi'`.
  final String kind;
  final String url;
  final int? durationMs;

  bool get isAudio => kind == 'audio';
  bool get isMidi => kind == 'midi';

  factory ToolOutput.fromJson(Map<String, dynamic> j) => ToolOutput(
    id: j['id'] as String,
    label: (j['label'] as String?) ?? (j['id'] as String),
    kind: (j['kind'] as String?) ?? 'audio',
    url: (j['url'] as String?) ?? '',
    durationMs: (j['durationMs'] as num?)?.round(),
  );
}

class ToolRun {
  const ToolRun({
    required this.id,
    required this.tool,
    required this.source,
    required this.params,
    required this.status,
    required this.progress,
    required this.step,
    required this.outputs,
    required this.createdAt,
    required this.updatedAt,
    this.error,
    this.info,
    this.songId,
  });

  final String id;
  final ToolId tool;
  final ToolSource source;
  final Map<String, dynamic> params;
  final ToolRunStatus status;

  /// 0..100
  final int progress;

  /// What is happening now, in words: "Measuring loudness".
  final String step;
  final String? error;
  final List<ToolOutput> outputs;

  /// Facts about the result, such as loudness before and after.
  final Map<String, dynamic>? info;

  /// The song this run made (tool `song`).
  final String? songId;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory ToolRun.fromJson(Map<String, dynamic> j) => ToolRun(
    id: j['id'] as String,
    tool: ToolId.tryParse(j['tool']) ?? ToolId.master,
    source: ToolSource.fromJson((j['source'] as Map).cast<String, dynamic>()),
    params: ((j['params'] as Map?) ?? const {}).cast<String, dynamic>(),
    status: ToolRunStatus.parse(j['status']),
    progress: (j['progress'] as num?)?.round() ?? 0,
    step: (j['step'] as String?) ?? '',
    error: j['error'] as String?,
    outputs: ((j['outputs'] as List?) ?? const [])
        .map((e) => ToolOutput.fromJson((e as Map).cast<String, dynamic>()))
        .toList(),
    info: (j['info'] as Map?)?.cast<String, dynamic>(),
    songId: j['songId'] as String?,
    createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? '') ?? DateTime.now(),
    updatedAt: DateTime.tryParse((j['updatedAt'] as String?) ?? '') ?? DateTime.now(),
  );
}

/// A recording uploaded to work on.
class ToolUpload {
  const ToolUpload({required this.uploadId, required this.name, required this.durationMs, required this.url});

  final String uploadId;
  final String name;
  final int durationMs;
  final String url;

  factory ToolUpload.fromJson(Map<String, dynamic> j) => ToolUpload(
    uploadId: j['uploadId'] as String,
    name: (j['name'] as String?) ?? 'Recording',
    durationMs: (j['durationMs'] as num?)?.round() ?? 0,
    url: (j['url'] as String?) ?? '',
  );
}

/// A tool this server can or cannot run right now.
class ToolStatus {
  const ToolStatus({required this.id, required this.available, this.reason});

  final ToolId id;
  final bool available;

  /// Why not, when unavailable.
  final String? reason;
}

/// An AI singer to choose from.
class AiVoiceChoice {
  const AiVoiceChoice({required this.id, required this.name, required this.description, required this.url});

  final String id;
  final String name;
  final String description;

  /// A short sample to listen to (already resolved against the server).
  final String url;
}

/// `GET /api/tools`.
class ToolsInfo {
  const ToolsInfo({required this.tools, required this.voices, required this.fourStems});

  final List<ToolStatus> tools;
  final List<AiVoiceChoice> voices;

  /// Whether stems can be split in 4 parts.
  final bool fourStems;

  ToolStatus? status(ToolId id) {
    for (final t in tools) {
      if (t.id == id) return t;
    }
    return null;
  }

  static ToolsInfo fromJson(Map<String, dynamic> j, String Function(String) resolve) => ToolsInfo(
    tools: [
      for (final e in (j['tools'] as List? ?? const []))
        if (ToolId.tryParse((e as Map)['id']) case final id?)
          ToolStatus(id: id, available: e['available'] == true, reason: e['reason'] as String?),
    ],
    voices: [
      for (final e in (j['voices'] as List? ?? const []))
        AiVoiceChoice(
          id: (e as Map)['id'] as String,
          name: (e['name'] as String?) ?? '',
          description: (e['description'] as String?) ?? '',
          url: resolve((e['url'] as String?) ?? ''),
        ),
    ],
    fourStems: j['fourStems'] == true,
  );
}

/// Audio file format for a download.
enum AudioFormat { mp3, wav, flac }

// ---------------------------------------------------------------- notes

/// One note of a MIDI result.
class MidiNote {
  const MidiNote({required this.midi, required this.startMs, required this.durMs, required this.velocity});

  /// 0..127; 60 is middle C.
  final int midi;
  final double startMs;
  final double durMs;

  /// 1..127, how hard it is played.
  final int velocity;

  double get endMs => startMs + durMs;

  MidiNote copyWith({int? midi, double? startMs, double? durMs, int? velocity}) => MidiNote(
    midi: midi ?? this.midi,
    startMs: startMs ?? this.startMs,
    durMs: durMs ?? this.durMs,
    velocity: velocity ?? this.velocity,
  );

  factory MidiNote.fromJson(Map<String, dynamic> j) => MidiNote(
    midi: (j['midi'] as num).round(),
    startMs: (j['startMs'] as num).toDouble(),
    durMs: (j['durMs'] as num).toDouble(),
    velocity: (j['velocity'] as num?)?.round() ?? 100,
  );

  Map<String, dynamic> toJson() => {'midi': midi, 'startMs': startMs, 'durMs': durMs, 'velocity': velocity};

  @override
  bool operator ==(Object other) =>
      other is MidiNote &&
      other.midi == midi &&
      other.startMs == startMs &&
      other.durMs == durMs &&
      other.velocity == velocity;

  @override
  int get hashCode => Object.hash(midi, startMs, durMs, velocity);
}

class MidiData {
  const MidiData({required this.bpm, required this.notes});

  final double bpm;
  final List<MidiNote> notes;

  factory MidiData.fromJson(Map<String, dynamic> j) => MidiData(
    bpm: (j['bpm'] as num?)?.toDouble() ?? 120,
    notes: ((j['notes'] as List?) ?? const [])
        .map((e) => MidiNote.fromJson((e as Map).cast<String, dynamic>()))
        .toList(),
  );

  Map<String, dynamic> toJson() => {'bpm': bpm, 'notes': [for (final n in notes) n.toJson()]};
}

// ---------------------------------------------------------------- ideas

/// A saved idea from the Create screen. `form` belongs to the client that
/// wrote it; the server only stores it (the web app writes the same shape).
class Idea {
  const Idea({required this.id, required this.form, required this.songId, required this.createdAt, required this.updatedAt});

  final String id;
  final Map<String, dynamic> form;

  /// The song made from it.
  final String? songId;
  final String createdAt;
  final String updatedAt;

  /// The idea text as written (`form.thoughts`, as the web writes it).
  String get text => (form['thoughts'] as String?)?.trim() ?? '';

  factory Idea.fromJson(Map<String, dynamic> j) => Idea(
    id: j['id'] as String,
    form: ((j['form'] as Map?) ?? const {}).cast<String, dynamic>(),
    songId: j['songId'] as String?,
    createdAt: (j['createdAt'] as String?) ?? '',
    updatedAt: (j['updatedAt'] as String?) ?? '',
  );
}
