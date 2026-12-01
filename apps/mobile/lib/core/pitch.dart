// Dart port of packages/shared/src/pitch.ts.
//
// YIN pitch detection (de Cheveigné & Kawahara, 2002), tuned for singing voice.
// Uses Float32List buffers exactly like the TS version (Float32Array).
import 'dart:math' as math;
import 'dart:typed_data';

class PitchOptions {
  /// Lower = stricter. 0.10–0.20 works well for voice.
  final double threshold;
  final double minHz;
  final double maxHz;

  /// RMS below this is treated as silence.
  final double silenceRms;

  const PitchOptions({
    this.threshold = 0.15,
    this.minHz = 70,
    this.maxHz = 1100,
    this.silenceRms = 0.01,
  });
}

class PitchResult {
  final double? hz;

  /// 0..1, higher = more confident.
  final double clarity;
  final double rms;
  const PitchResult({required this.hz, required this.clarity, required this.rms});
}

double rms(List<double> buf) {
  var sum = 0.0;
  for (var i = 0; i < buf.length; i++) {
    sum += buf[i] * buf[i];
  }
  return math.sqrt(sum / buf.length);
}

PitchResult detectPitch(
  Float32List buf,
  num sampleRate, [
  PitchOptions opts = const PitchOptions(),
]) {
  final threshold = opts.threshold;
  final minHz = opts.minHz;
  final maxHz = opts.maxHz;

  final level = rms(buf);
  if (level < opts.silenceRms) {
    return PitchResult(hz: null, clarity: 0, rms: level);
  }

  final maxTau = math.min((sampleRate / minHz).floor(), (buf.length / 2).floor());
  final minTau = math.max(2, (sampleRate / maxHz).floor());
  final w = buf.length - maxTau;
  if (w <= 0) return PitchResult(hz: null, clarity: 0, rms: level);

  // Difference function
  final d = Float32List(maxTau + 1);
  for (var tau = 1; tau <= maxTau; tau++) {
    var sum = 0.0;
    for (var i = 0; i < w; i++) {
      final delta = buf[i] - buf[i + tau];
      sum += delta * delta;
    }
    d[tau] = sum;
  }

  // Cumulative mean normalised difference
  final cmnd = Float32List(maxTau + 1);
  cmnd[0] = 1;
  var running = 0.0;
  for (var tau = 1; tau <= maxTau; tau++) {
    running += d[tau];
    cmnd[tau] = running == 0 ? 1 : (d[tau] * tau) / running;
  }

  // Absolute threshold: first dip below threshold, then walk to its local minimum
  var tauEst = -1;
  for (var tau = minTau; tau <= maxTau; tau++) {
    if (cmnd[tau] < threshold) {
      while (tau + 1 <= maxTau && cmnd[tau + 1] < cmnd[tau]) {
        tau++;
      }
      tauEst = tau;
      break;
    }
  }
  if (tauEst == -1) return PitchResult(hz: null, clarity: 0, rms: level);

  // Parabolic interpolation for sub-sample accuracy
  double better = tauEst.toDouble();
  if (tauEst > 1 && tauEst < maxTau) {
    final s0 = cmnd[tauEst - 1];
    final s1 = cmnd[tauEst];
    final s2 = cmnd[tauEst + 1];
    final denom = 2 * (2 * s1 - s2 - s0);
    if (denom != 0) better = tauEst + (s2 - s0) / denom;
  }

  final hz = sampleRate / better;
  if (hz < minHz || hz > maxHz) {
    return PitchResult(hz: null, clarity: 0, rms: level);
  }
  return PitchResult(hz: hz, clarity: 1 - cmnd[tauEst], rms: level);
}

/// Median smoothing over the last few readings to remove octave jumps/jitter.
class PitchSmoother {
  final int size;
  List<double> _history = [];

  PitchSmoother([this.size = 5]);

  double? push(double? hz) {
    if (hz == null) {
      _history = [];
      return null;
    }
    _history.add(hz);
    if (_history.length > size) _history.removeAt(0);
    final sorted = [..._history]..sort();
    return sorted[(sorted.length / 2).floor()];
  }
}
