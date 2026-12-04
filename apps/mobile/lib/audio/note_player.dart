// Plays the note editor's notes as soft plucked tones (port of
// apps/web/src/components/notes/notePlayer.ts). Flutter has no Web Audio, so
// the notes from the play position on are rendered into a WAV off the UI
// thread and played with [WavPlayer]; the position comes from a clock started
// when the sound starts.
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/tools_models.dart';
import '../core/core.dart';
import 'synth.dart' show encodeWav, synthSampleRate;
import 'wav_player.dart';

/// At most this much is rendered for one play, so a long file can't use up the memory.
const maxRenderMs = 6 * 60 * 1000;

const _tailSec = 0.3;

/// Adds one soft plucked note into [out]: a triangle plus a quiet octave, a
/// fast attack, a decay to a third, and a short release after the note ends.
void _pluck(
  Float32List out,
  int sr, {
  required int midi,
  required double atSec,
  required double durSec,
  required int velocity,
}) {
  final start = (atSec * sr).round();
  if (start >= out.length) return;
  final peak = 0.05 + 0.17 * math.pow(velocity / 127, 1.5);
  final hz = midiToHz(midi);
  final attack = math.max(1, (0.008 * sr).round());
  final decayEnd = math.max(attack + 1, (math.max(0.05, math.min(durSec, 0.8)) * sr).round());
  final decayMul = math.pow(0.35, 1 / (decayEnd - attack)).toDouble();
  final hold = math.max(decayEnd, (durSec * sr).round());
  final releaseMul = math.exp(-1 / (0.04 * sr));
  final len = hold + (_tailSec * sr).round();
  final end = math.min(out.length, start + len);
  final inc = hz / sr;
  var phase = 0.0;
  var env = 0.0;
  for (var i = 0; start + i < end; i++) {
    if (i < attack) {
      env = peak * i / attack;
    } else if (i < decayEnd) {
      env = i == attack ? peak : env * decayMul;
    } else if (i >= hold) {
      env *= releaseMul;
    }
    phase += inc;
    phase -= phase.floorToDouble();
    final tri = 4 * (phase - 0.5).abs() - 1;
    final octave = math.sin(4 * math.pi * phase) * 0.25;
    if (start + i >= 0) out[start + i] += (tri + octave) * env;
  }
}

/// What [renderNotesWav] plays: the notes that start in [fromMs]..[endMs], from [fromMs] on.
class NotesRender {
  const NotesRender({
    required this.notes,
    required this.fromMs,
    required this.endMs,
    this.sampleRate = synthSampleRate,
  });
  final List<MidiNote> notes;
  final double fromMs;
  final double endMs;
  final int sampleRate;
}

/// WAV bytes of [r]. Top level, for `compute`.
Uint8List renderNotesWav(NotesRender r) {
  final sr = r.sampleRate;
  final out = Float32List(math.max(1, ((r.endMs - r.fromMs) / 1000 * sr).ceil() + (_tailSec * sr).ceil()));
  for (final n in r.notes) {
    if (n.startMs < r.fromMs || n.startMs >= r.endMs) continue;
    _pluck(out, sr, midi: n.midi, atSec: (n.startMs - r.fromMs) / 1000, durSec: n.durMs / 1000, velocity: n.velocity);
  }
  return encodeWav(out, sr);
}

/// One short note, for hearing a key or a note being moved.
Uint8List pluckWav(int midi, {int velocity = 90}) {
  const sr = synthSampleRate;
  final out = Float32List((0.7 * sr).ceil());
  _pluck(out, sr, midi: midi, atSec: 0, durSec: 0.35, velocity: velocity);
  return encodeWav(out, sr);
}

/// Plays the editor's notes, and single notes while editing.
class NotePlayer {
  final WavPlayer _player = WavPlayer();
  final WavPlayer _ping = WavPlayer(takesFocus: false);
  final _pings = <(int, int), Uint8List>{};

  Stopwatch? _clock;
  Timer? _endTimer;
  double _fromMs = 0;

  /// Grows with every play and stop, so a slow start can tell it was overtaken.
  int _turn = 0;
  int _pingTurn = 0;
  bool _disposed = false;

  bool playing = false;

  /// Where it is now, in ms.
  double get positionMs => _fromMs + (_clock?.elapsedMicroseconds ?? 0) / 1000;

  /// One note, right now.
  Future<void> hear(int midi, {int velocity = 90}) async {
    if (_disposed) return;
    final turn = ++_pingTurn;
    final wav = _pings[(midi, velocity ~/ 16)] ??= pluckWav(midi, velocity: velocity);
    await _ping.load(wav);
    if (turn != _pingTurn || _disposed) return;
    await _ping.playFrom(Duration.zero);
  }

  /// Plays [notes] from [fromMs] to [endMs]. [onEnd] is called when it gets
  /// there by itself. Throws [StateError] when the sound can't be played.
  Future<void> play({
    required List<MidiNote> notes,
    required double fromMs,
    required double endMs,
    required VoidCallback onEnd,
  }) async {
    stop();
    final turn = _turn;
    playing = true;
    _fromMs = fromMs;
    final until = math.min(endMs, fromMs + maxRenderMs);
    final wav = await compute(renderNotesWav, NotesRender(notes: List.of(notes), fromMs: fromMs, endMs: until));
    if (turn != _turn) return;
    await _player.load(wav);
    if (turn != _turn) return;
    if (!_player.isLoaded) {
      stop();
      throw StateError("The notes couldn't be played.");
    }
    await _player.playFrom(Duration.zero);
    if (turn != _turn) {
      await _player.stop();
      return;
    }
    _clock = Stopwatch()..start();
    _endTimer = Timer(Duration(milliseconds: (until - fromMs).round()), () {
      if (turn != _turn) return;
      final at = positionMs;
      stop();
      _fromMs = at;
      onEnd();
    });
  }

  void stop() {
    _turn++;
    _endTimer?.cancel();
    _endTimer = null;
    if (_clock != null) _fromMs = positionMs;
    _clock = null;
    if (playing) unawaited(_player.stop());
    playing = false;
  }

  Future<void> dispose() async {
    _disposed = true;
    stop();
    await _player.dispose();
    await _ping.dispose();
  }
}
