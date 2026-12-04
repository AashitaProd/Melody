import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/api/tools_models.dart';
import 'package:songmate/core/note_edit.dart';

const _data = MidiData(
  bpm: 120,
  notes: [
    MidiNote(midi: 64, startMs: 500, durMs: 250, velocity: 90),
    MidiNote(midi: 60, startMs: 0, durMs: 500, velocity: 80),
    MidiNote(midi: 67, startMs: 1000, durMs: 500, velocity: 100),
  ],
);

EditState _run(EditState s, List<EditAction> actions) => actions.fold(s, reduce);

void main() {
  test('opening sorts the notes and gives them ids; nothing is selected or changed', () {
    final s = openState(_data);
    expect([for (final n in s.notes) n.midi], [60, 64, 67]);
    expect([for (final n in s.notes) n.id], [1, 2, 3]);
    expect(s.nextId, 4);
    expect(s.selected, isEmpty);
    expect(s.isDirty, isFalse);
    expect(s.canUndo, isFalse);
  });

  test('select: only, toggle, add, all', () {
    var s = openState(_data);
    s = reduce(s, const SelectNotes([1, 2]));
    expect(s.selected, {1, 2});
    s = reduce(s, const SelectNotes([2, 3], mode: SelectMode.toggle));
    expect(s.selected, {1, 3});
    s = reduce(s, const SelectNotes([2], mode: SelectMode.add));
    expect(s.selected, {1, 2, 3});
    s = reduce(s, const SelectNotes([]));
    expect(s.selected, isEmpty);
    s = reduce(s, const SelectAll());
    expect(s.selected, {1, 2, 3});
    // Selecting is not an edit.
    expect(s.isDirty, isFalse);
    expect(s.canUndo, isFalse);
  });

  test('add tidies the note, selects it and can be undone and redone', () {
    var s = openState(_data);
    s = reduce(s, const AddNote(MidiNote(midi: 200, startMs: -40.4, durMs: 3, velocity: 0)));
    final added = s.notes.last;
    expect(added.id, 4);
    expect(added.midi, 127);
    expect(added.startMs, 0);
    expect(added.durMs, minNoteMs);
    expect(added.velocity, 1);
    expect(s.selected, {4});
    expect(s.isDirty, isTrue);

    s = reduce(s, const Undo());
    expect(s.notes.length, 3);
    expect(s.selected, isEmpty);
    expect(s.isDirty, isFalse, reason: 'undo back to the opened notes is clean again');
    expect(s.canRedo, isTrue);

    s = reduce(s, const Redo());
    expect(s.notes.length, 4);
    expect(s.isDirty, isTrue);
    expect(s.canRedo, isFalse);
  });

  test('a new edit drops what could be redone', () {
    var s = _run(openState(_data), const [AddNote(MidiNote(midi: 50, startMs: 0, durMs: 100, velocity: 90)), Undo()]);
    expect(s.canRedo, isTrue);
    s = reduce(s, const SelectNotes([1]));
    s = reduce(s, const MoveNotes(dMidi: 1));
    expect(s.canRedo, isFalse);
  });

  test('move keeps every chosen note on the keyboard and after the start', () {
    var s = _run(openState(_data), const [
      SelectNotes([1, 3]),
    ]);
    s = reduce(s, const MoveNotes(dMs: -5000, dMidi: 100));
    // Note 1 starts at 0, note 3 is 67: it can only go 60 up.
    final byId = {for (final n in s.notes) n.id: n};
    expect(byId[1]!.startMs, 0);
    expect(byId[3]!.startMs, 1000);
    expect(byId[1]!.midi, 120);
    expect(byId[3]!.midi, 127);
    expect(byId[2]!.midi, 64, reason: 'not selected');
    expect(limitMove(const [], 10, 1), (dMs: 0.0, dMidi: 0));
  });

  test('a move that goes nowhere is no edit', () {
    final s = _run(openState(_data), const [
      SelectNotes([1]),
      MoveNotes(dMs: -100),
    ]);
    expect(s.canUndo, isFalse);
    // Nothing selected: nothing moves.
    expect(_run(openState(_data), const [MoveNotes(dMidi: 2)]).canUndo, isFalse);
  });

  test('resize never makes a note shorter than the minimum', () {
    var s = _run(openState(_data), const [
      SelectNotes([2]),
    ]);
    s = reduce(s, const ResizeNotes(-10000));
    expect(s.notes.firstWhere((n) => n.id == 2).durMs, minNoteMs);
    s = reduce(s, const ResizeNotes(470));
    expect(s.notes.firstWhere((n) => n.id == 2).durMs, 500);
  });

  test('velocity of the selected notes, clamped', () {
    var s = _run(openState(_data), const [
      SelectNotes([1, 2]),
      SetVelocity(300),
    ]);
    expect([for (final n in s.notes) n.velocity], [127, 127, 100]);
    s = reduce(s, const SetVelocity(40));
    expect([for (final n in s.notes) n.velocity], [40, 40, 100]);
  });

  test('remove the selection or given notes; the selection keeps what is left', () {
    var s = _run(openState(_data), const [
      SelectNotes([1, 2]),
    ]);
    s = reduce(s, const RemoveNotes([2]));
    expect([for (final n in s.notes) n.id], [1, 3]);
    expect(s.selected, {1});
    s = reduce(s, const RemoveNotes());
    expect([for (final n in s.notes) n.id], [3]);
    expect(s.selected, isEmpty);
    // Removing what isn't there is no edit.
    final before = s.past.length;
    s = reduce(s, const RemoveNotes([42]));
    expect(s.past.length, before);
    s = reduce(s, const Undo());
    expect([for (final n in s.notes) n.id], [1, 3]);
  });

  test('paste puts copies at a time with new ids, and selects them', () {
    var s = openState(_data);
    s = reduce(s, PasteNotes([s.notes[1], s.notes[2]], 4000));
    expect(s.notes.length, 5);
    final made = s.notes.sublist(3);
    expect([for (final n in made) n.id], [4, 5]);
    expect([for (final n in made) n.startMs], [4000, 4500]);
    expect([for (final n in made) n.midi], [64, 67]);
    expect(s.selected, {4, 5});
    expect(s.nextId, 6);
  });

  test('tempo is clamped; an unchanged or broken tempo is no edit', () {
    var s = reduce(openState(_data), const SetBpm(1000));
    expect(s.bpm, maxBpm);
    expect(s.isDirty, isTrue);
    s = reduce(s, const SetBpm(400));
    expect(s.past.length, 1);
    s = reduce(s, const SetBpm(double.nan));
    expect(s.past.length, 1);
    s = reduce(s, const Undo());
    expect(s.bpm, 120);
    expect(s.isDirty, isFalse);
  });

  test('quantize lines up the selection, or every note', () {
    const data = MidiData(
      bpm: 120,
      notes: [
        MidiNote(midi: 60, startMs: 130, durMs: 20, velocity: 80),
        MidiNote(midi: 62, startMs: 260, durMs: 240, velocity: 80),
      ],
    );
    var s = _run(openState(data), const [
      SelectNotes([1]),
      QuantizeNotes(4),
    ]);
    expect(
      [
        for (final n in s.notes) [n.startMs, n.durMs],
      ],
      [
        [125, 125],
        [260, 240],
      ],
    );
    s = _run(s, const [SelectNotes([]), QuantizeNotes(4)]);
    expect(
      [
        for (final n in s.notes) [n.startMs, n.durMs],
      ],
      [
        [125, 125],
        [250, 250],
      ],
    );
    // Already on the grid: no edit.
    final steps = s.past.length;
    expect(reduce(s, const QuantizeNotes(4)).past.length, steps);
  });

  test('saved marks the current notes clean; toData is sorted and without ids', () {
    var s = _run(openState(_data), const [
      SelectNotes([3]),
      MoveNotes(dMs: -1000, dMidi: -10),
    ]);
    expect(s.isDirty, isTrue);
    s = reduce(s, MarkSaved(s.snapshot));
    expect(s.isDirty, isFalse);
    final data = s.toData();
    expect(data.bpm, 120);
    expect(data.notes.first, isNot(isA<EditNote>()));
    expect(
      [
        for (final n in data.notes) [n.startMs, n.midi],
      ],
      [
        [0, 57],
        [0, 60],
        [500, 64],
      ],
    );
    // Undo after saving makes it differ from what is saved.
    expect(reduce(s, const Undo()).isDirty, isTrue);
  });

  test('undo keeps at most 100 steps', () {
    var s = _run(openState(_data), const [
      SelectNotes([1]),
    ]);
    for (var i = 0; i < 120; i++) {
      s = reduce(s, MoveNotes(dMidi: i.isEven ? 1 : -1));
    }
    expect(s.past.length, 100);
  });

  test('no more notes than the server takes', () {
    final full = openState(
      MidiData(
        bpm: 120,
        notes: [for (var i = 0; i < maxNotes; i++) MidiNote(midi: 60, startMs: i * 10.0, durMs: 40, velocity: 80)],
      ),
    );
    final s = reduce(full, const AddNote(MidiNote(midi: 60, startMs: 0, durMs: 100, velocity: 80)));
    expect(identical(s, full), isTrue);
    expect(identical(reduce(full, PasteNotes([full.notes.first], 0)), full), isTrue);
  });
}
