import 'package:flutter/foundation.dart';

/// Storage key for a server address the user typed in (Profile → Server).
const apiBaseUrlKey = 'songmate.apiBaseUrl';

/// Base URL of the SongMate API.
///
/// Precedence: a [saved] address from Profile → Server, then
/// `--dart-define=API_BASE_URL=https://…`, then the platform default: the
/// Android emulator reaches the host machine through `10.0.2.2`; web, iOS
/// simulator and desktop use `localhost`.
String defaultApiBaseUrl([String? saved]) {
  final fromUser = saved == null ? null : normalizeApiBaseUrl(saved);
  if (fromUser != null) return fromUser;
  const fromEnv = String.fromEnvironment('API_BASE_URL');
  if (fromEnv.isNotEmpty) return fromEnv;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8787';
  }
  return 'http://localhost:8787';
}

/// Cleans a typed server address: trims it, adds `https://` when no scheme is
/// given and drops any path or trailing slash. `null` when it isn't a usable
/// http(s) address.
String? normalizeApiBaseUrl(String input) {
  var s = input.trim();
  if (s.isEmpty) return null;
  if (!s.contains('://')) s = 'https://$s';
  final u = Uri.tryParse(s);
  if (u == null ||
      (u.scheme != 'http' && u.scheme != 'https') ||
      u.host.isEmpty) {
    return null;
  }
  return Uri(
    scheme: u.scheme,
    host: u.host,
    port: u.hasPort ? u.port : null,
  ).toString();
}
