import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/ui/widgets/version_picker.dart';

import 'song_fixtures.dart';

VoiceProfile _profile(VoiceType t) => VoiceProfile(
  userId: 'u1',
  lowestMidi: 45,
  highestMidi: 70,
  comfortLowMidi: 48,
  comfortHighMidi: 67,
  voiceType: t,
  stability: 70,
  accuracy: 70,
  consentVerified: true,
  updatedAt: '2026-12-01T00:00:00.000Z',
);

void main() {
  group('singVersionsFor', () {
    test('a duet offers the male part, the female part and both, all in the original key', () {
      final v = singVersionsFor(catalogSong(isDuet: true, parts: [Part.male, Part.female]));
      expect(v.map((x) => x.choice), [SingChoice.male, SingChoice.female, SingChoice.both]);
      expect(v.map((x) => x.transpose), [0, 0, 0]);
    });

    test('"Both parts" means every line, even when no line is marked both', () {
      final song = catalogSong(isDuet: true, parts: [Part.male, Part.female]);
      expect(linesForChoice(song.lines, SingChoice.both), hasLength(song.lines.length));
      expect(linesForChoice(song.lines, SingChoice.male), hasLength(1));
    });

    test('a male solo: the original as is, the female version 5 semitones up', () {
      final v = singVersionsFor(catalogSong(parts: [Part.male, Part.male, Part.female]));
      expect(v, hasLength(2));
      expect(v[0].original, isTrue);
      expect(v[0].voice, Part.male);
      expect(v[0].choice, SingChoice.solo);
      expect(v[0].transpose, 0);
      expect(v[1].voice, Part.female);
      expect(v[1].choice, SingChoice.solo);
      expect(v[1].transpose, 5);
    });

    test('a female solo: the original as is, the male version 5 semitones down', () {
      final v = singVersionsFor(catalogSong(parts: [Part.female, Part.female, Part.male]));
      expect(v[0].voice, Part.female);
      expect(v[0].transpose, 0);
      expect(v[1].voice, Part.male);
      expect(v[1].transpose, -5);
    });
  });

  group('soloSingerOf', () {
    test('goes by the majority of male / female lines', () {
      expect(soloSingerOf(catalogSong(parts: [Part.female, Part.both, Part.both])), Part.female);
      expect(soloSingerOf(catalogSong(parts: [Part.male, Part.female, Part.male])), Part.male);
    });

    test('on a tie, by which vocal track exists', () {
      final femaleOnly = catalogSong(parts: [Part.both], audio: {'instrumental': '/i.mp3', 'femaleVocal': '/f.mp3'});
      expect(soloSingerOf(femaleOnly), Part.female);
      final maleOnly = catalogSong(parts: [Part.both], audio: {'instrumental': '/i.mp3', 'maleVocal': '/m.mp3'});
      expect(soloSingerOf(maleOnly), Part.male);
    });

    test('male when nothing tells', () {
      expect(soloSingerOf(catalogSong()), Part.male);
    });
  });

  group('defaultVersionFor', () {
    test('the original without a voice profile', () {
      final s = catalogSong(parts: [Part.male]);
      expect(defaultVersionFor(s, null).transpose, 0);
      expect(defaultVersionFor(catalogSong(isDuet: true), null).choice, SingChoice.male);
    });

    test("the version for the user's voice type", () {
      final maleSolo = catalogSong(parts: [Part.male]);
      expect(defaultVersionFor(maleSolo, _profile(VoiceType.soprano)).transpose, 5);
      expect(defaultVersionFor(maleSolo, _profile(VoiceType.baritone)).transpose, 0);
      final femaleSolo = catalogSong(parts: [Part.female]);
      expect(defaultVersionFor(femaleSolo, _profile(VoiceType.tenor)).transpose, -5);
      final duet = catalogSong(isDuet: true, parts: [Part.male, Part.female]);
      expect(defaultVersionFor(duet, _profile(VoiceType.alto)).choice, SingChoice.female);
    });
  });
}
