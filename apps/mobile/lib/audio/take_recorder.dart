import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// Keeps the microphone signal of a take so it can be played back and
/// uploaded (`PUT /api/takes/:id/audio`).
///
/// The mic streams mono PCM16 at 44.1 kHz for pitch detection; this collects
/// it while [capturing] and [encode]s it as a 22.05 kHz mono 16-bit WAV
/// (`audio/wav`, ~43 KB/s), which keeps a whole song well under the API's
/// 20 MB default upload limit.
class TakeRecorder {
  TakeRecorder({required this.sampleRate, this.maxWavBytes = defaultMaxWavBytes});

  /// The API's default `MAX_AUDIO_MB` (20 MB).
  static const defaultMaxWavBytes = 20 * 1024 * 1024;
  static const contentType = 'audio/wav';

  /// Sample rate of the incoming PCM.
  final int sampleRate;

  /// Capture stops growing once the encoded WAV would reach this size.
  final int maxWavBytes;

  final _buf = BytesBuilder();
  StreamSubscription<Uint8List>? _sub;

  /// Only chunks that arrive while this is true are kept (e.g. while playing).
  bool capturing = false;

  int get _maxPcmBytes => (maxWavBytes - 44) * _decimation(sampleRate);

  /// Pairs of samples are averaged down when the input is above 32 kHz.
  static int _decimation(int rate) => rate > 32000 ? 2 : 1;

  bool get isEmpty => _buf.isEmpty;

  /// Starts listening to [pcm] (mono PCM16 LE, whole samples per chunk).
  void attach(Stream<Uint8List> pcm) {
    _sub?.cancel();
    _sub = pcm.listen((chunk) {
      if (!capturing) return;
      final room = _maxPcmBytes - _buf.length;
      if (room <= 0) return;
      _buf.add(chunk.length <= room ? chunk : Uint8List.sublistView(chunk, 0, room & ~1));
    });
  }

  void clear() => _buf.clear();

  /// The captured audio as WAV bytes (null when nothing was captured).
  /// Clears the buffer. Encoding runs off the UI thread where possible.
  Future<Uint8List?> encode() async {
    if (_buf.length < 2) {
      _buf.clear();
      return null;
    }
    final pcm = _buf.takeBytes();
    return compute(_encodeWav, (pcm: pcm, rate: sampleRate));
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    _buf.clear();
  }
}

Uint8List _encodeWav(({Uint8List pcm, int rate}) a) => pcm16ToWav(a.pcm, a.rate);

/// Mono PCM16 LE → 16-bit mono WAV; inputs above 32 kHz are halved
/// (averaging sample pairs, a cheap low-pass) to save upload size.
Uint8List pcm16ToWav(Uint8List pcm, int sampleRate) {
  final input = ByteData.sublistView(pcm);
  final n = pcm.length >> 1;
  final step = TakeRecorder._decimation(sampleRate);
  final outRate = sampleRate ~/ step;
  final outN = n ~/ step;
  final dataLen = outN * 2;
  final b = ByteData(44 + dataLen);
  void str(int o, String s) {
    for (var i = 0; i < s.length; i++) {
      b.setUint8(o + i, s.codeUnitAt(i));
    }
  }

  str(0, 'RIFF');
  b.setUint32(4, 36 + dataLen, Endian.little);
  str(8, 'WAVE');
  str(12, 'fmt ');
  b.setUint32(16, 16, Endian.little); // PCM chunk size
  b.setUint16(20, 1, Endian.little); // PCM
  b.setUint16(22, 1, Endian.little); // mono
  b.setUint32(24, outRate, Endian.little);
  b.setUint32(28, outRate * 2, Endian.little); // byte rate
  b.setUint16(32, 2, Endian.little); // block align
  b.setUint16(34, 16, Endian.little); // bits per sample
  str(36, 'data');
  b.setUint32(40, dataLen, Endian.little);
  for (var i = 0; i < outN; i++) {
    var sum = 0;
    for (var k = 0; k < step; k++) {
      sum += input.getInt16((i * step + k) * 2, Endian.little);
    }
    b.setInt16(44 + i * 2, sum ~/ step, Endian.little);
  }
  return b.buffer.asUint8List();
}
