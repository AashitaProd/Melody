import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';

import 'temp_wav_stub.dart' if (dart.library.io) 'temp_wav_io.dart';

/// Plays generated WAV bytes. Native platforms go through a temp `.wav`
/// file (most reliable on iOS); the web uses an in-memory `BytesSource`.
class WavPlayer {
  /// [takesFocus] false is for extra tracks played alongside a main one:
  /// on Android every player that requests audio focus takes it from the
  /// others, which then pause for good, so only the main track may ask.
  WavPlayer({this.takesFocus = true}) : _player = AudioPlayer() {
    _live.add(_player);
  }

  /// Every sound the app plays: WavPlayers, plus other [AudioPlayer]s added with [track].
  static final Set<AudioPlayer> _live = {};
  static int _holds = 0;

  /// Adds a player made outside WavPlayer to [pauseAll]; [untrack] it on dispose.
  static void track(AudioPlayer p) => _live.add(p);
  static void untrack(AudioPlayer p) => _live.remove(p);

  /// Pauses every sound the app plays (nothing starts again by itself).
  static Future<void> pauseAll() async {
    await Future.wait([
      for (final p in [..._live])
        if (p.state == PlayerState.playing)
          p.pause().catchError((Object _) {}),
    ]);
  }

  /// While the mic listens to someone speaking: pauses every sound and keeps
  /// WavPlayers from starting until the returned release runs.
  static VoidCallback holdSounds() {
    _holds++;
    unawaited(pauseAll());
    var released = false;
    return () {
      if (released) return;
      released = true;
      _holds--;
    };
  }

  final AudioPlayer _player;
  final bool takesFocus;
  String? _tempPath;
  bool _loaded = false;
  bool _focusConfigured = false;
  static bool _sessionConfigured = false;

  bool get isLoaded => _loaded;
  Stream<void> get onComplete => _player.onPlayerComplete;
  Stream<PlayerState> get onStateChanged => _player.onPlayerStateChanged;

  static AudioContext _context(AndroidAudioFocus focus) => AudioContext(
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playAndRecord,
          options: const {
            AVAudioSessionOptions.defaultToSpeaker,
            AVAudioSessionOptions.allowBluetoothA2DP,
            AVAudioSessionOptions.mixWithOthers,
          },
        ),
        android: AudioContextAndroid(
          contentType: AndroidContentType.music,
          usageType: AndroidUsageType.media,
          audioFocus: focus,
        ),
      );

  Future<void> _configure() async {
    await configureSession();
    if (takesFocus || _focusConfigured || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _focusConfigured = true;
    try {
      await _player.setAudioContext(_context(AndroidAudioFocus.none));
    } catch (e) {
      debugPrint('audio focus config failed: $e');
    }
  }

  /// Puts the audio session into play-and-record so backing playback and the
  /// live mic stream can run together (iOS would otherwise stop recording).
  static Future<void> configureSession() async {
    if (_sessionConfigured || kIsWeb) return;
    _sessionConfigured = true;
    try {
      await AudioPlayer.global.setAudioContext(_context(AndroidAudioFocus.gain));
    } catch (e) {
      debugPrint('audio session config failed: $e');
    }
  }

  Future<void> load(Uint8List wav) async {
    await _configure();
    _loaded = false;
    final old = _tempPath;
    try {
      final path = await writeTempWav(
        wav,
        'songmate_${DateTime.now().microsecondsSinceEpoch}',
      );
      if (path != null) {
        _tempPath = path;
        await _player.setSource(DeviceFileSource(path, mimeType: 'audio/wav'));
      } else {
        await _player.setSource(BytesSource(wav, mimeType: 'audio/wav'));
      }
      await _player.setReleaseMode(ReleaseMode.stop);
      _loaded = true;
    } catch (e) {
      debugPrint('wav load failed: $e');
    }
    if (old != null && old != _tempPath) unawaited(deleteTempWav(old));
  }

  /// Streams a remote WAV/MP3 (e.g. a generated stem). Returns false when it
  /// can't be loaded so callers can fall back to on-device audio.
  Future<bool> loadUrl(String url) async {
    await _configure();
    _loaded = false;
    try {
      await _player.setSource(UrlSource(url));
      await _player.setReleaseMode(ReleaseMode.stop);
      _loaded = true;
    } catch (e) {
      debugPrint('wav url load failed: $e');
    }
    return _loaded;
  }

  Future<void> playFrom(Duration position) async {
    if (!_loaded || _holds > 0) return;
    try {
      await _player.seek(position);
      await _player.resume();
    } catch (e) {
      debugPrint('wav play failed: $e');
    }
  }

  Future<void> seek(Duration position) async {
    if (!_loaded) return;
    try {
      await _player.seek(position);
    } catch (_) {}
  }

  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
  }

  Future<void> setVolume(double v) async {
    try {
      await _player.setVolume(v);
    } catch (_) {}
  }

  Future<Duration?> position() async {
    try {
      return await _player.getCurrentPosition();
    } catch (_) {
      return null;
    }
  }

  Future<void> dispose() async {
    _live.remove(_player);
    try {
      await _player.dispose();
    } catch (_) {}
    final p = _tempPath;
    if (p != null) unawaited(deleteTempWav(p));
  }
}
