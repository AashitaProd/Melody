import 'package:flutter/material.dart';

import '../../../core/core.dart';
import '../../theme.dart';
import '../common.dart';
import '../typed_line.dart';
import 'song_player.dart';

/// A line stays lit this long after its end.
const _lingerMs = 300;

/// The page doesn't follow the song this soon after the user scrolled it.
const _scrolledMs = 4000;

/// The lyrics of a song in section cards (port of the web `SongLyrics`).
/// Duets get a coloured edge per singer and a label where the singer
/// changes; the user's lines are bold and the partner's muted. While
/// [position] plays, the line being sung fills word by word, sung lines turn
/// grey and the page keeps the current line in view.
class SongLyricsView extends StatefulWidget {
  const SongLyricsView({super.key, required this.song, this.choice, this.position, this.userScrolledAt});

  final Song song;

  /// The part the user sings; null (or a found song) emphasises every line.
  final SingChoice? choice;
  final ListenPosition? position;

  /// When the user last scrolled the page themselves (no auto-follow right after).
  final DateTime? Function()? userScrolledAt;

  @override
  State<SongLyricsView> createState() => _SongLyricsViewState();
}

class _SongLyricsViewState extends State<SongLyricsView> {
  late List<List<WordTiming>> _words;
  final Map<int, GlobalKey> _keys = {};

  /// The line being sung (-1: none), and the place in the song (null: not playing).
  int _active = -1;
  int _sungBefore = 0;

  @override
  void initState() {
    super.initState();
    _words = _timings(widget.song);
    _listen(widget.position);
  }

  @override
  void didUpdateWidget(SongLyricsView old) {
    super.didUpdateWidget(old);
    if (!identical(old.song.lines, widget.song.lines)) _words = _timings(widget.song);
    if (old.position != widget.position) {
      _unlisten(old.position);
      _listen(widget.position);
    }
  }

  @override
  void dispose() {
    _unlisten(widget.position);
    super.dispose();
  }

  static List<List<WordTiming>> _timings(Song song) => [
    for (final l in song.lines) l.endMs > l.startMs ? wordTimings(l) : const <WordTiming>[],
  ];

  void _listen(ListenPosition? p) {
    p?.ms.addListener(_update);
    p?.active.addListener(_update);
  }

  void _unlisten(ListenPosition? p) {
    p?.ms.removeListener(_update);
    p?.active.removeListener(_update);
  }

  void _update() {
    final p = widget.position;
    var active = -1;
    var sung = 0;
    if (p != null && p.active.value) {
      final pos = p.ms.value;
      final lines = widget.song.lines;
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (l.endMs <= l.startMs) continue;
        if (pos >= l.startMs && pos < l.endMs + _lingerMs) active = i;
        if (pos >= l.endMs) sung = i + 1;
      }
    }
    if (active == _active && sung == _sungBefore) return;
    final moved = active != _active && active >= 0;
    setState(() {
      _active = active;
      _sungBefore = sung;
    });
    if (moved) WidgetsBinding.instance.addPostFrameCallback((_) => _follow(active));
  }

  /// Keeps the line being sung in view, unless the user is looking somewhere else.
  void _follow(int index) {
    final p = widget.position;
    if (!mounted || p == null || !p.playing.value) return;
    final scrolled = widget.userScrolledAt?.call();
    if (scrolled != null && DateTime.now().difference(scrolled).inMilliseconds < _scrolledMs) return;
    final ctx = _keys[index]?.currentContext;
    final box = ctx?.findRenderObject() as RenderBox?;
    if (ctx == null || box == null || !box.hasSize) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final screen = MediaQuery.sizeOf(context).height;
    if (top < 120 || top + box.size.height > screen - 220) {
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.4,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final song = widget.song;
    final catalog = song.source == SongSource.catalog;
    final choice = widget.choice;
    final p = widget.position;
    final playing = p != null && p.active.value;

    // Runs of one section, each in its own card.
    final groups = <List<int>>[];
    for (var i = 0; i < song.lines.length; i++) {
      if (groups.isEmpty || song.lines[groups.last.last].section != song.lines[i].section) {
        groups.add([i]);
      } else {
        groups.last.add(i);
      }
    }

    final base =
        context.text.bodyLarge?.copyWith(fontSize: 20, height: 1.5) ?? const TextStyle(fontSize: 20, height: 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final g in groups)
          Container(
            margin: const EdgeInsets.only(bottom: AppSpacing.md),
            padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.md, AppSpacing.lg),
            decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  sectionLabel[song.lines[g.first].section] ?? '',
                  style: context.text.labelLarge?.copyWith(color: c.accent, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: AppSpacing.sm),
                for (var k = 0; k < g.length; k++)
                  _line(
                    context,
                    index: g[k],
                    first: k == 0,
                    newSinger: song.isDuet && (k == 0 || song.lines[g[k - 1]].part != song.lines[g[k]].part),
                    mine: catalog || choice == null || isUserLine(song.lines[g[k]].part, choice),
                    playing: playing,
                    base: base,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _line(
    BuildContext context, {
    required int index,
    required bool first,
    required bool newSinger,
    required bool mine,
    required bool playing,
    required TextStyle base,
  }) {
    final c = context.colors;
    final song = widget.song;
    final line = song.lines[index];
    final color = song.isDuet ? c.part(line.part) : c.accent;
    final now = playing && index == _active && _words[index].isNotEmpty;
    final sung = playing && !now && index < _sungBefore && line.endMs > line.startMs;
    final textColor = sung
        ? c.textFaint
        : !mine && !now
        ? c.text.withValues(alpha: 0.75)
        : c.text;
    final style = base.copyWith(color: textColor, fontWeight: mine || now ? FontWeight.w600 : FontWeight.w400);
    final text = now
        ? TypedLine(words: _words[index], now: widget.position!.ms, style: style, color: color, textColor: c.text)
        : Text(line.text, style: style);

    // A one-sided border can't take a radius: duets clip the right corners instead.
    final row = AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      padding: EdgeInsets.fromLTRB(song.isDuet ? AppSpacing.md : AppSpacing.sm, 6, AppSpacing.sm, 6),
      decoration: BoxDecoration(
        color: now ? c.tint(color, 14) : Colors.transparent,
        borderRadius: song.isDuet ? null : BorderRadius.circular(12),
        border: song.isDuet ? Border(left: BorderSide(color: color, width: 4)) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (newSinger)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Text(
                    partLabel[line.part] ?? '',
                    style: context.text.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
                  ),
                  if (!mine) ...[
                    const SizedBox(width: 6),
                    Semantics(
                      label: 'Your partner sings this part',
                      child: Icon(Icons.smart_toy_outlined, size: 15, color: color),
                    ),
                  ],
                ],
              ),
            ),
          AnimatedScale(
            scale: now ? 1.04 : 1,
            alignment: Alignment.centerLeft,
            duration: const Duration(milliseconds: 300),
            child: text,
          ),
        ],
      ),
    );
    return Padding(
      key: _keys.putIfAbsent(index, GlobalKey.new),
      padding: EdgeInsets.only(top: newSinger && !first ? AppSpacing.md : 0),
      child: song.isDuet
          ? ClipRRect(
              borderRadius: const BorderRadius.horizontal(right: Radius.circular(12)),
              child: row,
            )
          : row,
    );
  }
}
