import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:record/record.dart';

import '../api/api_exception.dart';
import 'take_recorder.dart' show pcm16ToWav;
import 'wav_player.dart';

/// Where dictation is: waiting, opening the mic, listening, or turning the speech into text.
enum DictationStatus { idle, starting, recording, writing }

/// The microphone as dictation uses it: mono PCM16 little-endian.
abstract class DictationMic {
  /// Asks for the mic when needed; false when the user said no.
  Future<bool> hasPermission();
  Future<Stream<Uint8List>> start(int sampleRate);
  Future<void> stop();
  Future<void> dispose();
}

/// [DictationMic] on the `record` package, tuned for speech.
class RecordDictationMic implements DictationMic {
  final _rec = AudioRecorder();

  @override
  Future<bool> hasPermission() => _rec.hasPermission();

  @override
  Future<Stream<Uint8List>> start(int sampleRate) => _rec.startStream(
    RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: sampleRate,
      numChannels: 1,
      // Speech, not pitch: let the OS clean the signal up.
      autoGain: true,
      echoCancel: true,
      noiseSuppress: true,
      // On Android the recorder also takes the audio focus, which pauses
      // players (this app's and others') that hold it.
    ),
  );

  @override
  Future<void> stop() async {
    try {
      await _rec.stop();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    try {
      await _rec.dispose();
    } catch (_) {}
  }
}

/// Speak instead of type (port of the web's useDictation): records the mic,
/// then [onText] gets the words, in the language that was spoken
/// (`POST /api/transcribe`; the server writes Hindi in Devanagari). While the
/// mic is open the app's sounds are paused, so they don't end up in the text.
class Dictation extends ChangeNotifier {
  Dictation({required this.transcribe, required this.onText});

  /// `ApiClient.transcribe`.
  final Future<String> Function(Uint8List audio, {required String contentType}) transcribe;
  final void Function(String text) onText;

  /// Makes the mic (tests swap it).
  static DictationMic Function() createMic = RecordDictationMic.new;

  /// The server said it has no transcriber (503): the mic stays hidden until the app restarts.
  static bool serverCantTranscribe = false;

  static const sampleRate = 16000;
  static const maxDuration = Duration(minutes: 2);

  /// How many past loudness readings the waveform shows.
  static const levelCount = 40;

  /// Speech is louder than this (RMS) for at least [_speechChunks] readings.
  /// Silence must not be sent: the model makes up words for it.
  static const _speechRms = 0.012;
  static const _speechChunks = 3;

  DictationStatus status = DictationStatus.idle;

  /// What went wrong last, in words for the user.
  String? error;

  /// The mic is blocked in the system settings.
  bool denied = false;
  Duration elapsed = Duration.zero;
  List<double> levels = List.filled(levelCount, 0);

  /// The last recording, kept while turning it into text failed, so nobody has to say it all again.
  Uint8List? _unsent;

  bool get canRetry => _unsent != null;
  bool get busy => status != DictationStatus.idle;

  DictationMic? _mic;
  StreamSubscription<Uint8List>? _sub;
  final _pcm = BytesBuilder(copy: false);
  int? _carry;
  int _loud = 0;
  Timer? _ticker;
  final _clock = Stopwatch();
  VoidCallback? _releaseSounds;

  /// Pauses the app's sounds while the mic is open (tests swap it).
  static VoidCallback Function() holdSounds = WavPlayer.holdSounds;

  /// Grows with every start, stop and cancel: an answer for an older run is ignored.
  int _run = 0;
  bool _disposed = false;

  void _set(void Function() f) {
    if (_disposed) return;
    f();
    notifyListeners();
  }

  int get _maxBytes => sampleRate * 2 * maxDuration.inSeconds;

  Future<void> start() async {
    if (busy || serverCantTranscribe) return;
    final mine = ++_run;
    _set(() {
      status = DictationStatus.starting;
      error = null;
      denied = false;
      _unsent = null;
      elapsed = Duration.zero;
      levels = List.filled(levelCount, 0);
    });
    _pcm.clear();
    _carry = null;
    _loud = 0;
    // Before the mic opens: the app's own sound must not be written down.
    _releaseSounds?.call();
    _releaseSounds = holdSounds();
    final mic = _mic ??= createMic();
    Stream<Uint8List> stream;
    try {
      if (!await mic.hasPermission()) {
        if (mine != _run) return;
        _letSoundsGo();
        _set(() {
          denied = true;
          error = 'Melody needs your microphone to hear your idea. Allow it in Settings, or type it instead.';
          status = DictationStatus.idle;
        });
        return;
      }
      if (mine != _run) return;
      stream = await mic.start(sampleRate);
    } catch (e) {
      debugPrint('[dictation] mic start failed: $e');
      if (mine != _run) return;
      _letSoundsGo();
      _set(() {
        error = "We couldn't start the microphone. Check that no other app is using it and try again.";
        status = DictationStatus.idle;
      });
      return;
    }
    // Cancelled while the system was asking for permission.
    if (mine != _run) {
      unawaited(mic.stop());
      return;
    }
    _sub = stream.listen(_onBytes, onError: (Object e) => debugPrint('[dictation] mic stream: $e'));
    _clock
      ..reset()
      ..start();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      _set(() => elapsed = _clock.elapsed);
      if (_clock.elapsed >= maxDuration) unawaited(finish());
    });
    _set(() => status = DictationStatus.recording);
  }

  void _onBytes(Uint8List chunk) {
    var bytes = chunk;
    final carry = _carry;
    if (carry != null) {
      bytes = Uint8List(chunk.length + 1)
        ..[0] = carry
        ..setRange(1, chunk.length + 1, chunk);
      _carry = null;
    }
    final usable = bytes.length & ~1;
    if (usable < bytes.length) _carry = bytes[bytes.length - 1];
    if (usable == 0) return;
    final room = _maxBytes - _pcm.length;
    if (room > 0) _pcm.add(Uint8List.sublistView(bytes, 0, math.min(usable, room & ~1)));
    final data = ByteData.sublistView(bytes, 0, usable);
    final n = usable >> 1;
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final s = data.getInt16(i * 2, Endian.little) / 32768.0;
      sum += s * s;
    }
    final rms = math.sqrt(sum / n);
    if (rms > _speechRms) _loud++;
    _set(() => levels = [...levels.skip(1), math.min(1.0, rms * 6)]);
  }

  void _letSoundsGo() {
    _releaseSounds?.call();
    _releaseSounds = null;
  }

  Future<void> _release() async {
    _letSoundsGo();
    _ticker?.cancel();
    _ticker = null;
    _clock.stop();
    // Not awaited: a cancelled stream has nothing more to say.
    unawaited(_sub?.cancel());
    _sub = null;
    await _mic?.stop();
  }

  /// "Done": stops listening and writes down what was said.
  Future<void> finish() async {
    // Only the first of "Done" and the time limit counts.
    if (status != DictationStatus.recording) return;
    final mine = ++_run;
    _set(() => status = DictationStatus.writing);
    await _release();
    if (mine != _run) return;
    final pcm = _pcm.takeBytes();
    if (pcm.length < 2 || _loud < _speechChunks) {
      _set(() {
        error = "We didn't hear anything. Check your mic and try again.";
        status = DictationStatus.idle;
      });
      return;
    }
    await _send(pcm16ToWav(pcm, sampleRate));
  }

  Future<void> _send(Uint8List wav) async {
    final mine = ++_run;
    _set(() {
      status = DictationStatus.writing;
      error = null;
      _unsent = null;
    });
    try {
      final text = await transcribe(wav, contentType: 'audio/wav');
      if (mine != _run || _disposed) return;
      _set(() => status = DictationStatus.idle);
      if (text.trim().isEmpty) {
        _set(() => error = "We couldn't make out any words. Try again, a little closer to the mic.");
      } else {
        onText(text.trim());
      }
    } catch (e) {
      if (mine != _run) return;
      _set(() {
        status = DictationStatus.idle;
        if (e is ApiException && (e.status == 503 || e.code == 'transcribe_not_configured')) {
          serverCantTranscribe = true;
          error = e.userMessage;
        } else {
          error = e is ApiException ? e.userMessage : 'Something went wrong. Please try again.';
          _unsent = wav;
        }
      });
    }
  }

  /// Sends the last recording again.
  Future<void> retry() async {
    final wav = _unsent;
    if (wav == null || busy) return;
    await _send(wav);
  }

  /// Stops without writing anything down.
  void cancel() {
    if (!busy) return;
    _run++;
    unawaited(_release());
    _pcm.clear();
    _set(() => status = DictationStatus.idle);
  }

  void clearError() {
    if (error == null) return;
    _set(() {
      error = null;
      denied = false;
    });
  }

  @override
  void dispose() {
    _run++;
    _letSoundsGo();
    _ticker?.cancel();
    unawaited(_sub?.cancel());
    final mic = _mic;
    if (mic != null) unawaited(mic.stop().then((_) => mic.dispose()));
    _disposed = true;
    super.dispose();
  }
}
