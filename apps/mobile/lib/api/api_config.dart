import 'package:flutter/foundation.dart';

/// Base URL of the SongMate API.
///
/// Override with `--dart-define=API_BASE_URL=http://192.168.1.20:8787`.
/// Defaults: the Android emulator reaches the host machine through
/// `10.0.2.2`; web, iOS simulator and desktop use `localhost`.
String defaultApiBaseUrl() {
  const fromEnv = String.fromEnvironment('API_BASE_URL');
  if (fromEnv.isNotEmpty) return fromEnv;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8787';
  }
  return 'http://localhost:8787';
}
