import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../core/core.dart';
import 'app_store.dart';

/// The studio tools' data: what the server can run, and the user's runs.
///
/// One per [AppStore] (see [ToolsController.of]), shared by the Tools tab,
/// a tool's page and a result's page so a started or deleted run shows
/// everywhere at once. Screens poll while something is running.
class ToolsController extends ChangeNotifier {
  ToolsController(this.api);

  final ApiClient api;

  static final _byStore = Expando<ToolsController>('tools');

  /// The controller that belongs to [store], made on first use.
  static ToolsController of(AppStore store) => _byStore[store] ??= ToolsController(store.api);

  ToolsInfo? info;
  ApiException? infoError;
  bool infoLoading = false;

  List<ToolRun>? runs;
  ApiException? runsError;
  bool runsLoading = false;

  bool _disposed = false;

  bool get anyActive => runs?.any((r) => r.status.active) ?? false;

  ToolRun? runById(String id) {
    for (final r in runs ?? const <ToolRun>[]) {
      if (r.id == id) return r;
    }
    return null;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Loads what is missing (or failed before).
  void ensureLoaded() {
    if (info == null && !infoLoading) loadInfo();
    if (runs == null && !runsLoading) loadRuns();
  }

  Future<void> refresh() => Future.wait([loadInfo(silent: true), loadRuns(silent: true)]);

  Future<void> loadInfo({bool silent = false}) async {
    infoLoading = true;
    if (!silent) infoError = null;
    _changed();
    try {
      info = await api.toolsInfo();
      infoError = null;
    } on ApiException catch (e) {
      infoError = e;
    }
    infoLoading = false;
    _changed();
  }

  /// A silent load keeps the list on screen when it fails.
  Future<void> loadRuns({bool silent = false}) async {
    runsLoading = true;
    if (!silent) runsError = null;
    _changed();
    try {
      runs = await api.listToolRuns();
      runsError = null;
    } on ApiException catch (e) {
      if (!silent || runs == null) runsError = e;
    }
    runsLoading = false;
    _changed();
  }

  /// Puts a fresh copy of [run] in the list (first when it is new).
  void upsert(ToolRun run) {
    final list = runs;
    if (list == null) {
      runs = [run];
    } else {
      final i = list.indexWhere((r) => r.id == run.id);
      runs = i < 0 ? [run, ...list] : ([...list]..[i] = run);
    }
    _changed();
  }

  Future<ToolRun> start(ToolId tool, ToolSource source, Map<String, dynamic> params) async {
    final run = await api.startTool(tool, source, params);
    upsert(run);
    return run;
  }

  Future<void> delete(String id) async {
    try {
      await api.deleteToolRun(id);
    } on ApiException catch (e) {
      // Already gone is what was wanted.
      if (!e.isNotFound) rethrow;
    }
    runs = runs?.where((r) => r.id != id).toList();
    _changed();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

// ---------------------------------------------------------------- sources

/// Something a tool can work on, with what the forms need to know about it.
class PickedSource {
  const PickedSource({required this.source, required this.name, required this.durationMs, this.url, this.song});

  final ToolSource source;
  final String name;
  final int durationMs;

  /// Playable address (already resolved for this device).
  final String? url;

  /// The song it came from, when known.
  final Song? song;
}

/// The finished songs and earlier results a tool can work on.
class SourceChoices {
  const SourceChoices({required this.songs, required this.results});

  static const empty = SourceChoices(songs: [], results: []);

  final List<PickedSource> songs;
  final List<PickedSource> results;

  Iterable<PickedSource> get all => [...songs, ...results];

  /// The choice for [source], when it is still there.
  PickedSource? find(ToolSource source) {
    for (final s in all) {
      if (s.source == source) return s;
    }
    return null;
  }
}

/// "Teri Yaadein (Mastered)".
String resultName(ToolRun run, String label) => '${run.source.name ?? 'My recording'} ($label)';

/// Whether a result is a whole song, not a separate part of one.
bool isWholeSong(ToolId tool, String output) =>
    const {ToolId.master, ToolId.extend, ToolId.remix, ToolId.replace}.contains(tool) ||
    (tool == ToolId.singer && output == 'full');

PickedSource pickedFromSong(Song song, {String Function(String)? resolve}) {
  final url = song.audio?.full;
  return PickedSource(
    source: ToolSongSource(song.id, name: song.title),
    name: song.title,
    durationMs: song.durationMs,
    url: url == null ? null : (resolve ?? _same)(url),
    song: song,
  );
}

PickedSource pickedFromUpload(ToolUpload u, {String Function(String)? resolve}) => PickedSource(
  source: ToolUploadSource(u.uploadId, name: u.name),
  name: u.name,
  durationMs: u.durationMs,
  url: u.url.isEmpty ? null : (resolve ?? _same)(u.url),
);

String _same(String s) => s;

/// The song a run started from, through any runs in between.
Song? originSong(ToolRun run, List<ToolRun> runs, List<Song> songs) {
  var source = run.source;
  for (var hop = 0; hop < 50; hop++) {
    switch (source) {
      case ToolSongSource(:final songId):
        for (final s in songs) {
          if (s.id == songId) return s;
        }
        return null;
      case ToolUploadSource():
        return null;
      case ToolRunSource(:final runId):
        ToolRun? parent;
        for (final r in runs) {
          if (r.id == runId) parent = r;
        }
        if (parent == null) return null;
        source = parent.source;
    }
  }
  return null;
}

/// Everything that can be worked on: finished songs with sound, and the sound
/// files of finished runs.
SourceChoices buildSourceChoices(List<Song> songs, List<ToolRun> runs, {String Function(String)? resolve}) {
  final r = resolve ?? _same;
  return SourceChoices(
    songs: [
      for (final s in songs)
        if (s.status == SongStatus.ready && (s.audio?.full ?? '').isNotEmpty) pickedFromSong(s, resolve: r),
    ],
    results: [
      for (final run in runs)
        if (run.status == ToolRunStatus.done)
          for (final o in run.outputs)
            if (o.isAudio)
              PickedSource(
                source: ToolRunSource(run.id, o.id, name: resultName(run, o.label)),
                name: resultName(run, o.label),
                durationMs: o.durationMs ?? 0,
                url: o.url.isEmpty ? null : r(o.url),
                song: originSong(run, runs, songs),
              ),
    ],
  );
}

// ---------------------------------------------------------------- mastering

/// Mirrors MASTER_PRESETS in packages/shared/src/tools.ts.
const masterPresets = ['balanced', 'warm', 'bright', 'punchy', 'vocal'];

/// Target loudness in LUFS (MASTER_LOUDNESS).
const masterLoudness = {'streaming': -14, 'loud': -11, 'club': -9};

/// Loudness of one piece of audio.
class LoudnessInfo {
  const LoudnessInfo({required this.lufs, required this.peakDb});

  final double lufs;
  final double peakDb;

  static LoudnessInfo? tryParse(Object? j) {
    if (j is! Map) return null;
    final lufs = j['lufs'];
    final peak = j['peakDb'];
    if (lufs is! num || peak is! num) return null;
    return LoudnessInfo(lufs: lufs.toDouble(), peakDb: peak.toDouble());
  }
}

/// `run.info` of a master run: loudness before and after.
class MasterInfo {
  const MasterInfo({required this.before, required this.after});

  final LoudnessInfo before;
  final LoudnessInfo after;

  static MasterInfo? tryParse(Map<String, dynamic>? info) {
    final before = LoudnessInfo.tryParse(info?['before']);
    final after = LoudnessInfo.tryParse(info?['after']);
    return before == null || after == null ? null : MasterInfo(before: before, after: after);
  }
}

// ---------------------------------------------------------------- files

/// Audio types by file ending, for files picked from the phone.
const audioTypeByEnding = {
  'mp3': 'audio/mpeg',
  'wav': 'audio/wav',
  'flac': 'audio/flac',
  'm4a': 'audio/mp4',
  'mp4': 'audio/mp4',
  'aac': 'audio/aac',
  'ogg': 'audio/ogg',
  'opus': 'audio/opus',
  'webm': 'audio/webm',
};

/// The audio type a file name's ending says, or null when it is no audio file we take.
String? audioTypeFor(String fileName) {
  final dot = fileName.lastIndexOf('.');
  if (dot < 0) return null;
  return audioTypeByEnding[fileName.substring(dot + 1).toLowerCase()];
}

/// The file name without its ending ("Demo take.m4a" → "Demo take").
String baseName(String fileName) {
  final dot = fileName.lastIndexOf('.');
  return (dot > 0 ? fileName.substring(0, dot) : fileName).trim();
}

/// A name that is safe as a file name on every system.
String safeFileName(String name) {
  final s = name.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return s.isEmpty ? 'Melody' : s;
}
