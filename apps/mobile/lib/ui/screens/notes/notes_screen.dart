// The note editor for a "Turn into notes" result (port of
// apps/web/src/components/screens/NotesScreen.tsx and notes/NoteEditor.tsx):
// edit the notes on a piano roll, listen to them, save them back to the run
// and share them as a .mid file.
import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../../api/api_client.dart';
import '../../../audio/note_player.dart';
import '../../../core/midi.dart';
import '../../../core/note_edit.dart';
import '../../../state/app_store.dart';
import '../../../state/tools_controller.dart';
import '../../theme.dart';
import '../../widgets/common.dart';
import 'notes_controls.dart';
import 'piano_roll.dart';

/// Grid steps per beat.
const _divisions = [(1, '1/4'), (2, '1/8'), (4, '1/16'), (8, '1/32')];
const _maxFileBytes = 5 * 1024 * 1024;

class NotesScreen extends StatefulWidget {
  const NotesScreen({super.key, required this.runId, required this.output, this.title});

  final String runId;

  /// The run's MIDI output, usually "midi".
  final String output;

  /// Shown until the run is loaded (and instead of its name).
  final String? title;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  ApiClient? _api;
  ToolRun? _run;
  EditState? _s;
  bool _loading = true;
  Object? _loadError;

  NoteTool _tool = NoteTool.select;
  int _division = 4;
  bool _snap = true;
  final _view = RollController();
  int _opened = 0;

  final _pos = ValueNotifier<double>(0);
  NotePlayer? _player;
  bool _playing = false;
  late final Ticker _ticker;
  Timer? _replay;

  bool _saving = false;
  Object? _saveError;

  /// "Saved" shows until the next edit.
  bool _justSaved = false;
  final _shareKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_api != null) return;
    _api = AppScope.read(context).api;
    _load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _playing) _stop();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _replay?.cancel();
    _ticker.dispose();
    unawaited(_player?.dispose());
    _view.dispose();
    _pos.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ loading

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final api = _api!;
      // Opening it again starts from what is saved.
      final got = await Future.wait<Object>([
        api.getToolRun(widget.runId),
        api.getToolNotes(widget.runId, widget.output),
      ]);
      if (!mounted) return;
      setState(() {
        _run = got[0] as ToolRun;
        _s = openState(got[1] as MidiData);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e;
          _loading = false;
        });
      }
    }
  }

  String get _title => widget.title ?? _run?.source.name ?? 'My recording';

  /// The shared file's name, without the extension.
  String get _fileName {
    String? label;
    for (final o in _run?.outputs ?? const <ToolOutput>[]) {
      if (o.id == widget.output) label = o.label;
    }
    final name = '${_run?.source.name ?? 'Melody'} - ${label ?? 'Notes'}';
    return name.replaceAll(RegExp(r'[\\/:*?"<>|\n\r]+'), '-').trim();
  }

  // ------------------------------------------------------------ editing

  void _act(EditAction a) {
    final before = _s;
    if (before == null) return;
    final next = reduce(before, a);
    if (identical(next, before)) return;
    setState(() {
      _s = next;
      if (!identical(next.notes, before.notes) || next.bpm != before.bpm) {
        _justSaved = false;
        _saveError = null;
      }
    });
    // While playing, the edit is heard: start again from here with the new notes.
    if (_playing && !identical(next.notes, before.notes)) {
      _replay?.cancel();
      _replay = Timer(const Duration(milliseconds: 250), () {
        if (mounted && _playing) _play();
      });
    }
  }

  void _hear(int midi, int velocity) {
    // While playing, the edit itself is heard.
    if (_playing) return;
    unawaited((_player ??= NotePlayer()).hear(midi, velocity: velocity).catchError((Object _) {}));
  }

  double get _stepMs => 60000 / _s!.bpm / _division;

  // ------------------------------------------------------------ playback

  void _onTick(Duration _) {
    final p = _player;
    if (p == null || !p.playing) return;
    _pos.value = p.positionMs;
    _view.follow(_pos.value);
  }

  Future<void> _play() async {
    final s = _s;
    if (s == null || s.notes.isEmpty) return;
    final player = _player ??= NotePlayer();
    final until = lastEnd(s.notes) + 400;
    if (_pos.value >= until - 100) _pos.value = 0;
    setState(() => _playing = true);
    if (!_ticker.isActive) _ticker.start();
    try {
      await player.play(
        notes: s.notes,
        fromMs: _pos.value,
        endMs: until,
        onEnd: () {
          if (!mounted) return;
          _ticker.stop();
          setState(() => _playing = false);
          _pos.value = 0;
        },
      );
    } catch (_) {
      if (!mounted) return;
      _ticker.stop();
      setState(() => _playing = false);
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text("Sound can't be played on this device right now.")));
    }
  }

  void _stop() {
    _replay?.cancel();
    final p = _player;
    if (p != null && p.playing) {
      p.stop();
      _pos.value = p.positionMs;
    }
    if (_ticker.isActive) _ticker.stop();
    if (mounted) setState(() => _playing = false);
  }

  void _seek(double ms) {
    _pos.value = ms;
    if (_playing) _play();
  }

  // ------------------------------------------------------------ saving

  /// `PUT …/notes`. True when saved.
  Future<bool> _save() async {
    final s = _s;
    if (s == null || _saving) return false;
    if (s.notes.isEmpty) {
      setState(() => _saveError = const ApiException(code: 'empty', message: 'Keep at least one note.'));
      showError(context, _saveError!);
      return false;
    }
    final saving = s.snapshot;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final run = await _api!.saveToolNotes(widget.runId, widget.output, s.toData());
      if (!mounted) return true;
      // The Tools list and run page read the run from the controller.
      ToolsController.of(AppScope.read(context)).upsert(run);
      setState(() {
        _run = run;
        _s = reduce(_s!, MarkSaved(saving));
        _saving = false;
        _justSaved = true;
      });
      HapticFeedback.lightImpact();
      return true;
    } catch (e) {
      if (!mounted) return false;
      setState(() {
        _saving = false;
        _saveError = e;
      });
      showError(context, e);
      return false;
    }
  }

  // ------------------------------------------------------------ files

  Future<void> _share() async {
    final s = _s;
    if (s == null || s.notes.isEmpty) return;
    final name = '$_fileName.mid';
    final bytes = writeMidi(s.toData());
    final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box != null && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'audio/midi', name: name)],
          fileNameOverrides: [name],
          title: name,
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(const SnackBar(content: Text("The MIDI file couldn't be shared.")));
    }
  }

  /// Replaces the notes with a .mid file's. Nothing is uploaded until saved.
  Future<void> _openFile() async {
    void tell(String text) => ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['mid', 'midi']);
      if (f == null || !mounted) return;
      final size = await f.length();
      if (size != null && size > _maxFileBytes) throw const MidiError('This file is too big to be a MIDI file.');
      final data = readMidi(await f.readAsBytes());
      if (data.notes.isEmpty) throw const MidiError('There are no notes in this file.');
      if (!mounted) return;
      if (_s!.isDirty && !await _confirmReplace()) return;
      if (!mounted) return;
      _stop();
      _pos.value = 0;
      final notes = data.notes.take(maxNotes).toList();
      final saved = _s!.saved;
      setState(() {
        // Still to be saved: it differs from what the run has.
        _s = openState(MidiData(bpm: data.bpm.clamp(minBpm, maxBpm), notes: notes)).copyWith(saved: saved);
        _opened++;
        _justSaved = false;
        _saveError = null;
      });
      _view.reset();
      if (notes.length < data.notes.length) tell('Only the first $maxNotes notes were opened.');
    } on MidiError catch (e) {
      if (mounted) tell(e.message);
    } catch (_) {
      if (mounted) tell("This file couldn't be read.");
    }
  }

  Future<bool> _confirmReplace() async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Open this file?'),
          content: const Text('Your unsaved changes will be lost.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Open')),
          ],
        ),
      ) ==
      true;

  // ------------------------------------------------------------ leaving

  Future<void> _confirmLeave() async {
    _stop();
    final c = context.colors;
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('Your changes to these notes will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Keep editing')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'leave'),
            style: TextButton.styleFrom(foregroundColor: c.danger),
            child: const Text('Leave'),
          ),
          if (_s?.notes.isNotEmpty ?? false)
            TextButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Save')),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == 'leave' || (choice == 'save' && await _save() && mounted)) Navigator.of(context).pop();
  }

  // ------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = _s;
    if (s == null) {
      final e = _loadError;
      return Scaffold(
        backgroundColor: c.bg,
        appBar: AppBar(
          backgroundColor: c.bg,
          surfaceTintColor: Colors.transparent,
          title: Text(widget.title ?? 'Notes', style: context.text.titleMedium),
        ),
        body: e == null || _loading
            ? const LoadingView(label: 'Opening the notes…')
            : e is ApiException && e.isNotFound
            ? Center(
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'Notes not found',
                  message: 'They may have been deleted, or they belong to another account.',
                  action: GhostButton(label: 'Back', expand: false, onPressed: () => Navigator.maybePop(context)),
                ),
              )
            : ErrorView(error: e, onRetry: _load, title: "Couldn't load the notes"),
      );
    }

    return PopScope(
      canPop: !s.isDirty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          _stop();
        } else {
          _confirmLeave();
        }
      },
      child: Scaffold(
        backgroundColor: c.bg,
        appBar: AppBar(
          backgroundColor: c.bg,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_title, style: context.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('Note editor', style: context.text.bodySmall?.copyWith(color: c.textMuted)),
            ],
          ),
          actions: [
            _saveStatus(s),
            IconButton(
              key: _shareKey,
              tooltip: 'Share MIDI file',
              onPressed: s.notes.isEmpty ? null : _share,
              icon: const Icon(Icons.ios_share_rounded, size: 21),
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              icon: const Icon(Icons.more_horiz_rounded),
              onSelected: (v) => switch (v) {
                'open' => _openFile(),
                'all' => _act(const SelectAll()),
                _ => null,
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'open',
                  child: ListTile(
                    leading: Icon(Icons.folder_open_rounded),
                    title: Text('Open MIDI file'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: 'all',
                  enabled: s.notes.isNotEmpty,
                  child: const ListTile(
                    leading: Icon(Icons.select_all_rounded),
                    title: Text('Select all'),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ),
        body: Column(
          children: [
            _toolbar(s),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.sm, AppSpacing.lg, 0),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: Border.all(color: c.border),
                    borderRadius: BorderRadius.circular(UiRadius.card),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(UiRadius.card),
                    child: PianoRoll(
                      key: ValueKey(_opened),
                      state: s,
                      controller: _view,
                      position: _pos,
                      tool: _tool,
                      division: _division,
                      snap: _snap,
                      onAction: _act,
                      onHear: _hear,
                      onSeek: _seek,
                    ),
                  ),
                ),
              ),
            ),
            _bottomBar(s),
          ],
        ),
      ),
    );
  }

  Widget _saveStatus(EditState s) {
    final c = context.colors;
    final faint = context.text.bodySmall?.copyWith(color: c.textFaint);
    Widget child;
    if (_saving) {
      child = Row(
        key: const ValueKey('saving'),
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.5, color: c.textFaint)),
          const SizedBox(width: 6),
          Text('Saving…', style: faint),
        ],
      );
    } else if (s.isDirty) {
      final failed = _saveError != null;
      child = TextButton.icon(
        key: ValueKey(failed ? 'retry' : 'save'),
        onPressed: s.notes.isEmpty ? null : _save,
        style: TextButton.styleFrom(
          foregroundColor: failed ? c.danger : c.accent,
          visualDensity: VisualDensity.compact,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        ),
        icon: Icon(failed ? Icons.warning_amber_rounded : Icons.save_outlined, size: 17),
        label: Text(failed ? 'Not saved · Retry' : 'Save'),
      );
    } else if (_justSaved) {
      child = Row(
        key: const ValueKey('saved'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: 14, color: c.textFaint),
          const SizedBox(width: 4),
          Text('Saved', style: faint),
        ],
      );
    } else {
      child = const SizedBox.shrink(key: ValueKey('clean'));
    }
    return Center(
      child: AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: child),
    );
  }

  Widget _toolbar(EditState s) {
    final division = _divisions.firstWhere((d) => d.$1 == _division);
    final chosen = s.selected.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.lg, 0),
      child: Column(
        children: [
          Row(
            children: [
              PlayButton(
                playing: _playing,
                position: _pos,
                onPressed: s.notes.isEmpty ? null : () => _playing ? _stop() : _play(),
              ),
              const SizedBox(width: AppSpacing.sm),
              EditorIconButton(
                icon: Icons.undo_rounded,
                label: 'Undo',
                onPressed: s.canUndo ? () => _act(const Undo()) : null,
              ),
              EditorIconButton(
                icon: Icons.redo_rounded,
                label: 'Redo',
                onPressed: s.canRedo ? () => _act(const Redo()) : null,
              ),
              const Spacer(),
              ListenableBuilder(
                listenable: _view,
                builder: (context, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    EditorIconButton(
                      icon: Icons.zoom_out_rounded,
                      label: 'Zoom out',
                      onPressed: _view.canZoomOut ? _view.zoomOut : null,
                    ),
                    EditorIconButton(
                      icon: Icons.zoom_in_rounded,
                      label: 'Zoom in',
                      onPressed: _view.canZoomIn ? _view.zoomIn : null,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          SegmentedControl<NoteTool>(
            segments: const [
              Segment(NoteTool.select, 'Select', icon: Icons.touch_app_outlined),
              Segment(NoteTool.draw, 'Draw', icon: Icons.edit_outlined),
              Segment(NoteTool.erase, 'Erase', icon: Icons.auto_fix_normal_outlined),
            ],
            selected: _tool,
            onChanged: (t) => setState(() => _tool = t),
          ),
          const SizedBox(height: AppSpacing.sm),
          SizedBox(
            height: 36,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                EditorChip(
                  icon: Icons.speed_rounded,
                  label: '${formatBpm(s.bpm)} bpm',
                  tooltip: 'Tempo',
                  onTap: () async {
                    final v = await askTempo(context, s.bpm);
                    if (v != null) _act(SetBpm(v));
                  },
                ),
                const SizedBox(width: AppSpacing.sm),
                PopupMenuButton<int>(
                  tooltip: 'Grid',
                  initialValue: _division,
                  onSelected: (v) => setState(() => _division = v),
                  itemBuilder: (_) => [
                    for (final d in _divisions) PopupMenuItem(value: d.$1, child: Text('Grid ${d.$2}')),
                  ],
                  child: IgnorePointer(
                    child: EditorChip(
                      icon: Icons.grid_4x4_rounded,
                      label: division.$2,
                      trailing: Icons.expand_more_rounded,
                      onTap: () {},
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                EditorChip(
                  icon: Icons.straighten_rounded,
                  label: 'Snap',
                  on: _snap,
                  tooltip: 'Stick to the grid',
                  onTap: () => setState(() => _snap = !_snap),
                ),
                const SizedBox(width: AppSpacing.sm),
                EditorChip(
                  icon: Icons.align_horizontal_left_rounded,
                  label: chosen ? 'Line up selected' : 'Line up all',
                  onTap: s.notes.isEmpty ? null : () => _act(QuantizeNotes(_division)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(EditState s) {
    final c = context.colors;
    final chosen = s.chosen;
    final muted = context.text.bodySmall?.copyWith(color: c.textMuted);
    Widget content;
    if (chosen.isEmpty) {
      final hint = s.notes.isEmpty
          ? 'No notes yet. Choose Draw and tap the grid to add some.'
          : switch (_tool) {
              NoteTool.select =>
                'Tap a note to select it, drag it to move, drag its end to change the length. '
                    'Double-tap to add a note. Hold to select several.',
              NoteTool.draw => 'Tap the grid to add a note. Drag a note to move it.',
              NoteTool.erase => 'Tap or swipe over notes to delete them. Scroll with two fingers.',
            };
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: c.textFaint),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(hint, style: muted)),
          ],
        ),
      );
    } else {
      final loudness = (chosen.fold<int>(0, (sum, n) => sum + n.velocity) / chosen.length).round();
      final step = _stepMs;
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${chosen.length} selected',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              EditorIconButton(
                icon: Icons.arrow_upward_rounded,
                label: 'Higher',
                onPressed: () => _act(const MoveNotes(dMidi: 1)),
              ),
              EditorIconButton(
                icon: Icons.arrow_downward_rounded,
                label: 'Lower',
                onPressed: () => _act(const MoveNotes(dMidi: -1)),
              ),
              EditorIconButton(
                icon: Icons.arrow_back_rounded,
                label: 'Earlier',
                onPressed: () => _act(MoveNotes(dMs: -step)),
              ),
              EditorIconButton(
                icon: Icons.arrow_forward_rounded,
                label: 'Later',
                onPressed: () => _act(MoveNotes(dMs: step)),
              ),
              EditorIconButton(
                icon: Icons.copy_rounded,
                label: 'Duplicate',
                onPressed: () {
                  final at = lastEnd(chosen);
                  _act(PasteNotes(chosen, _snap ? (at / _stepMs).ceil() * _stepMs : at));
                },
              ),
              EditorIconButton(
                icon: Icons.delete_outline_rounded,
                label: 'Delete',
                color: c.danger,
                onPressed: () {
                  HapticFeedback.mediumImpact();
                  _act(const RemoveNotes());
                },
              ),
            ],
          ),
          LoudnessSlider(key: ValueKey(s.selected.join(',')), value: loudness, onChanged: (v) => _act(SetVelocity(v))),
        ],
      );
    }
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.xs, AppSpacing.sm, AppSpacing.xs),
        child: AnimatedSize(
          duration: const Duration(milliseconds: 150),
          alignment: Alignment.topCenter,
          child: content,
        ),
      ),
    );
  }
}
