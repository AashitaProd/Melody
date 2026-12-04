// MIDI files: notes to and from the standard .mid format, for the note
// editor. Dart port of packages/shared/src/midi.ts (writeMidi, readMidi,
// sortNotes, quantize); it writes byte-for-byte the same files.
import 'dart:math' as math;
import 'dart:typed_data';

import '../api/tools_models.dart';
import 'js_compat.dart';

/// A .mid file that can't be read. [message] is meant for the user.
class MidiError implements Exception {
  const MidiError(this.message);
  final String message;

  @override
  String toString() => 'MidiError: $message';
}

const _ticksPerBeat = 480;
const _minNoteMs = 10;

int _compareNotes(MidiNote a, MidiNote b) {
  final d = a.startMs.compareTo(b.startMs);
  return d != 0 ? d : a.midi.compareTo(b.midi);
}

/// Sorts like JavaScript's (stable) `Array.prototype.sort`: equal items keep their order.
List<T> _stableSorted<T>(List<T> items, int Function(T a, T b) compare) {
  final order = List<int>.generate(items.length, (i) => i)
    ..sort((a, b) {
      final d = compare(items[a], items[b]);
      return d != 0 ? d : a - b;
    });
  return [for (final i in order) items[i]];
}

/// In playing order: by start, then from low to high. A new list.
List<T> sortNotes<T extends MidiNote>(Iterable<T> notes) => _stableSorted(notes.toList(), _compareNotes);

int _whole(num v, int lo, int hi) => math.max(lo, math.min(hi, jsRound(v)));

/// Variable-length number, 7 bits a byte.
List<int> _varLen(int value) {
  final out = [value & 0x7f];
  for (var v = value >> 7; v > 0; v >>= 7) {
    out.insert(0, (v & 0x7f) | 0x80);
  }
  return out;
}

List<int> _u32(int v) => [(v >> 24) & 255, (v >> 16) & 255, (v >> 8) & 255, v & 255];

typedef _Event = ({int at, bool off, List<int> bytes});

/// One track at a fixed tempo. Notes of one pitch that overlap are cut short, as a piano key would be.
Uint8List writeMidi(MidiData data) {
  final tempo = _whole(60000000 / math.max(1, data.bpm), 1, 0xffffff);
  int tick(num ms) => math.max(0, jsRound((ms * 1000 * _ticksPerBeat) / tempo));
  final sorted = sortNotes(data.notes);
  // The next note of the same key, for every note (found walking backwards).
  final nextSame = List<MidiNote?>.filled(sorted.length, null);
  final later = <int, MidiNote>{};
  for (var i = sorted.length - 1; i >= 0; i--) {
    final key = _whole(sorted[i].midi, 0, 127);
    nextSame[i] = later[key];
    later[key] = sorted[i];
  }
  final events = <_Event>[];
  for (var i = 0; i < sorted.length; i++) {
    final n = sorted[i];
    final key = _whole(n.midi, 0, 127);
    final from = tick(n.startMs);
    var to = math.max(from + 1, tick(n.startMs + n.durMs));
    final next = nextSame[i];
    if (next != null) to = math.min(to, math.max(from + 1, tick(next.startMs)));
    events.add((at: from, off: false, bytes: [0x90, key, _whole(n.velocity, 1, 127)]));
    events.add((at: to, off: true, bytes: [0x80, key, 0]));
  }
  // At the same moment a key goes up before it goes down again.
  final ordered = _stableSorted<_Event>(events, (a, b) {
    final d = a.at - b.at;
    return d != 0 ? d : (b.off ? 1 : 0) - (a.off ? 1 : 0);
  });
  final track = <int>[0, 0xff, 0x51, 3, (tempo >> 16) & 255, (tempo >> 8) & 255, tempo & 255];
  var last = 0;
  for (final e in ordered) {
    track
      ..addAll(_varLen(e.at - last))
      ..addAll(e.bytes);
    last = e.at;
  }
  track.addAll(const [0, 0xff, 0x2f, 0]);
  return Uint8List.fromList([
    ...'MThd'.codeUnits,
    ..._u32(6),
    0,
    0,
    0,
    1,
    _ticksPerBeat >> 8,
    _ticksPerBeat & 255,
    ...'MTrk'.codeUnits,
    ..._u32(track.length),
    ...track,
  ]);
}

typedef _Open = ({int velocity, int from});

/// All the notes of a .mid file, drums left out. Throws a [MidiError] when it can't be read.
MidiData readMidi(Uint8List bytes) {
  var at = 0;
  int byte() {
    if (at >= bytes.length) throw const MidiError('This MIDI file is cut short.');
    return bytes[at++];
  }

  int number(int size) {
    var v = 0;
    for (var i = 0; i < size; i++) {
      v = v * 256 + byte();
    }
    return v;
  }

  String tag() => String.fromCharCodes([byte(), byte(), byte(), byte()]);
  int variable() {
    var v = 0;
    for (var i = 0; i < 4; i++) {
      final b = byte();
      v = v * 128 + (b & 0x7f);
      if (b < 0x80) return v;
    }
    throw const MidiError('This MIDI file is damaged.');
  }

  if (bytes.length < 14 || tag() != 'MThd') throw const MidiError('This is not a MIDI file.');
  final headerEnd = number(4) + at;
  number(2);
  final tracks = number(2);
  final division = number(2);
  at = headerEnd;
  // With the top bit set, ticks are fractions of a film frame instead of a beat.
  final smpte = division & 0x8000 != 0 ? 256 - (division >> 8) : 0;
  final ticksPerSecond = smpte != 0 ? smpte * (division & 0xff) : 0;
  final perBeat = division & 0x7fff;
  if (smpte != 0 ? ticksPerSecond == 0 : perBeat == 0) throw const MidiError('This MIDI file is damaged.');

  final tempos = <({int tick, int tempo})>[];
  final raw = <({int key, int velocity, int from, int to})>[];
  for (var t = 0; t < tracks && at + 8 <= bytes.length;) {
    final name = tag();
    final size = number(4);
    final end = math.min(bytes.length, at + size);
    if (name != 'MTrk') {
      at = end;
      continue;
    }
    t++;
    var tick = 0;
    var status = 0;
    final open = <int, List<_Open>>{};
    void close(int id, int key) {
      final list = open[id];
      if (list == null || list.isEmpty) return;
      final n = list.removeAt(0);
      raw.add((key: key, velocity: n.velocity, from: n.from, to: tick));
    }

    while (at < end) {
      tick += variable();
      var b = byte();
      if (b == 0xff) {
        final type = byte();
        final length = variable();
        if (type == 0x51 && length == 3) {
          tempos.add((tick: tick, tempo: number(3)));
        } else {
          at += length;
        }
        if (type == 0x2f) break;
        continue;
      }
      if (b == 0xf0 || b == 0xf7) {
        final length = variable();
        at += length;
        continue;
      }
      // A data byte here means: the same command as last time.
      if (b >= 0x80) {
        status = b;
        b = byte();
      }
      final command = status >> 4;
      final channel = status & 15;
      if (command < 8 || command == 15) throw const MidiError('This MIDI file is damaged.');
      final second = command == 12 || command == 13 ? 0 : byte();
      if (channel == 9) continue;
      final id = channel * 128 + b;
      if (command == 9 && second > 0) {
        (open[id] ??= []).add((velocity: second, from: tick));
      } else if (command == 8 || command == 9) {
        close(id, b);
      }
    }
    for (final e in open.entries.toList()) {
      for (var i = e.value.length; i > 0; i--) {
        close(e.key, e.key % 128);
      }
    }
    at = end;
  }

  final tempoMap = _stableSorted(tempos, (a, b) => a.tick - b.tick);
  double toMs(int tick) {
    if (smpte != 0) return (tick * 1000) / ticksPerSecond;
    var ms = 0.0;
    var from = 0;
    var tempo = 500000;
    for (final c in tempoMap) {
      if (c.tick >= tick) break;
      ms += ((c.tick - from) * tempo) / perBeat / 1000;
      from = c.tick;
      tempo = c.tempo;
    }
    return ms + ((tick - from) * tempo) / perBeat / 1000;
  }

  final notes = [
    for (final n in raw)
      () {
        // Both ends are rounded, not the length, so saving a file again doesn't move a note's end.
        final startMs = jsRound(toMs(n.from));
        return MidiNote(
          midi: n.key,
          velocity: n.velocity,
          startMs: startMs.toDouble(),
          durMs: math.max(_minNoteMs, jsRound(toMs(n.to)) - startMs).toDouble(),
        );
      }(),
  ];
  final first = tempoMap.isEmpty ? 0 : tempoMap.first.tempo;
  final tempo = first == 0 ? 500000 : first;
  return MidiData(bpm: jsRound((60000000 / tempo) * 100) / 100, notes: sortNotes(notes));
}

/// Notes moved to the nearest grid step (`division` steps per beat); never shorter than one step.
List<T> quantize<T extends MidiNote>(Iterable<T> notes, double bpm, int division) {
  final step = 60000 / bpm / division;
  return [
    for (final n in notes)
      n.copyWith(
            startMs: jsRound(jsRound(n.startMs / step) * step).toDouble(),
            durMs: jsRound(math.max(1, jsRound(n.durMs / step)) * step).toDouble(),
          )
          as T,
  ];
}

/// The end of the last note, in ms.
double lastEnd(Iterable<MidiNote> notes) => notes.fold(0.0, (end, n) => math.max(end, n.startMs + n.durMs));
