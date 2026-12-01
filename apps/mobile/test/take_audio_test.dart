import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/audio/take_recorder.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';

Map<String, dynamic> _takeJson(String id, {String? audioUrl}) => {
  'id': id,
  'songId': 'song_1',
  'choice': 'female',
  'createdAt': '2026-12-01T10:00:00.000Z',
  'durationMs': 30000,
  'audioUrl': ?audioUrl,
};

Uint8List _pcm(List<int> samples) {
  final b = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    b.setInt16(i * 2, samples[i], Endian.little);
  }
  return b.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pcm16ToWav halves 44.1 kHz into a valid 22.05 kHz WAV', () {
    final wav = pcm16ToWav(_pcm([100, 300, -200, -400, 7]), 44100);
    final b = ByteData.sublistView(wav);
    expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
    expect(ascii.decode(wav.sublist(8, 12)), 'WAVE');
    expect(b.getUint32(24, Endian.little), 22050);
    expect(b.getUint32(40, Endian.little), 4); // 2 output samples, odd one dropped
    expect(wav.length, 48);
    expect(b.getInt16(44, Endian.little), 200);
    expect(b.getInt16(46, Endian.little), -300);
  });

  test('TakeRecorder keeps only captured chunks, capped to the upload limit', () async {
    final source = StreamController<Uint8List>(sync: true);
    final rec = TakeRecorder(sampleRate: 44100, maxWavBytes: 44 + 8)..attach(source.stream);
    source.add(_pcm([1, 1])); // not capturing yet
    rec.capturing = true;
    source.add(_pcm([10, 20, 30, 40, 50, 60]));
    source.add(_pcm([70, 80, 90, 100, 110, 120])); // past the cap
    final wav = await rec.encode();
    expect(wav, isNotNull);
    expect(wav!.length, 44 + 8); // 8 input samples → 4 output samples
    expect(ByteData.sublistView(wav).getInt16(44, Endian.little), 15);
    expect(rec.isEmpty, isTrue);
    expect(await rec.encode(), isNull);
    await rec.dispose();
    await source.close();
  });

  test('uploadTakeAudio PUTs the raw bytes with the audio content type', () async {
    late http.Request seen;
    final api = ApiClient(
      baseUrl: 'http://api.test',
      httpClient: MockClient((req) async {
        seen = req;
        return http.Response(jsonEncode(_takeJson('take_1', audioUrl: 'http://api.test/api/media/takes/take_1-x.wav')), 200);
      }),
    );
    await api.setToken('tok');
    final take = await api.uploadTakeAudio('take_1', Uint8List.fromList([1, 2, 3]), contentType: 'audio/wav');
    expect(seen.method, 'PUT');
    expect(seen.url.path, '/api/takes/take_1/audio');
    expect(seen.headers['Content-Type'], 'audio/wav');
    expect(seen.headers['Authorization'], 'Bearer tok');
    expect(seen.bodyBytes, [1, 2, 3]);
    expect(take.audioUrl, 'http://api.test/api/media/takes/take_1-x.wav');
  });

  group('AppStore.attachRecording', () {
    Future<AppStore> storeWith(MockClientHandler upload) async {
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          if (req.method == 'POST' && req.url.path == '/api/takes') return http.Response(jsonEncode(_takeJson('take_1')), 201);
          if (req.url.path == '/api/takes/take_1/audio') return upload(req);
          return http.Response('{}', 200); // background refreshes
        }),
      );
      final store = AppStore(api: api);
      await store.submitTake(songId: 'song_1', choice: SingChoice.female, transpose: 0, samples: const []);
      return store;
    }

    test('success stores the uploaded audioUrl', () async {
      final store = await storeWith(
        (_) async => http.Response(jsonEncode(_takeJson('take_1', audioUrl: 'http://api.test/api/media/takes/a.wav')), 200),
      );
      await store.attachRecording('take_1', Uint8List.fromList([1, 2]), mimeType: 'audio/wav');
      expect(store.uploadStateFor('take_1'), TakeUploadState.done);
      expect(store.takeById('take_1')!.audioUrl, 'http://api.test/api/media/takes/a.wav');
      expect(store.recordingFor('take_1'), isNotNull);
    });

    test('a failed upload keeps the take and the local recording', () async {
      final store = await storeWith(
        (_) async => http.Response(jsonEncode({'error': {'code': 'storage_error', 'message': 'nope'}}), 502),
      );
      await store.attachRecording('take_1', Uint8List.fromList([1, 2]), mimeType: 'audio/wav');
      expect(store.uploadStateFor('take_1'), TakeUploadState.failed);
      expect(store.takeById('take_1'), isNotNull);
      expect(store.takeById('take_1')!.audioUrl, isNull);
      expect(store.recordingFor('take_1'), isNotNull);
    });

    test('an unreachable server is a quiet failure too', () async {
      final store = await storeWith((_) async => throw http.ClientException('offline'));
      await store.attachRecording('take_1', Uint8List.fromList([1, 2]), mimeType: 'audio/wav');
      expect(store.uploadStateFor('take_1'), TakeUploadState.failed);
      expect(store.takeById('take_1'), isNotNull);
    });
  });
}
