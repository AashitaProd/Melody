import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';

Map<String, dynamic> _profileJson({String? consentAudioUrl}) => {
  'userId': 'u1',
  'lowestMidi': 52,
  'highestMidi': 76,
  'comfortLowMidi': 55,
  'comfortHighMidi': 72,
  'voiceType': 'tenor',
  'stability': 80,
  'accuracy': 70,
  'consentVerified': true,
  'consentAudioUrl': ?consentAudioUrl,
  'updatedAt': '2026-12-01T10:00:00.000Z',
};

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

const _url = 'http://api.test/api/media/consent/u1-x.wav';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('uploadConsentAudio PUTs the raw WAV with its content type and the bearer token', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'http://api.test',
      httpClient: MockClient((req) async {
        seen = req;
        return _json(_profileJson(consentAudioUrl: _url));
      }),
    );
    await api.setToken('tok');
    final saved = await api.uploadConsentAudio(Uint8List.fromList([1, 2, 3]), contentType: 'audio/wav');
    expect(seen.method, 'PUT');
    expect(seen.url.path, '/api/profile/voice/consent-audio');
    expect(seen.headers['Content-Type'], 'audio/wav');
    expect(seen.headers['Authorization'], 'Bearer tok');
    expect(seen.bodyBytes, [1, 2, 3]);
    expect(saved.consentAudioUrl, _url);
  });

  group('AppStore.attachConsentRecording', () {
    Future<AppStore> storeWith(Future<http.Response> Function(http.Request) upload) async {
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          if (req.method == 'PUT' && req.url.path == '/api/profile/voice') return _json(_profileJson());
          if (req.url.path == '/api/profile/voice/consent-audio') return upload(req);
          return _json([]); // background refreshes
        }),
      );
      final store = AppStore(api: api);
      await store.saveVoiceProfile(VoiceProfile.fromJson(_profileJson()));
      return store;
    }

    test('success stores the consentAudioUrl', () async {
      final store = await storeWith((_) async => _json(_profileJson(consentAudioUrl: _url)));
      await store.attachConsentRecording(Uint8List.fromList([1, 2]), mimeType: 'audio/wav');
      expect(store.consentUploadState, TakeUploadState.done);
      expect(store.profile!.consentAudioUrl, _url);
    });

    test('a failed upload keeps the profile and can be retried', () async {
      var calls = 0;
      final store = await storeWith((_) async {
        calls++;
        return calls == 1
            ? _json({
                'error': {'code': 'storage_error', 'message': 'nope'},
              }, 502)
            : _json(_profileJson(consentAudioUrl: _url));
      });
      await store.attachConsentRecording(Uint8List.fromList([1, 2]), mimeType: 'audio/wav');
      expect(store.consentUploadState, TakeUploadState.failed);
      expect(store.profile, isNotNull);
      expect(store.profile!.consentAudioUrl, isNull);

      await store.retryConsentUpload();
      expect(calls, 2);
      expect(store.consentUploadState, TakeUploadState.done);
      expect(store.profile!.consentAudioUrl, _url);
    });

    test('409 no_voice_profile is not offered for retry', () async {
      final store = await storeWith(
        (_) async => _json({
          'error': {'code': 'no_voice_profile', 'message': 'Take the voice test first'},
        }, 409),
      );
      await store.attachConsentRecording(Uint8List.fromList([1, 2]), mimeType: 'audio/wav');
      expect(store.consentUploadState, isNull);
    });
  });
}
