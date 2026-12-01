import 'package:shared_preferences/shared_preferences.dart';

/// Tiny persisted key/value store (auth token, onboarding flag).
abstract class KeyValueStore {
  Future<String?> get(String key);

  /// Writes [value]; `null` removes the key.
  Future<void> set(String key, String? value);
}

/// In-memory store for tests.
class MemoryKeyValueStore implements KeyValueStore {
  MemoryKeyValueStore([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;

  @override
  Future<String?> get(String key) async => values[key];

  @override
  Future<void> set(String key, String? value) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}

/// `shared_preferences`-backed store used by the app.
class PrefsKeyValueStore implements KeyValueStore {
  Future<SharedPreferences>? _prefs;

  Future<SharedPreferences> get _p => _prefs ??= SharedPreferences.getInstance();

  @override
  Future<String?> get(String key) async {
    try {
      return (await _p).getString(key);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> set(String key, String? value) async {
    try {
      final p = await _p;
      if (value == null) {
        await p.remove(key);
      } else {
        await p.setString(key, value);
      }
    } catch (_) {
      // Persistence is best effort; the in-memory session still works.
    }
  }
}
