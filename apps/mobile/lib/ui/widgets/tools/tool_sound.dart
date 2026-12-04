import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../audio/wav_player.dart';
import '../../../core/core.dart';
import '../../theme.dart';
import '../common.dart';

/// The one sound the tool pages play: starting a player, a voice sample or a
/// part stops whatever played before (web: one `<audio>` at a time).
class ToolSound extends ChangeNotifier {
  ToolSound._();

  static final instance = ToolSound._();

  AudioPlayer? _player;
  final List<StreamSubscription<Object?>> _subs = [];
  int _gen = 0;

  /// Which widget's sound plays or loads (see [ToolSoundKey]).
  String? current;
  bool loading = false;
  bool playing = false;
  Duration position = Duration.zero;
  Duration? duration;
  Duration? _end;

  /// The widget whose sound couldn't be played.
  String? failed;

  bool isOn(String key) => current == key;

  Future<AudioPlayer> _ensure() async {
    final existing = _player;
    if (existing != null) return existing;
    await WavPlayer.configureSession();
    final p = AudioPlayer();
    _subs
      ..add(
        p.onPlayerStateChanged.listen((s) {
          playing = s == PlayerState.playing && current != null;
          notifyListeners();
        }),
      )
      ..add(
        p.onPositionChanged.listen((d) {
          if (current == null) return;
          position = d;
          final end = _end;
          if (end != null && d >= end) {
            unawaited(stop());
          } else {
            notifyListeners();
          }
        }),
      )
      ..add(
        p.onDurationChanged.listen((d) {
          duration = d;
          notifyListeners();
        }),
      )
      ..add(
        p.onPlayerComplete.listen((_) {
          current = null;
          playing = false;
          position = Duration.zero;
          notifyListeners();
        }),
      );
    await p.setReleaseMode(ReleaseMode.stop);
    // Paused with every other sound while the mic listens (dictation).
    WavPlayer.track(p);
    return _player = p;
  }

  /// Plays [url] for [key] from [start], stopping at [end] when set.
  Future<void> play(String key, String url, {Duration start = Duration.zero, Duration? end}) async {
    final gen = ++_gen;
    current = key;
    loading = true;
    playing = false;
    position = start;
    duration = null;
    failed = null;
    _end = end;
    notifyListeners();
    try {
      final p = await _ensure();
      await p.stop();
      if (gen != _gen) return;
      await p.setSource(UrlSource(url));
      if (gen != _gen) return;
      if (start > Duration.zero) await p.seek(start);
      if (gen != _gen) return;
      await p.resume();
    } catch (e) {
      debugPrint('tool sound failed: $e');
      if (gen != _gen) return;
      failed = key;
      current = null;
    }
    if (gen != _gen) return;
    loading = false;
    notifyListeners();
  }

  Future<void> pause() async {
    try {
      await _player?.pause();
    } catch (_) {}
  }

  Future<void> resume() async {
    try {
      await _player?.resume();
    } catch (_) {}
  }

  Future<void> seek(Duration d) async {
    position = d;
    notifyListeners();
    try {
      await _player?.seek(d);
    } catch (_) {}
  }

  Future<void> stop() async {
    _gen++;
    final was = current != null || loading;
    current = null;
    loading = false;
    playing = false;
    position = Duration.zero;
    _end = null;
    if (was) notifyListeners();
    try {
      await _player?.stop();
    } catch (_) {}
  }

  /// Stops only when [key]'s sound is the one playing.
  Future<void> stopIf(String key) async {
    if (current == key) await stop();
  }
}

/// A unique key per widget, and stopping its sound when the widget goes away
/// or another page covers it.
mixin ToolSoundKey<T extends StatefulWidget> on State<T> {
  late final String soundKey = 'sound-${identityHashCode(this)}';

  ToolSound get sound => ToolSound.instance;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (ModalRoute.of(context)?.isCurrent == false) unawaited(sound.stopIf(soundKey));
  }

  @override
  void dispose() {
    // Not during this frame's teardown: stopping notifies other widgets.
    final key = soundKey;
    scheduleMicrotask(() => ToolSound.instance.stopIf(key));
    super.dispose();
  }
}

/// Play/pause, a seek bar and the time: a plain player for one sound file.
class ToolAudioPlayer extends StatefulWidget {
  const ToolAudioPlayer({super.key, required this.url, required this.label, this.durationMs});

  final String url;
  final String label;

  /// Shown before the file is loaded.
  final int? durationMs;

  @override
  State<ToolAudioPlayer> createState() => _ToolAudioPlayerState();
}

class _ToolAudioPlayerState extends State<ToolAudioPlayer> with ToolSoundKey {
  @override
  void didUpdateWidget(ToolAudioPlayer old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) unawaited(sound.stopIf(soundKey));
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    if (!sound.isOn(soundKey)) {
      unawaited(sound.play(soundKey, widget.url));
    } else if (sound.playing) {
      unawaited(sound.pause());
    } else if (!sound.loading) {
      unawaited(sound.resume());
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: sound,
      builder: (context, _) {
        final on = sound.isOn(soundKey);
        final loading = on && sound.loading;
        final playing = on && sound.playing;
        final total = on && sound.duration != null ? sound.duration!.inMilliseconds : (widget.durationMs ?? 0);
        final pos = on && total > 0 ? sound.position.inMilliseconds.clamp(0, total).toDouble() : 0.0;
        final broken = sound.failed == soundKey;
        final label = playing ? 'Pause ${widget.label}' : 'Play ${widget.label}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Tooltip(
                  message: label,
                  child: Semantics(
                    button: true,
                    label: label,
                    excludeSemantics: true,
                    child: Pressable(
                      onTap: _toggle,
                      haptic: false,
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                        child: loading
                            ? Padding(
                                padding: const EdgeInsets.all(11),
                                child: CircularProgressIndicator(strokeWidth: 2, color: c.accentInk),
                              )
                            : Icon(
                                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                color: c.accentInk,
                                size: 22,
                              ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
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
                      onChanged: on && total > 0 && !loading
                          ? (v) => unawaited(sound.seek(Duration(milliseconds: v.round())))
                          : null,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  total > 0 ? '${formatMs(pos)} / ${formatMs(total)}' : formatMs(pos),
                  style: monoStyle(fontSize: 11.5, color: c.textMuted),
                ),
              ],
            ),
            if (broken)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  "This can't be played right now.",
                  style: context.text.bodySmall?.copyWith(color: c.textMuted),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// A round play/stop button for a short sample (an AI voice).
class ToolSampleButton extends StatefulWidget {
  const ToolSampleButton({super.key, required this.url, required this.label});

  final String url;
  final String label;

  @override
  State<ToolSampleButton> createState() => _ToolSampleButtonState();
}

class _ToolSampleButtonState extends State<ToolSampleButton> with ToolSoundKey {
  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: sound,
      builder: (context, _) {
        final on = sound.isOn(soundKey);
        return IconButton(
          tooltip: '${on ? 'Stop' : 'Play'} ${widget.label}',
          icon: on && sound.loading
              ? SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent))
              : Icon(on ? Icons.pause_rounded : Icons.play_arrow_rounded, color: c.accent),
          onPressed: () => on ? sound.stop() : sound.play(soundKey, widget.url),
        );
      },
    );
  }
}

/// "Hear this part": plays only from [startMs] to [endMs].
class ToolPartButton extends StatefulWidget {
  const ToolPartButton({super.key, required this.url, required this.startMs, required this.endMs});

  final String url;
  final int startMs;
  final int endMs;

  @override
  State<ToolPartButton> createState() => _ToolPartButtonState();
}

class _ToolPartButtonState extends State<ToolPartButton> with ToolSoundKey {
  @override
  void didUpdateWidget(ToolPartButton old) {
    super.didUpdateWidget(old);
    if (old.startMs != widget.startMs || old.endMs != widget.endMs) unawaited(sound.stopIf(soundKey));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: sound,
      builder: (context, _) {
        final on = sound.isOn(soundKey);
        final seconds = ((widget.endMs - widget.startMs) / 1000).round();
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: () => on
                ? sound.stop()
                : sound.play(
                    soundKey,
                    widget.url,
                    start: Duration(milliseconds: widget.startMs),
                    end: Duration(milliseconds: widget.endMs),
                  ),
            style: TextButton.styleFrom(
              foregroundColor: c.accent,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(0, 44),
              textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            icon: Icon(on ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 22),
            label: Text(on ? 'Stop' : 'Hear this part ($seconds s)'),
          ),
        );
      },
    );
  }
}
