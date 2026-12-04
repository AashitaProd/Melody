import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/audio/dictation.dart';
import 'package:songmate/audio/wav_player.dart';

/// A mic that "hears" loud speech whenever the test says so.
class _FakeMic implements DictationMic {
  StreamController<Uint8List>? _ctrl;
  bool allowed = true;

  void speak() {
    final b = ByteData(3200);
    for (var i = 0; i < 1600; i++) {
      b.setInt16(i * 2, i.isEven ? 8000 : -8000, Endian.little);
    }
    for (var k = 0; k < 4; k++) {
      _ctrl?.add(b.buffer.asUint8List());
    }
  }

  @override
  Future<bool> hasPermission() async => allowed;
  @override
  Future<Stream<Uint8List>> start(int sampleRate) async => (_ctrl = StreamController<Uint8List>()).stream;
  @override
  Future<void> stop() async {
    unawaited(_ctrl?.close());
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late _FakeMic mic;
  late int held;
  late int holds;

  setUp(() {
    mic = _FakeMic();
    held = 0;
    holds = 0;
    Dictation.createMic = () => mic;
    Dictation.serverCantTranscribe = false;
    Dictation.holdSounds = () {
      held++;
      holds++;
      var done = false;
      return () {
        if (done) return;
        done = true;
        held--;
      };
    };
  });
  tearDown(() {
    Dictation.createMic = RecordDictationMic.new;
    Dictation.holdSounds = WavPlayer.holdSounds;
  });

  Dictation make() => Dictation(transcribe: (_, {required contentType}) async => 'नमस्ते', onText: (_) {});

  test("the app's sounds are paused while the mic listens, and let go after Done", () async {
    final d = make();
    await d.start();
    expect(d.status, DictationStatus.recording);
    expect(held, 1);
    mic.speak();
    await Future<void>.delayed(Duration.zero);
    await d.finish();
    expect(held, 0);
    expect(holds, 1);
    d.dispose();
  });

  test('cancel, no permission and dispose let the sounds go too', () async {
    final a = make();
    await a.start();
    a.cancel();
    expect(held, 0);

    mic.allowed = false;
    final b = make();
    await b.start();
    expect(b.denied, isTrue);
    expect(held, 0);

    mic.allowed = true;
    final c = make();
    await c.start();
    expect(held, 1);
    c.dispose();
    expect(held, 0);
    a.dispose();
    b.dispose();
  });
}
