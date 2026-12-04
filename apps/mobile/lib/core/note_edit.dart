// The note editor's state: notes, what is selected, and undo. Pure functions,
// no Flutter. Dart port of apps/web/src/components/notes/edit.ts.
import 'dart:math' as math;

import '../api/tools_models.dart';
import 'js_compat.dart';
import 'midi.dart';

/// A note with an id that stays the same while it is edited.
class EditNote extends MidiNote {
  const EditNote({
    required this.id,
    required super.midi,
    required super.startMs,
    required super.durMs,
    required super.velocity,
  });

  EditNote.of(MidiNote n, this.id) : super(midi: n.midi, startMs: n.startMs, durMs: n.durMs, velocity: n.velocity);

  final int id;

  @override
  EditNote copyWith({int? midi, double? startMs, double? durMs, int? velocity, int? id}) => EditNote(
    id: id ?? this.id,
    midi: midi ?? this.midi,
    startMs: startMs ?? this.startMs,
    durMs: durMs ?? this.durMs,
    velocity: velocity ?? this.velocity,
  );

  /// Without the id, as the server and MIDI files take it.
  MidiNote toNote() => MidiNote(midi: midi, startMs: startMs, durMs: durMs, velocity: velocity);

  @override
  bool operator ==(Object other) => other is EditNote && other.id == id && super == other;

  @override
  int get hashCode => Object.hash(id, super.hashCode);

  @override
  String toString() => 'EditNote#$id($midi @$startMs +$durMs v$velocity)';
}

/// What undo goes back to.
class NoteSnapshot {
  const NoteSnapshot(this.notes, this.bpm);
  final List<EditNote> notes;
  final double bpm;
}

const minNoteMs = 30.0;
const maxMidi = 127;

/// The server takes at most this many.
const maxNotes = 10000;
const _maxStartMs = 1200000;
const _maxDurMs = 600000;
const _undoSteps = 100;
const minBpm = 20.0;
const maxBpm = 400.0;

class EditState {
  const EditState({
    required this.notes,
    required this.bpm,
    required this.selected,
    required this.past,
    required this.future,
    required this.nextId,
    required this.saved,
  });

  final List<EditNote> notes;
  final double bpm;
  final Set<int> selected;
  final List<NoteSnapshot> past;
  final List<NoteSnapshot> future;
  final int nextId;

  /// The notes as they were last saved (or opened).
  final NoteSnapshot saved;

  EditState copyWith({
    List<EditNote>? notes,
    double? bpm,
    Set<int>? selected,
    List<NoteSnapshot>? past,
    List<NoteSnapshot>? future,
    int? nextId,
    NoteSnapshot? saved,
  }) => EditState(
    notes: notes ?? this.notes,
    bpm: bpm ?? this.bpm,
    selected: selected ?? this.selected,
    past: past ?? this.past,
    future: future ?? this.future,
    nextId: nextId ?? this.nextId,
    saved: saved ?? this.saved,
  );

  /// Changed since it was saved or opened. Undoing back to that point makes it clean again.
  bool get isDirty => !identical(notes, saved.notes) || bpm != saved.bpm;
  bool get canUndo => past.isNotEmpty;
  bool get canRedo => future.isNotEmpty;

  /// The selected notes, in their order.
  List<EditNote> get chosen => [
    for (final n in notes)
      if (selected.contains(n.id)) n,
  ];

  NoteSnapshot get snapshot => NoteSnapshot(notes, bpm);

  /// What is saved and written to a file: sorted, without ids.
  MidiData toData() => MidiData(bpm: bpm, notes: [for (final n in sortNotes(notes)) n.toNote()]);
}

EditState openState(MidiData data) {
  final sorted = sortNotes(data.notes);
  final notes = [for (var i = 0; i < sorted.length; i++) EditNote.of(sorted[i], i + 1)];
  final now = NoteSnapshot(notes, data.bpm);
  return EditState(
    notes: notes,
    bpm: data.bpm,
    selected: const {},
    past: const [],
    future: const [],
    nextId: notes.length + 1,
    saved: now,
  );
}

enum SelectMode { only, toggle, add }

/// Something done to the notes. See [reduce].
sealed class EditAction {
  const EditAction();
}

class OpenNotes extends EditAction {
  const OpenNotes(this.data);
  final MidiData data;
}

/// The notes were saved as they are in [snapshot].
class MarkSaved extends EditAction {
  const MarkSaved(this.snapshot);
  final NoteSnapshot snapshot;
}

class SelectNotes extends EditAction {
  const SelectNotes(this.ids, {this.mode = SelectMode.only});
  final Iterable<int> ids;
  final SelectMode mode;
}

class SelectAll extends EditAction {
  const SelectAll();
}

class AddNote extends EditAction {
  const AddNote(this.note);
  final MidiNote note;
}

/// Copies of [notes], the first one starting at [atMs].
class PasteNotes extends EditAction {
  const PasteNotes(this.notes, this.atMs);
  final List<MidiNote> notes;
  final double atMs;
}

/// The notes [ids], or the selected ones.
class RemoveNotes extends EditAction {
  const RemoveNotes([this.ids]);
  final Iterable<int>? ids;
}

class MoveNotes extends EditAction {
  const MoveNotes({this.dMs = 0, this.dMidi = 0});
  final double dMs;
  final int dMidi;
}

class ResizeNotes extends EditAction {
  const ResizeNotes(this.dMs);
  final double dMs;
}

class SetVelocity extends EditAction {
  const SetVelocity(this.value);
  final int value;
}

class SetBpm extends EditAction {
  const SetBpm(this.value);
  final double value;
}

/// Onto a grid of [division] steps a beat: the selected notes, or all of them.
class QuantizeNotes extends EditAction {
  const QuantizeNotes(this.division);
  final int division;
}

class Undo extends EditAction {
  const Undo();
}

class Redo extends EditAction {
  const Redo();
}

T _clamp<T extends num>(T v, T lo, T hi) => v < lo ? lo : (v > hi ? hi : v);

T tidyNote<T extends MidiNote>(T n) =>
    n.copyWith(
          midi: _clamp(n.midi, 0, maxMidi),
          startMs: _clamp(jsRound(n.startMs), 0, _maxStartMs).toDouble(),
          durMs: _clamp(jsRound(n.durMs), minNoteMs.toInt(), _maxDurMs).toDouble(),
          velocity: _clamp(n.velocity, 1, 127),
        )
        as T;

/// A move of the chosen notes that keeps every one of them on the keyboard and after the start.
({double dMs, int dMidi}) limitMove(Iterable<MidiNote> chosen, double dMs, int dMidi) {
  if (chosen.isEmpty) return (dMs: 0, dMidi: 0);
  var first = double.infinity;
  var last = 0.0;
  var low = maxMidi;
  var high = 0;
  for (final n in chosen) {
    first = math.min(first, n.startMs);
    last = math.max(last, n.startMs);
    low = math.min(low, n.midi);
    high = math.max(high, n.midi);
  }
  return (dMs: _clamp(dMs, -first, _maxStartMs - last), dMidi: _clamp(dMidi, -low, maxMidi - high));
}

/// A change that can be undone.
EditState _change(EditState s, {List<EditNote>? notes, double? bpm, Set<int>? selected, int? nextId}) {
  final past = [...s.past.skip(math.max(0, s.past.length - (_undoSteps - 1))), s.snapshot];
  return s.copyWith(notes: notes, bpm: bpm, selected: selected, nextId: nextId, past: past, future: const []);
}

EditState _edit(EditState s, EditNote Function(EditNote n) fn) => s.selected.isEmpty
    ? s
    : _change(s, notes: [for (final n in s.notes) s.selected.contains(n.id) ? tidyNote(fn(n)) : n]);

Set<int> _keepExisting(Set<int> selected, List<EditNote> notes) => {
  for (final n in notes)
    if (selected.contains(n.id)) n.id,
};

EditState reduce(EditState s, EditAction a) {
  switch (a) {
    case OpenNotes(:final data):
      return openState(data);
    case MarkSaved(:final snapshot):
      return s.copyWith(saved: snapshot);
    case SelectNotes(:final ids, :final mode):
      final next = mode == SelectMode.only ? <int>{} : {...s.selected};
      for (final id in ids) {
        if (mode == SelectMode.toggle && next.contains(id)) {
          next.remove(id);
        } else {
          next.add(id);
        }
      }
      return s.copyWith(selected: next);
    case SelectAll():
      return s.copyWith(selected: {for (final n in s.notes) n.id});
    case AddNote(:final note):
      if (s.notes.length >= maxNotes) return s;
      return _change(
        s,
        notes: [...s.notes, EditNote.of(tidyNote(note), s.nextId)],
        selected: {s.nextId},
        nextId: s.nextId + 1,
      );
    case PasteNotes(:final notes, :final atMs):
      final room = notes.take(math.max(0, maxNotes - s.notes.length)).toList();
      if (room.isEmpty) return s;
      final first = room.map((n) => n.startMs).reduce(math.min);
      final made = [
        for (var i = 0; i < room.length; i++)
          EditNote.of(tidyNote(room[i].copyWith(startMs: room[i].startMs - first + atMs)), s.nextId + i),
      ];
      return _change(
        s,
        notes: [...s.notes, ...made],
        selected: {for (final n in made) n.id},
        nextId: s.nextId + made.length,
      );
    case RemoveNotes(:final ids):
      final gone = ids == null ? s.selected : ids.toSet();
      if (!s.notes.any((n) => gone.contains(n.id))) return s;
      final notes = [
        for (final n in s.notes)
          if (!gone.contains(n.id)) n,
      ];
      return _change(s, notes: notes, selected: _keepExisting(s.selected, notes));
    case MoveNotes():
      final d = limitMove(s.chosen, a.dMs, a.dMidi);
      return d.dMs != 0 || d.dMidi != 0
          ? _edit(s, (n) => n.copyWith(startMs: n.startMs + d.dMs, midi: n.midi + d.dMidi))
          : s;
    case ResizeNotes(:final dMs):
      return dMs != 0 ? _edit(s, (n) => n.copyWith(durMs: n.durMs + dMs)) : s;
    case SetVelocity(:final value):
      return _edit(s, (n) => n.copyWith(velocity: value));
    case SetBpm(:final value):
      if (value.isNaN) return s;
      final bpm = _clamp(value, minBpm, maxBpm);
      return bpm != s.bpm ? _change(s, bpm: bpm) : s;
    case QuantizeNotes(:final division):
      final chosen = s.selected.isNotEmpty ? s.selected : {for (final n in s.notes) n.id};
      final moved = {for (final n in quantize(s.notes.where((n) => chosen.contains(n.id)), s.bpm, division)) n.id: n};
      final notes = [
        for (final n in s.notes)
          if (moved[n.id] case final m?) tidyNote(n.copyWith(startMs: m.startMs, durMs: m.durMs)) else n,
      ];
      var changed = false;
      for (var i = 0; i < notes.length; i++) {
        if (notes[i].startMs != s.notes[i].startMs || notes[i].durMs != s.notes[i].durMs) changed = true;
      }
      return changed ? _change(s, notes: notes) : s;
    case Undo():
      if (s.past.isEmpty) return s;
      final before = s.past.last;
      return s.copyWith(
        notes: before.notes,
        bpm: before.bpm,
        past: s.past.sublist(0, s.past.length - 1),
        future: [s.snapshot, ...s.future],
        selected: _keepExisting(s.selected, before.notes),
      );
    case Redo():
      if (s.future.isEmpty) return s;
      final after = s.future.first;
      return s.copyWith(
        notes: after.notes,
        bpm: after.bpm,
        past: [...s.past, s.snapshot],
        future: s.future.sublist(1),
        selected: _keepExisting(s.selected, after.notes),
      );
  }
}
