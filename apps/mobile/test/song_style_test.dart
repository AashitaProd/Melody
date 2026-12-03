import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/ui/widgets/common.dart';

Map<String, dynamic> _songJson(Map<String, dynamic> extra) => {
  'id': 'song_1',
  'title': 'Khat',
  'thoughts': 'letters I never sent',
  'mood': 'sad',
  'genre': 'ghazal',
  'language': 'hindi',
  'bpm': 76,
  'key': 'A minor',
  'durationMs': 60000,
  'isDuet': false,
  'createdAt': '2026-12-01T10:00:00.000Z',
  'coverGradient': ['#FF4F81', '#9B6BFF'],
  'lines': <dynamic>[],
  'status': 'draft',
  ...extra,
};

void main() {
  test('Song reads genre style, rhythm and light, with safe defaults', () {
    final s = Song.fromJson(_songJson({'genre': 'filmiGhazal', 'rhythm': 'rupak', 'light': true}));
    expect(s.genre, Genre.filmiGhazal);
    expect(s.genre.isGhazal, isTrue);
    expect(s.rhythm, Rhythm.rupak);
    expect(s.light, isTrue);
    expect(s.toJson()['rhythm'], 'rupak');
    expect(styleLabel(s), 'Filmi ghazal · Rupak · Light');

    // An older server sends neither field; a newer one may send values this build doesn't know.
    final old = Song.fromJson(_songJson({}));
    expect(old.rhythm, Rhythm.auto);
    expect(old.light, isFalse);
    expect(styleLabel(old), 'Classical ghazal');
    final newer = Song.fromJson(_songJson({'genre': 'futureStyle', 'rhythm': 'jhaptaal'}));
    expect(newer.genre, Genre.pop);
    expect(newer.rhythm, Rhythm.auto);
  });

  test('CreateSongInput sends rhythm and light', () {
    const input = CreateSongInput(
      thoughts: 'letters',
      mood: Mood.sad,
      genre: Genre.sufiGhazal,
      language: Language.hindi,
      isDuet: false,
      tempo: Tempo.slow,
      rhythm: Rhythm.dadra,
      light: true,
    );
    expect(input.toJson(), containsPair('rhythm', 'dadra'));
    expect(input.toJson(), containsPair('light', true));
    expect(input.toJson(), containsPair('genre', 'sufiGhazal'));
    expect(genreLabel.length, Genre.values.length);
    expect(rhythmLabel.length, Rhythm.values.length);
  });
}
