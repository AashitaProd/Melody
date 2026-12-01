import 'dart:typed_data';

/// Web: no file system; the caller falls back to an in-memory BytesSource.
Future<String?> writeTempWav(Uint8List bytes, String name) async => null;

Future<void> deleteTempWav(String path) async {}
