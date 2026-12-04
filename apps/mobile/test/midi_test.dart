import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/api/tools_models.dart';
import 'package:songmate/core/midi.dart';

// Ported from packages/shared/src/midi.test.ts.

const _notes = [
  MidiNote(midi: 60, startMs: 0, durMs: 500, velocity: 90),
  MidiNote(midi: 64, startMs: 0, durMs: 250, velocity: 1),
  MidiNote(midi: 60, startMs: 500, durMs: 1000, velocity: 127),
  MidiNote(midi: 127, startMs: 123456, durMs: 40, velocity: 64),
];

void _near(num a, num b) => expect((a - b).abs() <= 2, isTrue, reason: '$a vs $b');

Uint8List _file(List<int> division, List<List<int>> tracks) => Uint8List.fromList([
  0x4d,
  0x54,
  0x68,
  0x64,
  0,
  0,
  0,
  6,
  0,
  1,
  0,
  tracks.length,
  ...division,
  for (final t in tracks) ...[0x4d, 0x54, 0x72, 0x6b, 0, 0, 0, t.length, ...t],
]);

void main() {
  test('notes survive writing and reading', () {
    for (final bpm in [60.0, 97.3, 120.0, 200.0]) {
      final back = readMidi(writeMidi(MidiData(bpm: bpm, notes: _notes)));
      _near(back.bpm, bpm);
      expect(
        [
          for (final n in back.notes) [n.midi, n.velocity],
        ],
        [
          for (final n in _notes) [n.midi, n.velocity],
        ],
      );
      for (var i = 0; i < back.notes.length; i++) {
        _near(back.notes[i].startMs, _notes[i].startMs);
        _near(back.notes[i].durMs, _notes[i].durMs);
      }
    }
    expect(readMidi(writeMidi(const MidiData(bpm: 120, notes: []))).notes, isEmpty);
  });

  test('writes a standard one-track file', () {
    final bytes = writeMidi(
      const MidiData(bpm: 120, notes: [MidiNote(midi: 60, startMs: 0, durMs: 500, velocity: 100)]),
    );
    expect(ascii.decode(bytes.sublist(0, 4)), 'MThd');
    expect(bytes.sublist(8, 14), [0, 0, 0, 1, 480 >> 8, 480 & 255]);
    expect(ascii.decode(bytes.sublist(14, 18)), 'MTrk');
    // Tempo 500000 µs a beat, note on, half a second (480 ticks = 0x83 0x60), note off, end of track.
    expect(bytes.sublist(22), [
      0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20, //
      0, 0x90, 60, 100,
      0x83, 0x60, 0x80, 60, 0,
      0, 0xff, 0x2f, 0,
    ]);
  });

  test('overlapping notes of one pitch are cut at the next one', () {
    final back = readMidi(
      writeMidi(
        const MidiData(
          bpm: 120,
          notes: [
            MidiNote(midi: 60, startMs: 0, durMs: 1000, velocity: 80),
            MidiNote(midi: 60, startMs: 400, durMs: 300, velocity: 80),
          ],
        ),
      ),
    );
    expect(
      [
        for (final n in back.notes) [n.startMs, n.durMs],
      ],
      [
        [0, 400],
        [400, 300],
      ],
    );
  });

  test('other programs’ files: tempo changes in another track, running status, note-on 0, drums, sysex', () {
    final tempoTrack = [0, 0xff, 0x51, 3, 0x07, 0xa1, 0x20, 96, 0xff, 0x51, 3, 0x0f, 0x42, 0x40, 0, 0xff, 0x2f, 0];
    final track = [
      0, 0xf0, 2, 1, 0xf7, // sysex
      0, 0xc0, 5, // program change
      0, 0x99, 36, 100, // a drum
      0, 0x90, 60, 100, 96, 60, 0, // one beat, then off as note-on 0 with running status
      0, 62, 90, 96, 0x80, 62, 0,
      0, 0xff, 0x2f, 0,
    ];
    final d = readMidi(_file([0, 96], [tempoTrack, track]));
    expect(d.bpm, 120);
    expect(
      [
        for (final n in d.notes) [n.midi, n.startMs, n.durMs],
      ],
      [
        [60, 0, 500],
        [62, 500, 1000],
      ],
    );
  });

  test('film-frame timing', () {
    final d = readMidi(
      _file(
        [256 - 25, 40],
        [
          [0, 0x90, 60, 100, 0x87, 0x68, 0x80, 60, 0, 0, 0xff, 0x2f, 0],
        ],
      ),
    );
    expect(
      [
        for (final n in d.notes) [n.startMs, n.durMs],
      ],
      [
        [0, 1000],
      ],
    );
  });

  test('damaged files are refused, never read past the end', () {
    final good = writeMidi(const MidiData(bpm: 120, notes: _notes));
    expect(() => readMidi(Uint8List(0)), throwsA(isA<MidiError>()));
    expect(() => readMidi(Uint8List.fromList(utf8.encode('not a midi file at all'))), throwsA(isA<MidiError>()));
    for (var cut = 1; cut < good.length; cut++) {
      try {
        readMidi(good.sublist(0, cut));
      } catch (err) {
        expect(err, isA<MidiError>(), reason: 'cut at $cut');
      }
    }
    // Any single broken byte: still notes or a MidiError.
    for (var i = 0; i < good.length; i++) {
      final bad = Uint8List.fromList(good)..[i] ^= 0xff;
      try {
        readMidi(bad);
      } catch (err) {
        expect(err, isA<MidiError>(), reason: 'byte $i');
      }
    }
  });

  test('quantize snaps to the grid', () {
    expect(quantize(const [MidiNote(midi: 60, startMs: 130, durMs: 20, velocity: 80)], 120, 4), const [
      MidiNote(midi: 60, startMs: 125, durMs: 125, velocity: 80),
    ]);
  });

  test('saving a file again changes nothing', () {
    final notes = [
      for (var i = 0; i < 300; i++)
        MidiNote(
          midi: 40 + (i % 40),
          startMs: (i * 167 + (i % 7)).toDouble(),
          durMs: (93 + (i % 60)).toDouble(),
          velocity: 80,
        ),
    ];
    for (final bpm in [67.0, 96.0, 120.0, 133.33]) {
      final once = readMidi(writeMidi(MidiData(bpm: bpm, notes: notes)));
      expect(readMidi(writeMidi(once)).notes, once.notes);
    }
  });

  test('sortNotes: by start, then low to high, keeping equal notes in order', () {
    const a = MidiNote(midi: 64, startMs: 100, durMs: 10, velocity: 1);
    const b = MidiNote(midi: 60, startMs: 100, durMs: 20, velocity: 2);
    const c = MidiNote(midi: 60, startMs: 100, durMs: 30, velocity: 3);
    const d = MidiNote(midi: 70, startMs: 0, durMs: 10, velocity: 4);
    expect(sortNotes([a, b, c, d]), [d, b, c, a]);
    expect(sortNotes([a, c, b, d]), [d, c, b, a]);
    expect(lastEnd([a, b, c, d]), 130);
  });
}
