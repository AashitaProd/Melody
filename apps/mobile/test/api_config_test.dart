import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/api/api_config.dart';
import 'package:songmate/api/kv_store.dart';
import 'package:songmate/state/app_store.dart';

void main() {
  test('normalizeApiBaseUrl cleans typed server addresses', () {
    expect(normalizeApiBaseUrl('  abc.trycloudflare.com/ '), 'https://abc.trycloudflare.com');
    expect(normalizeApiBaseUrl('http://192.168.1.20:8787/api'), 'http://192.168.1.20:8787');
    expect(normalizeApiBaseUrl('https://x.example.com'), 'https://x.example.com');
    expect(normalizeApiBaseUrl(''), isNull);
    expect(normalizeApiBaseUrl('ftp://x.com'), isNull);
    expect(defaultApiBaseUrl('abc.trycloudflare.com'), 'https://abc.trycloudflare.com');
  });

  test('saveApiBaseUrl stores, rejects and resets the server address', () async {
    final storage = MemoryKeyValueStore();
    final store = AppStore(
      api: ApiClient(baseUrl: 'http://localhost:8787', storage: storage),
      storage: storage,
    );
    expect(await store.saveApiBaseUrl('abc.trycloudflare.com'), 'https://abc.trycloudflare.com');
    expect(storage.values[apiBaseUrlKey], 'https://abc.trycloudflare.com');
    expect(() => store.saveApiBaseUrl('ftp://nope'), throwsFormatException);
    expect(await store.saveApiBaseUrl(null), isNull);
    expect(storage.values.containsKey(apiBaseUrlKey), isFalse);
  });
}
