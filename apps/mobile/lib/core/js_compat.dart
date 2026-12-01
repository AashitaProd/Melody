// Small helpers that reproduce JavaScript number semantics, so the Dart port
// gives bit-for-bit the same results as @songmate/shared.

/// JavaScript `Math.round`: halves round towards +Infinity
/// (Dart's `round()` rounds halves away from zero, so -2.5 would differ).
int jsRound(num x) => (x + 0.5).floor();

/// JavaScript `x | 0`: truncate to a signed 32-bit integer.
int toInt32(int x) {
  // Written with plain arithmetic so it behaves the same on the web (where
  // Dart ints are JS doubles) and on native 64-bit ints.
  final u = x % 4294967296;
  return u >= 2147483648 ? u - 4294967296 : u;
}

/// `new Date().toISOString()`: UTC, millisecond precision, trailing Z.
String isoNow([DateTime? at]) {
  final d = (at ?? DateTime.now()).toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  final ms = d.millisecond.toString().padLeft(3, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}'
      'T${two(d.hour)}:${two(d.minute)}:${two(d.second)}.${ms}Z';
}
