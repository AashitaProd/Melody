import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Native: write WAV bytes to a temp file with a `.wav` extension (AVPlayer
/// on iOS needs the extension to recognise the format).
Future<String?> writeTempWav(Uint8List bytes, String name) async {
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$name.wav');
  await f.writeAsBytes(bytes, flush: true);
  return f.path;
}

Future<void> deleteTempWav(String path) async {
  try {
    final f = File(path);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}
