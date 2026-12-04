// A grid of time and pitch with the notes as bars, for fingers (port of
// apps/web/src/components/notes/PianoRoll.tsx). One finger on the empty grid
// scrolls it, two fingers pinch the time axis. A finger on a note drags it;
// near its end it changes the length. Only what is in view is painted.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../api/tools_models.dart';
import '../../../core/core.dart';
import '../../../core/midi.dart';
import '../../../core/note_edit.dart';
import '../../theme.dart';

/// What a finger on the grid does.
enum NoteTool { select, draw, erase }

const _keysW = 46.0;
const _rulerH = 28.0;
const _row = 22.0;

/// How far in from a note's end (and past it) a finger changes its length.
const _fingerGrip = 20.0;
const _gripOutside = 14.0;
const _black = {1, 3, 6, 8, 10};
bool _isBlack(int m) => _black.contains(m % 12);

/// Scroll position and zoom of a [PianoRoll]. The roll tells it its size.
class RollController extends ChangeNotifier {
  static const minPxPerSec = 30.0;
  static const maxPxPerSec = 400.0;
  static const _zooms = [30.0, 50.0, 80.0, 120.0, 180.0, 270.0, 400.0];

  double _x = 0;
  double _y = 0;
  double _px = 120;
  double _viewW = 0;
  double _viewH = 0;
  double _lengthMs = 0;
  double _contentH = 0;

  double get scrollX => _x;
  double get scrollY => _y;

  /// Width of one second.
  double get pxPerSec => _px;
  bool get canZoomIn => _px < maxPxPerSec - 0.5;
  bool get canZoomOut => _px > minPxPerSec + 0.5;

  double get _maxX => math.max(0, _lengthMs / 1000 * _px - _viewW);
  double get _maxY => math.max(0, _contentH - _viewH);

  void _metrics({required double viewW, required double viewH, required double lengthMs, required double contentH}) {
    _viewW = viewW;
    _viewH = viewH;
    _lengthMs = lengthMs;
    _contentH = contentH;
    _x = _x.clamp(0, _maxX);
    _y = _y.clamp(0, _maxY);
  }

  void scrollTo({double? x, double? y}) {
    final nx = (x ?? _x).clamp(0.0, _maxX);
    final ny = (y ?? _y).clamp(0.0, _maxY);
    if (nx == _x && ny == _y) return;
    _x = nx;
    _y = ny;
    notifyListeners();
  }

  /// Zooms the time axis, keeping the moment at [anchor] (px from the left of the grid) in place.
  void zoomTo(double pxPerSec, {double? anchor}) {
    final at = anchor ?? _viewW / 2;
    final ms = (_x + at) / _px * 1000;
    _px = pxPerSec.clamp(minPxPerSec, maxPxPerSec);
    _x = (ms / 1000 * _px - at).clamp(0.0, _maxX);
    notifyListeners();
  }

  void zoomIn() => zoomTo(_zooms.firstWhere((z) => z > _px + 0.5, orElse: () => maxPxPerSec));
  void zoomOut() => zoomTo(_zooms.lastWhere((z) => z < _px - 0.5, orElse: () => minPxPerSec));

  /// A pinch: [ms] stays under [anchor] at the new zoom.
  void _pinch(double pxPerSec, double ms, double anchor, double y) {
    _px = pxPerSec.clamp(minPxPerSec, maxPxPerSec);
    _x = (ms / 1000 * _px - anchor).clamp(0.0, _maxX);
    _y = y.clamp(0.0, _maxY);
    notifyListeners();
  }

  /// Keeps [ms] in view while it plays.
  void follow(double ms) {
    final px = ms / 1000 * _px;
    if (px < _x || px > _x + _viewW - 40) scrollTo(x: math.max(0, px - _viewW * 0.15));
  }

  /// Back to the start; the next layout centres on the notes again.
  void reset() {
    _x = 0;
    _y = 0;
    notifyListeners();
  }
}

class PianoRoll extends StatefulWidget {
  const PianoRoll({
    super.key,
    required this.state,
    required this.controller,
    required this.position,
    required this.tool,
    required this.division,
    required this.snap,
    required this.onAction,
    required this.onHear,
    required this.onSeek,
  });

  final EditState state;
  final RollController controller;

  /// The playhead, in ms.
  final ValueListenable<double> position;
  final NoteTool tool;

  /// Grid steps per beat.
  final int division;
  final bool snap;
  final ValueChanged<EditAction> onAction;
  final void Function(int midi, int velocity) onHear;
  final ValueChanged<double> onSeek;

  @override
  State<PianoRoll> createState() => _PianoRollState();
}

sealed class _Drag {
  const _Drag();
}

class _Pan extends _Drag {
  const _Pan(this.x, this.y);
  final double x;
  final double y;
}

class _Pinch extends _Drag {
  const _Pinch(this.px, this.ms, this.y, this.focalY);
  final double px;
  final double ms;
  final double y;
  final double focalY;
}

class _Move extends _Drag {
  _Move(this.grabbed, this.ids);
  final EditNote grabbed;
  final Set<int> ids;
  double dMs = 0;
  int dMidi = 0;
  late int heard = grabbed.midi;
}

class _Resize extends _Drag {
  _Resize(this.grabbed, this.ids);
  final EditNote grabbed;
  final Set<int> ids;
  double dMs = 0;
}

class _Erase extends _Drag {
  _Erase(this.ids);
  final Set<int> ids;
}

class _Box extends _Drag {
  _Box(this.a) : b = a;
  final Offset a;
  Offset b;
}

class _Hit {
  const _Hit(this.note, this.grip);
  final EditNote note;
  final bool grip;
}

class _PianoRollState extends State<PianoRoll> with SingleTickerProviderStateMixin {
  _Drag? _drag;

  /// Where the first finger went down, until a drag starts from it.
  Offset? _down;

  /// Where the drag being made started.
  Offset _origin = Offset.zero;
  int _pointers = 0;
  ({DateTime at, Offset where})? _lastEmptyTap;
  bool _centred = false;
  late int _low;
  late int _high;
  final _labels = _Labels();

  late final Ticker _fling;
  FrictionSimulation? _flingX;
  FrictionSimulation? _flingY;

  RollController get _c => widget.controller;
  double get _px => _c.pxPerSec;
  double get _step => 60000 / widget.state.bpm / widget.division;

  @override
  void initState() {
    super.initState();
    _fling = createTicker(_onFling);
    _range();
  }

  @override
  void didUpdateWidget(PianoRoll old) {
    super.didUpdateWidget(old);
    final high = _high;
    _range();
    // Rows are counted from the top: keep the notes where they were on the screen.
    if (_high != high) _c._y += (_high - high) * _row;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _labels.clear();
  }

  @override
  void dispose() {
    _fling.dispose();
    super.dispose();
  }

  /// The keys shown: whole octaves around the notes, at least C2..C7.
  void _range() {
    var lo = 36;
    var hi = 96;
    for (final n in widget.state.notes) {
      lo = math.min(lo, n.midi);
      hi = math.max(hi, n.midi);
    }
    _low = math.max(0, ((lo - 3) / 12).floor() * 12);
    _high = math.min(127, ((hi + 4) / 12).ceil() * 12);
  }

  double get _lengthMs => math.max(lastEnd(widget.state.notes), 8000) + 60000 / widget.state.bpm * 16;

  double _x(double ms) => ms / 1000 * _px;
  double _y(int midi) => (_high - midi) * _row;
  double _toMs(double px) => px / _px * 1000;
  double _snapped(double ms) => widget.snap ? (ms / _step).round() * _step : ms;
  int _midiAt(double y) => (_high - (y / _row).floor()).clamp(_low, _high);

  /// From the widget to the grid's own coordinates.
  Offset _content(Offset local) => Offset(local.dx - _keysW + _c.scrollX, local.dy - _rulerH + _c.scrollY);

  /// The note under a finger: the one exactly under it, or else one close by.
  _Hit? _hit(Offset p) {
    final notes = widget.state.notes;
    _Hit? near;
    for (var i = notes.length - 1; i >= 0; i--) {
      final n = notes[i];
      final left = _x(n.startMs);
      final w = math.max(3.0, _x(n.durMs) - 1);
      final right = left + w;
      if (p.dx < left - 6 || p.dx > right + _gripOutside) continue;
      final top = _y(n.midi);
      if (p.dy < top - 5 || p.dy >= top + _row + 5) continue;
      final grip = p.dx > right - math.min(_fingerGrip, w / 3);
      if (p.dy >= top && p.dy < top + _row && p.dx >= left && p.dx <= right) return _Hit(n, grip);
      near ??= _Hit(n, grip || p.dx > right);
    }
    return near;
  }

  Set<int> _idsFor(EditNote n) => widget.state.selected.contains(n.id) ? {...widget.state.selected} : {n.id};

  // ------------------------------------------------------------ gestures

  void _stopFling() {
    if (_fling.isActive) _fling.stop();
  }

  void _onFling(Duration elapsed) {
    final t = elapsed.inMicroseconds / 1e6;
    final fx = _flingX;
    final fy = _flingY;
    if (fx == null || fy == null) return _fling.stop();
    _c.scrollTo(x: fx.x(t), y: fy.x(t));
    if (fx.isDone(t) && fy.isDone(t)) _fling.stop();
  }

  void _onTapUp(TapUpDetails d) {
    final local = d.localPosition;
    if (local.dy < _rulerH) {
      if (local.dx > _keysW) widget.onSeek(math.max(0, _toMs(local.dx - _keysW + _c.scrollX)));
      return;
    }
    final p = _content(local);
    if (local.dx < _keysW) {
      widget.onHear(_midiAt(p.dy), 90);
      return;
    }
    final hit = _hit(p);
    if (hit != null) {
      if (widget.tool == NoteTool.erase) {
        widget.onAction(RemoveNotes([hit.note.id]));
        HapticFeedback.lightImpact();
      } else {
        widget.onAction(SelectNotes([hit.note.id]));
        widget.onHear(hit.note.midi, hit.note.velocity);
      }
      return;
    }
    if (widget.tool == NoteTool.erase) return;
    final now = DateTime.now();
    final last = _lastEmptyTap;
    final second =
        last != null &&
        now.difference(last.at) < const Duration(milliseconds: 350) &&
        (last.where - local).distance < 30;
    _lastEmptyTap = second ? null : (at: now, where: local);
    if (widget.tool == NoteTool.draw || second) {
      _addAt(p);
    } else if (widget.state.selected.isNotEmpty) {
      widget.onAction(const SelectNotes([]));
    }
  }

  void _addAt(Offset p) {
    final midi = _midiAt(p.dy);
    final ms = math.max(0.0, _toMs(p.dx));
    // The step that was pointed at, not the nearest line.
    final startMs = widget.snap ? (ms / _step).floor() * _step : ms;
    widget.onHear(midi, 90);
    HapticFeedback.selectionClick();
    widget.onAction(AddNote(MidiNote(midi: midi, startMs: startMs, durMs: math.max(minNoteMs, _step), velocity: 90)));
  }

  void _onLongPressStart(LongPressStartDetails d) {
    final local = d.localPosition;
    if (local.dx < _keysW || local.dy < _rulerH || widget.tool == NoteTool.erase) return;
    final p = _content(local);
    final hit = _hit(p);
    HapticFeedback.mediumImpact();
    if (hit != null) {
      widget.onAction(SelectNotes([hit.note.id], mode: SelectMode.toggle));
    } else {
      setState(() => _drag = _Box(p));
    }
  }

  void _onLongPressMove(LongPressMoveUpdateDetails d) {
    final drag = _drag;
    if (drag is! _Box) return;
    setState(() => drag.b = _content(d.localPosition));
  }

  void _onLongPressEnd(LongPressEndDetails d) {
    final drag = _drag;
    if (drag is! _Box) return;
    setState(() => _drag = null);
    final r = Rect.fromPoints(drag.a, drag.b);
    if (r.width < 4 && r.height < 4) return;
    final a = _toMs(r.left);
    final b = _toMs(r.right);
    final top = _midiAt(r.top);
    final bottom = _midiAt(r.bottom);
    widget.onAction(
      SelectNotes([
        for (final n in widget.state.notes)
          if (n.startMs < b && n.startMs + n.durMs > a && n.midi >= bottom && n.midi <= top) n.id,
      ]),
    );
  }

  void _onScaleStart(ScaleStartDetails d) {
    _stopFling();
    if (d.pointerCount >= 2) {
      final focal = d.localFocalPoint;
      _down = null;
      _commit();
      _drag = _Pinch(_px, _toMs(focal.dx - _keysW + _c.scrollX), _c.scrollY, focal.dy);
      return;
    }
    // A finger left from a pinch starts from where it is now.
    final local = _down ?? d.localFocalPoint;
    _down = null;
    _origin = local;
    if (local.dx < _keysW || local.dy < _rulerH) {
      _drag = _Pan(_c.scrollX, _c.scrollY);
      return;
    }
    final p = _content(local);
    final hit = _hit(p);
    if (widget.tool == NoteTool.erase) {
      setState(() => _drag = _Erase({?hit?.note.id}));
      return;
    }
    if (hit == null) {
      _drag = _Pan(_c.scrollX, _c.scrollY);
      return;
    }
    final ids = _idsFor(hit.note);
    if (!widget.state.selected.contains(hit.note.id)) widget.onAction(SelectNotes([hit.note.id]));
    if (hit.grip) {
      setState(() => _drag = _Resize(hit.note, ids));
    } else {
      widget.onHear(hit.note.midi, hit.note.velocity);
      setState(() => _drag = _Move(hit.note, ids));
    }
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final drag = _drag;
    final delta = d.localFocalPoint - _origin;
    switch (drag) {
      case _Pinch():
        _c._pinch(
          drag.px * d.horizontalScale,
          drag.ms,
          d.localFocalPoint.dx - _keysW,
          drag.y - (d.localFocalPoint.dy - drag.focalY),
        );
      case _Pan():
        _c.scrollTo(x: drag.x - delta.dx, y: drag.y - delta.dy);
      case _Move():
        final g = drag.grabbed;
        final wanted = _snapped(g.startMs + _toMs(delta.dx)) - g.startMs;
        final chosen = widget.state.notes.where((n) => drag.ids.contains(n.id));
        // A small wobble doesn't pull an off-grid note onto the grid.
        final m = limitMove(chosen, delta.dx.abs() < 4 ? 0 : wanted, (-delta.dy / _row).round());
        final heard = g.midi + m.dMidi;
        if (heard != drag.heard) {
          widget.onHear(heard, g.velocity);
          HapticFeedback.selectionClick();
        }
        setState(() {
          drag
            ..dMs = m.dMs
            ..dMidi = m.dMidi
            ..heard = heard;
        });
      case _Resize():
        final g = drag.grabbed;
        final end = g.startMs + g.durMs;
        final dMs = delta.dx.abs() < 4 ? 0.0 : _snapped(end + _toMs(delta.dx)) - end;
        setState(() => drag.dMs = math.max(dMs, minNoteMs - g.durMs));
      case _Erase():
        final hit = _hit(_content(d.localFocalPoint));
        if (hit != null && drag.ids.add(hit.note.id)) {
          HapticFeedback.selectionClick();
          setState(() {});
        }
      case _Box() || null:
        break;
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    final drag = _drag;
    if (drag is _Pan && d.pointerCount == 0) {
      final v = d.velocity.pixelsPerSecond;
      if (v.distance > 80) {
        _flingX = FrictionSimulation(0.135, _c.scrollX, -v.dx);
        _flingY = FrictionSimulation(0.135, _c.scrollY, -v.dy);
        _fling.start();
      }
    }
    _commit();
  }

  /// Ends a drag: the edit it made becomes one undo step.
  void _commit() {
    final drag = _drag;
    if (drag == null || drag is _Box) return;
    switch (drag) {
      case _Move(:final dMs, :final dMidi) when dMs != 0 || dMidi != 0:
        widget.onAction(MoveNotes(dMs: dMs, dMidi: dMidi));
      case _Resize(:final dMs) when dMs != 0:
        widget.onAction(ResizeNotes(dMs));
      case _Erase(:final ids) when ids.isNotEmpty:
        widget.onAction(RemoveNotes(ids));
      default:
        break;
    }
    setState(() => _drag = null);
  }

  // ------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final s = widget.state;
    return LayoutBuilder(
      builder: (context, box) {
        final rows = _high - _low + 1;
        final gridW = math.max(0.0, box.maxWidth - _keysW);
        final gridH = math.max(0.0, box.maxHeight - _rulerH);
        _c._metrics(viewW: gridW, viewH: gridH, lengthMs: _lengthMs, contentH: rows * _row);
        if (!_centred && gridH > 0) {
          _centred = true;
          // Opens on the notes: a file's first notes may be far from the middle of the keyboard.
          final pitches = [for (final n in s.notes) n.midi]..sort();
          final middle = pitches.isEmpty ? 66 : pitches[pitches.length >> 1];
          final first = s.notes.isEmpty ? 0.0 : s.notes.map((n) => n.startMs).reduce(math.min);
          _c._x = 0;
          _c._metrics(viewW: gridW, viewH: gridH, lengthMs: _lengthMs, contentH: rows * _row);
          _c._y = ((_high - middle) * _row - gridH / 2).clamp(0.0, math.max(0.0, rows * _row - gridH));
          if (_x(first) > gridW * 0.8) _c._x = (_x(first) - 24).clamp(0.0, _c._maxX);
        }
        final drag = _drag;
        final painter = _RollPainter(
          palette: c,
          labels: _labels,
          controller: _c,
          position: widget.position,
          notes: s.notes,
          selected: s.selected,
          bpm: s.bpm,
          division: widget.division,
          low: _low,
          high: _high,
          lengthMs: _lengthMs,
          tool: widget.tool,
          moving: switch (drag) {
            _Move() => (ids: drag.ids, dMs: drag.dMs, dMidi: drag.dMidi, dDur: 0.0),
            _Resize() => (ids: drag.ids, dMs: 0.0, dMidi: 0, dDur: drag.dMs),
            _ => null,
          },
          erasing: drag is _Erase ? drag.ids : const {},
          box: drag is _Box ? Rect.fromPoints(drag.a, drag.b) : null,
        );
        return Semantics(
          label: 'Piano roll: ${s.notes.length} notes, ${s.selected.length} selected',
          child: Listener(
            onPointerDown: (e) {
              _stopFling();
              if (_pointers++ == 0) _down = e.localPosition;
            },
            onPointerUp: (_) => _pointers = math.max(0, _pointers - 1),
            onPointerCancel: (_) => _pointers = math.max(0, _pointers - 1),
            child: MediaQuery(
              // A smaller slop than the default, so a note follows the finger sooner.
              data: MediaQuery.of(context).copyWith(gestureSettings: const DeviceGestureSettings(touchSlop: 8)),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: _onTapUp,
                onLongPressStart: _onLongPressStart,
                onLongPressMoveUpdate: _onLongPressMove,
                onLongPressEnd: _onLongPressEnd,
                onScaleStart: _onScaleStart,
                onScaleUpdate: _onScaleUpdate,
                onScaleEnd: _onScaleEnd,
                child: CustomPaint(painter: painter, size: Size.infinite),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Bar numbers and key names, laid out once.
class _Labels {
  final _cache = <String, TextPainter>{};

  TextPainter get(String text, Color color) => _cache.putIfAbsent('$text|${color.toARGB32()}', () {
    if (_cache.length > 400) clear();
    return TextPainter(
      text: TextSpan(
        text: text,
        style: monoStyle(fontSize: 10.5, color: color, fontWeight: FontWeight.w500),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  });

  void clear() {
    for (final p in _cache.values) {
      p.dispose();
    }
    _cache.clear();
  }
}

typedef _Moving = ({Set<int> ids, double dMs, int dMidi, double dDur});

class _RollPainter extends CustomPainter {
  _RollPainter({
    required this.palette,
    required this.labels,
    required this.controller,
    required this.position,
    required this.notes,
    required this.selected,
    required this.bpm,
    required this.division,
    required this.low,
    required this.high,
    required this.lengthMs,
    required this.tool,
    required this.moving,
    required this.erasing,
    required this.box,
  }) : super(repaint: Listenable.merge([controller, position]));

  final AppPalette palette;
  final _Labels labels;
  final RollController controller;
  final ValueListenable<double> position;
  final List<EditNote> notes;
  final Set<int> selected;
  final double bpm;
  final int division;
  final int low;
  final int high;
  final double lengthMs;
  final NoteTool tool;
  final _Moving? moving;
  final Set<int> erasing;
  final Rect? box;

  @override
  void paint(Canvas canvas, Size size) {
    final c = palette;
    final px = controller.pxPerSec;
    final sx = controller.scrollX;
    final sy = controller.scrollY;
    final gridW = size.width - _keysW;
    final gridH = size.height - _rulerH;
    if (gridW <= 0 || gridH <= 0) return;
    double x(double ms) => ms / 1000 * px;
    double y(int midi) => (high - midi) * _row;
    final fromMs = sx / px * 1000;
    final toMs = (sx + gridW) / px * 1000;
    final firstRow = math.max(0, (sy / _row).floor());
    final lastRow = math.min(high - low, ((sy + gridH) / _row).ceil());

    canvas.drawRect(Offset.zero & size, Paint()..color = c.bg);

    // ---- grid
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(_keysW, _rulerH, gridW, gridH));
    canvas.translate(_keysW - sx, _rulerH - sy);
    final shade = Paint()..color = c.tint(c.text, 4);
    final octave = Paint()
      ..color = c.border
      ..strokeWidth = 1;
    for (var r = firstRow; r <= lastRow; r++) {
      final m = high - r;
      if (_isBlack(m)) canvas.drawRect(Rect.fromLTWH(sx, r * _row, gridW, _row), shade);
      if (m % 12 == 0) {
        final ly = (r + 1) * _row - 0.5;
        canvas.drawLine(Offset(sx, ly), Offset(sx + gridW, ly), octave);
      }
    }
    // Lines for beats, and the smaller steps while they are far enough apart to see.
    final step = 60000 / bpm / division;
    final lineStep = x(step) >= 7 ? step : 60000 / bpm;
    final perBeat = lineStep == step ? division : 1;
    final top = firstRow * _row;
    final bottom = math.min((high - low + 1) * _row, (lastRow + 1) * _row);
    final bar = Paint()
      ..color = c.borderStrong
      ..strokeWidth = 1;
    final beat = Paint()
      ..color = c.border
      ..strokeWidth = 1;
    final small = Paint()
      ..color = c.border.withValues(alpha: c.border.a * 0.55)
      ..strokeWidth = 1;
    for (var i = math.max(0, (fromMs / lineStep).floor()); i * lineStep <= math.min(toMs, lengthMs); i++) {
      final lx = x(i * lineStep).roundToDouble() + 0.5;
      final p = i % (perBeat * 4) == 0
          ? bar
          : i % perBeat == 0
          ? beat
          : small;
      canvas.drawLine(Offset(lx, top), Offset(lx, bottom), p);
    }

    // Notes.
    final fill = Paint();
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = c.text;
    final grip = Paint()..color = c.accentInk.withValues(alpha: 0.85);
    final mv = moving;
    for (final n0 in notes) {
      var n = n0;
      if (mv != null && mv.ids.contains(n.id)) {
        n = n.copyWith(
          startMs: n.startMs + mv.dMs,
          midi: n.midi + mv.dMidi,
          durMs: math.max(minNoteMs, n.durMs + mv.dDur),
        );
      }
      if (n.startMs > toMs || n.startMs + n.durMs < fromMs) continue;
      if (n.midi > high - firstRow + 1 || n.midi < high - lastRow - 1) continue;
      final on = selected.contains(n.id);
      final gone = erasing.contains(n.id);
      final w = math.max(3.0, x(n.durMs) - 1);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x(n.startMs), y(n.midi) + 1.5, w, _row - 3),
        const Radius.circular(4),
      );
      fill.color = (on ? c.accent : c.accent2).withValues(alpha: gone ? 0.15 : 0.45 + 0.55 * (n.velocity / 127));
      canvas.drawRRect(rect, fill);
      if (on) {
        canvas.drawRRect(rect, outline);
        // The grip for changing the length.
        if (w >= 16 && tool != NoteTool.erase) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(rect.right - 6, rect.top + 5, 2.5, rect.height - 10),
              const Radius.circular(2),
            ),
            grip,
          );
        }
      }
    }
    final b = box;
    if (b != null) {
      canvas.drawRect(b, Paint()..color = c.tint(c.accent, 12));
      canvas.drawRect(
        b,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = c.accent,
      );
    }
    canvas.restore();

    // ---- ruler: bar numbers
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(_keysW, 0, gridW, _rulerH));
    canvas.translate(_keysW - sx, 0);
    final barMs = 60000 / bpm * 4;
    final everyBar = math.max(1, (40 / x(barMs)).ceil());
    for (var n = math.max(0, (fromMs / barMs).floor()); n * barMs <= math.min(toMs, lengthMs); n++) {
      final bx = x(n * barMs).roundToDouble() + 0.5;
      final labelled = n % everyBar == 0;
      canvas.drawLine(Offset(bx, labelled ? 8 : 18), Offset(bx, _rulerH), bar);
      if (labelled) {
        final t = labels.get('${n + 1}', c.textMuted);
        t.paint(canvas, Offset(bx + 4, 9));
      }
    }
    canvas.restore();
    canvas.drawLine(Offset(_keysW, _rulerH - 0.5), Offset(size.width, _rulerH - 0.5), beat);

    // ---- playhead
    final hx = _keysW + x(position.value) - sx;
    if (hx >= _keysW - 1 && hx <= size.width + 1) {
      final head = Paint()..color = c.accent;
      canvas.drawRect(Rect.fromLTWH(hx - 1, 0, 2, size.height), head);
      canvas.drawPath(
        Path()
          ..moveTo(hx - 6, 0)
          ..lineTo(hx + 6, 0)
          ..lineTo(hx, 8)
          ..close(),
        head,
      );
    }

    // ---- keys
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, _rulerH, _keysW, gridH));
    canvas.translate(0, _rulerH - sy);
    final white = Paint()..color = c.keyWhite;
    final black = Paint()..color = c.keyBlack;
    final keyLine = Paint()
      ..color = c.border
      ..strokeWidth = 0.5;
    final labelColor = c.keyWhite.computeLuminance() > 0.5 ? const Color(0xFF1D1D1F) : const Color(0xFFF5F5F7);
    for (var r = firstRow; r <= lastRow; r++) {
      final m = high - r;
      final rect = Rect.fromLTWH(0, r * _row, _keysW, _row);
      canvas.drawRect(rect, _isBlack(m) ? black : white);
      canvas.drawLine(rect.bottomLeft, rect.bottomRight, keyLine);
      if (m % 12 == 0) {
        final t = labels.get(midiToName(m), labelColor);
        t.paint(canvas, Offset(_keysW - 6 - t.width, r * _row + (_row - t.height) / 2));
      }
    }
    canvas.restore();
    final edge = Paint()
      ..color = c.borderStrong
      ..strokeWidth = 1;
    canvas.drawLine(Offset(_keysW - 0.5, 0), Offset(_keysW - 0.5, size.height), edge);
    canvas.drawRect(Rect.fromLTWH(0, 0, _keysW - 0.5, _rulerH - 0.5), Paint()..color = c.bg);
  }

  @override
  bool shouldRepaint(_RollPainter old) =>
      // Only made again when the roll is built, which is when something changed.
      true;
}
