import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:record/record.dart';

import '../core/core.dart';

/// One live pitch reading from the microphone.
class PitchReading {
  /// Median-smoothed frequency, or null when silent / unvoiced.
  final double? hz;

  /// The raw (unsmoothed) YIN estimate.
  final double? rawHz;
  final double rms;
  final double clarity;

  /// Wall-clock time the reading was produced.
  final DateTime at;

  const PitchReading({
    required this.hz,
    required this.rawHz,
    required this.rms,
    required this.clarity,
    required this.at,
  });

  double? get midi => hz == null ? null : hzToMidi(hz!);
}

enum MicStartResult { ok, denied, unavailable }

/// Streams PCM16 from the `record` package, runs the shared YIN detector on a
/// sliding window and emits median-smoothed pitch readings (~43 per second).
class MicPitchStream {
  MicPitchStream({
    this.sampleRate = 44100,
    this.window = 2048,
    this.hop = 1024,
    this.options = const PitchOptions(),
    int smoothing = 5,
  }) : _smoother = PitchSmoother(smoothing);

  final int sampleRate;
  final int window;
  final int hop;
  final PitchOptions options;
  final PitchSmoother _smoother;

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _sub;
  final _controller = StreamController<PitchReading>.broadcast();
  final _pcm = StreamController<Uint8List>.broadcast(sync: true);
  late final Float32List _ring = Float32List(window);
  late final Float32List _frame = Float32List(window);
  int _write = 0; // next write index in the circular buffer
  int _filled = 0;
  int _sinceLast = 0;
  int? _carry; // odd trailing byte between chunks
  bool _running = false;

  Stream<PitchReading> get readings => _controller.stream;

  /// The raw microphone signal: mono PCM16 little-endian at [sampleRate],
  /// every chunk a whole number of samples. Listen to keep a recording.
  Stream<Uint8List> get pcm => _pcm.stream;
  bool get isRunning => _running;

  /// Requests mic permission (via `record`, which works on iOS/Android/web
  /// without extra native config) and starts streaming.
  Future<MicStartResult> start() async {
    if (_running) return MicStartResult.ok;
    final rec = _recorder ??= AudioRecorder();
    try {
      final granted = await rec.hasPermission();
      if (!granted) return MicStartResult.denied;
      final stream = await rec.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: sampleRate,
          numChannels: 1,
          // Keep the raw signal: AGC / noise suppression smear pitch.
          autoGain: false,
          echoCancel: false,
          noiseSuppress: false,
        ),
      );
      _filled = 0;
      _write = 0;
      _sinceLast = 0;
      _carry = null;
      _running = true;
      _sub = stream.listen(_onBytes, onError: (Object e) {
        debugPrint('mic stream error: $e');
      });
      return MicStartResult.ok;
    } catch (e) {
      debugPrint('mic start failed: $e');
      _running = false;
      return MicStartResult.unavailable;
    }
  }

  void _onBytes(Uint8List chunk) {
    var bytes = chunk;
    if (_carry != null) {
      bytes = Uint8List(chunk.length + 1)
        ..[0] = _carry!
        ..setRange(1, chunk.length + 1, chunk);
      _carry = null;
    }
    final usable = bytes.length & ~1;
    if (usable < bytes.length) _carry = bytes[bytes.length - 1];
    if (usable > 0 && _pcm.hasListener && !_pcm.isClosed) _pcm.add(Uint8List.sublistView(bytes, 0, usable));
    final data = ByteData.sublistView(bytes, 0, usable);
    final n = usable >> 1;
    for (var i = 0; i < n; i++) {
      final s = data.getInt16(i * 2, Endian.little) / 32768.0;
      _ring[_write] = s;
      _write = (_write + 1) % window;
      if (_filled < window) _filled++;
      _sinceLast++;
      if (_filled == window && _sinceLast >= hop) {
        _sinceLast = 0;
        _analyse();
      }
    }
  }

  void _analyse() {
    // Unroll the circular buffer (oldest sample first) into a linear frame.
    final tail = window - _write;
    _frame.setRange(0, tail, _ring, _write);
    _frame.setRange(tail, window, _ring, 0);
    final r = detectPitch(_frame, sampleRate, options);
    final smoothed = _smoother.push(r.hz);
    if (!_controller.isClosed) {
      _controller.add(
        PitchReading(
          hz: smoothed,
          rawHz: r.hz,
          rms: r.rms,
          clarity: r.clarity,
          at: DateTime.now(),
        ),
      );
    }
  }

  Future<void> stop() async {
    _running = false;
    await _sub?.cancel();
    _sub = null;
    try {
      await _recorder?.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    await stop();
    try {
      await _recorder?.dispose();
    } catch (_) {}
    _recorder = null;
    await _controller.close();
    await _pcm.close();
  }

  /// Opens the OS settings page so the user can re-enable the mic.
  static Future<void> openSettings() async {
    if (kIsWeb) return;
    try {
      await ph.openAppSettings();
    } catch (_) {}
  }
}
