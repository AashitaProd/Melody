import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../audio/wav_player.dart';
import '../../../core/core.dart';
import '../../theme.dart';
import '../common.dart';

/// Where the song player is, for lyrics that follow it.
class ListenPosition {
  /// Song time in ms, updated every frame while it plays.
  final ValueNotifier<double> ms = ValueNotifier(0);

  /// The player has been started and hasn't finished (lyrics only light up then).
  final ValueNotifier<bool> active = ValueNotifier(false);

  /// It is playing right now.
  final ValueNotifier<bool> playing = ValueNotifier(false);

  void dispose() {
    ms.dispose();
    active.dispose();
    playing.dispose();
  }
}

/// A compact player for the whole song (the web's "Listen" `<audio>`):
/// play / pause, a seek bar and the time. Reports its place in [position].
class SongListenBar extends StatefulWidget {
  const SongListenBar({super.key, required this.url, required this.position, this.durationMs});

  final String url;
  final ListenPosition position;

  /// The song's length, shown until the file reports its own.
  final int? durationMs;

  @override
  State<SongListenBar> createState() => _SongListenBarState();
}

class _SongListenBarState extends State<SongListenBar> with SingleTickerProviderStateMixin {
  AudioPlayer? _player;
  final List<StreamSubscription<Object?>> _subs = [];
  late final Ticker _ticker;
  final _clock = Stopwatch();
  double _base = 0;
  Duration? _dur;
  bool _loading = false;
  bool _broken = false;

  ListenPosition get _pos => widget.position;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  /// Between the player's (coarse) position reports, the time runs on by the clock.
  void _tick(Duration _) {
    if (!_pos.playing.value) return;
    final run = _clock.elapsedMilliseconds.clamp(0, 500);
    _pos.ms.value = _base + run;
  }

  void _setBase(double ms) {
    _base = ms;
    _clock
      ..reset()
      ..start();
    _pos.ms.value = ms;
  }

  Future<AudioPlayer?> _ensurePlayer() async {
    final existing = _player;
    if (existing != null) return existing;
    setState(() => _loading = true);
    await WavPlayer.configureSession();
    final p = AudioPlayer();
    _subs
      ..add(
        p.onPlayerStateChanged.listen((s) {
          final playing = s == PlayerState.playing;
          _pos.playing.value = playing;
          if (playing) {
            _pos.active.value = true;
            if (!_ticker.isActive) _ticker.start();
          } else {
            _ticker.stop();
          }
          if (mounted) setState(() {});
        }),
      )
      ..add(p.onPositionChanged.listen((d) => _setBase(d.inMilliseconds.toDouble())))
      ..add(p.onDurationChanged.listen((d) => mounted ? setState(() => _dur = d) : null))
      ..add(
        p.onPlayerComplete.listen((_) {
          _ticker.stop();
          _pos.playing.value = false;
          _pos.active.value = false;
          _setBase(0);
          if (mounted) setState(() {});
        }),
      );
    try {
      await p.setReleaseMode(ReleaseMode.stop);
      await p.setSource(UrlSource(widget.url));
      _dur ??= await p.getDuration();
    } catch (e) {
      debugPrint('song playback failed: $e');
      for (final s in _subs) {
        unawaited(s.cancel());
      }
      _subs.clear();
      unawaited(p.dispose());
      if (mounted) {
        setState(() {
          _loading = false;
          _broken = true;
        });
      }
      return null;
    }
    if (!mounted) {
      unawaited(p.dispose());
      return null;
    }
    setState(() => _loading = false);
    // Paused with every other sound while the mic listens (dictation).
    WavPlayer.track(p);
    return _player = p;
  }

  Future<void> _toggle() async {
    HapticFeedback.selectionClick();
    final p = await _ensurePlayer();
    if (p == null) return;
    try {
      if (_pos.playing.value) {
        await p.pause();
      } else {
        await p.resume();
      }
    } catch (e) {
      debugPrint('song playback failed: $e');
    }
  }

  Future<void> _seek(double ms) async {
    final p = _player;
    if (p == null) return;
    _setBase(ms);
    _pos.active.value = true;
    try {
      await p.seek(Duration(milliseconds: ms.round()));
    } catch (_) {}
  }

  @override
  void dispose() {
    _ticker.dispose();
    for (final s in _subs) {
      s.cancel();
    }
    final player = _player;
    if (player != null) WavPlayer.untrack(player);
    player?.dispose();
    _pos.playing.value = false;
    _pos.active.value = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final total = _dur?.inMilliseconds ?? widget.durationMs ?? 0;
    final playing = _pos.playing.value;
    final enabled = !_loading && !_broken;
    return Row(
      children: [
        Semantics(
          button: true,
          enabled: enabled,
          label: playing ? 'Pause the song' : 'Play the song',
          excludeSemantics: true,
          child: Pressable(
            onTap: enabled ? _toggle : null,
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: c.tint(c.accent, enabled || _loading ? 14 : 6), shape: BoxShape.circle),
              child: _loading
                  ? Padding(
                      padding: const EdgeInsets.all(11),
                      child: CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                    )
                  : Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: c.accent, size: 22),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: _broken
              ? Text("The song can't be played right now.", style: context.text.bodySmall?.copyWith(color: c.textMuted))
              : ValueListenableBuilder<double>(
                  valueListenable: _pos.ms,
                  builder: (context, ms, _) {
                    final pos = total > 0 ? ms.clamp(0, total).toDouble() : 0.0;
                    return Row(
                      children: [
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 3,
                              overlayShape: SliderComponentShape.noOverlay,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                            ),
                            child: Slider(
                              value: pos,
                              max: total > 0 ? total.toDouble() : 1,
                              onChanged: _player == null || total <= 0 ? null : _seek,
                              semanticFormatterCallback: (v) => formatMs(v),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          total > 0 ? '${formatMs(pos)} / ${formatMs(total)}' : formatMs(pos),
                          style: monoStyle(fontSize: 11.5, color: c.textMuted),
                        ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}
