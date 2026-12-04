import 'package:flutter_test/flutter_test.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/core/ideas.dart';
import 'package:songmate/state/create_song_form.dart';

/// Plays texts one after another (100 ms apart, or (text, ms after the previous)).
({IdeaTrack track, List<({String id, String text})> kept, bool leftover}) play(List<Object> texts) {
  var n = 0;
  var at = 0;
  var track = newTrack('a');
  final kept = <({String id, String text})>[];
  var leftover = false;
  for (final x in texts) {
    final (text, gap) = x is String ? (x, 100) : x as (String, int);
    at += gap;
    final r = trackText(track, text, at, () => 'new${++n}');
    track = r.track;
    leftover = r.leftover;
    if (r.keep != null) kept.add(r.keep!);
  }
  return (track: track, kept: kept, leftover: leftover);
}

List<String> typed(String s) => [for (var i = 0; i < s.length; i++) s.substring(0, i + 1)];
List<String> erased(String s, [int to = 0]) => [for (var i = 0; i < s.length - to; i++) s.substring(0, s.length - i - 1)];

const story = 'We met on a rainy evening in Mumbai';

void main() {
  group('trackText (port of packages/shared/src/ideas.test.ts)', () {
    test('typing and small corrections stay one idea', () {
      final r = play([...typed(story), ...erased(story, 25), ...typed(story).sublist(25)]);
      expect([r.track.id, r.kept, r.leftover], ['a', isEmpty, false]);
    });

    test('typing a name and fixing it does not leave a copy behind', () {
      expect(play([...typed('kirtika'), 'kirt', 'kir', 'kirti']).kept, isEmpty);
    });

    test('clearing the box keeps the idea as it was, once', () {
      for (final wipe in [
        [''],
        erased(story),
      ]) {
        final r = play([...typed(story), ...wipe]);
        expect(r.kept, [(id: 'a', text: story)]);
        expect(r.track.id, 'new1');
        expect(r.leftover, isTrue);
      }
      expect(play([...typed('kirtika'), '']).kept, [(id: 'a', text: 'kirtika')]);
    });

    test('selecting everything and typing over it starts a new idea', () {
      final r = play([...typed(story), ...typed('Chai')]);
      expect(r.kept, [(id: 'a', text: story)]);
      expect([r.track.id, r.track.text, r.leftover], ['new1', 'Chai', false]);
    });

    test('undoing a wipe goes back to the same idea', () {
      final r = play([...typed(story), '', story]);
      expect([r.track.id, r.leftover], ['a', false]);
    });

    test('text deleted before a pause was meant to go', () {
      final r = play([...typed(story), story.substring(0, 20), ('', 5000)]);
      expect(r.kept, [(id: 'a', text: story.substring(0, 20).trim())]);
    });

    test('a new idea after a wipe is kept too when it is wiped', () {
      final r = play([...typed(story), '', ...typed('A long drive home'), '']);
      expect(r.kept, [(id: 'a', text: story), (id: 'new1', text: 'A long drive home')]);
      expect(r.track.id, 'new2');
    });

    test('pasting another text over the idea keeps the old one', () {
      const other = 'Late-night drives with you and old songs on the radio';
      final r = play([...typed(story), other]);
      expect(r.kept, [(id: 'a', text: story)]);
      expect([r.track.id, r.track.text, r.leftover], ['new1', other, false]);
      expect(play([...typed(story), other, story]).track.id, 'a'); // undo
      expect(play([...typed(story), 'Before. $story After.']).kept, isEmpty);
      expect(play([...typed(story), story.replaceFirst('rainy', 'sunny and warm')]).kept, isEmpty);
    });
  });

  group('isHindi (port of packages/shared/src/language.test.ts)', () {
    test('Hindi in Devanagari', () {
      for (final t in ['मुझे अपने पुराने दोस्तों की याद आती है', 'दिल', 'पहली बारिश और चाय, Mumbai में']) {
        expect(isHindi(t), isTrue, reason: t);
      }
    });

    test('spoken Hindi that came back in Urdu script', () {
      expect(isHindi('مجھے تمہاری یاد آتی ہے'), isTrue);
    });

    test('Hindi in English letters, as people type it', () {
      for (final t in [
        'mujhe tumhari yaad aati hai',
        'Meri maa ke liye ek gaana, unki chai aur subah ki baatein',
        'pehli baarish mein hum mile the',
        'bachpan ke dost ki yaad, school ke din',
        'Main apne ghar se bahut door hoon',
      ]) {
        expect(isHindi(t), isTrue, reason: t);
      }
    });

    test('English stays English, also with a Hindi word or name in it', () {
      for (final t in [
        '',
        'hai',
        'Missing my best friend who moved to another city',
        'Late-night drives with you and old songs on the radio',
        'Monsoon evening, chai, and the first time we met',
        'Finally believing in myself after a hard year',
        'One tab open, jab and hook, the din of the crowd, a blue hue',
        'My dil belongs to the girl I met in Mumbai last summer',
        'The main thing is to hum in the rain, par for the course, are you with me',
      ]) {
        expect(isHindi(t), isFalse, reason: t);
      }
    });
  });

  group('CreateSongForm saved shape (shared with the web)', () {
    const lyrics = SongLyrics(
      title: 'Baarish',
      lines: [LyricDraftLine(section: SectionKind.chorus, text: 'Stay with me', part: Part.female)],
    );

    test('saves the web CreateForm keys, without the view', () {
      final f = CreateSongForm()
        ..step = CreateStep.style
        ..shown = 's1'
        ..editing = 's1'
        ..setThoughts('Monsoon evening')
        ..mood = Mood.nostalgic
        ..genre = Genre.filmiGhazal
        ..rhythm = Rhythm.dadra
        ..suggestions = [const Suggestion(id: 's1', lyrics: lyrics)]
        ..older = [const Suggestion(id: 's0', lyrics: lyrics, edited: true)]
        ..askedFor = 'k'
        ..picked = 's1';
      f.toggleInstrument(Instrument.tabla);
      final j = f.toSaved(draft: {'hash': 'h', 'key': 'k1'});
      expect(j.keys.toSet(), {
        'thoughts', 'mood', 'genre', 'language', 'languagePicked', 'isDuet', 'tempo', 'rhythm', 'light', //
        'instruments', 'ownVoice', 'suggestions', 'older', 'askedFor', 'own', 'picked', 'draft',
      });
      expect(j['thoughts'], 'Monsoon evening');
      expect(j['language'], 'hindi');
      expect(j['languagePicked'], false);
      expect(j['genre'], 'filmiGhazal');
      expect(j['instruments'], ['tabla']);
      expect(j['suggestions'], [
        {
          'id': 's1',
          'lyrics': {
            'title': 'Baarish',
            'lines': [
              {'section': 'chorus', 'text': 'Stay with me', 'part': 'female'},
            ],
          },
          'edited': false,
        },
      ]);
      expect((j['older'] as List).single['edited'], true);
      expect(j['own'], isNull);
      expect(j['picked'], 's1');
      expect(j['draft'], {'hash': 'h', 'key': 'k1'});
    });

    test('reads a web-written form, and anything odd in it falls back', () {
      final f = CreateSongForm.parse({
        'thoughts': 'Pehli baarish',
        'mood': 'calm',
        'genre': 'somethingNew',
        'language': 'urdu',
        'isDuet': false,
        'tempo': 'fast',
        'rhythm': 'nope',
        'light': true,
        'instruments': ['sitar', 'kazoo', 'tabla'],
        'ownVoice': true,
        'suggestions': [
          {
            'id': 'a',
            'lyrics': {
              'title': 'T',
              'lines': [
                {'section': 'hook', 'text': 'x', 'part': 'duo'},
              ],
            },
            'edited': true,
          },
          {'id': 'broken'},
        ],
        'older': 'not a list',
        'own': {'title': 'Mine', 'lines': []},
        'picked': 'missing',
        'step': 'style',
      });
      expect(f.thoughts, 'Pehli baarish');
      expect(f.mood, Mood.calm);
      expect(f.genre, Genre.pop);
      expect(f.language, Language.urdu);
      expect(f.languagePicked, isTrue);
      expect(f.isDuet, isFalse);
      expect(f.tempo, Tempo.fast);
      expect(f.rhythm, Rhythm.auto);
      expect(f.light, isTrue);
      expect(f.instruments, [Instrument.tabla, Instrument.sitar]);
      expect(f.ownVoice, isTrue);
      expect(f.suggestions!.single.lyrics.lines.single.section, SectionKind.verse);
      expect(f.suggestions!.single.lyrics.lines.single.part, Part.both);
      expect(f.suggestions!.single.edited, isTrue);
      expect(f.older, isEmpty);
      expect(f.own!.title, 'Mine');
      expect(f.picked, isNull);
      // The view is never taken from a saved form.
      expect(f.step, CreateStep.idea);
    });

    test('round-trips', () {
      final f = CreateSongForm()
        ..setThoughts('mujhe tumhari yaad aati hai')
        ..lyrics = lyrics;
      final back = CreateSongForm.parse(f.toSaved());
      expect(back.toSaved(), {...f.toSaved(), 'languagePicked': true});
      expect(back.lyrics!.title, 'Baarish');
      expect(back.picked, ownLyrics);
    });

    test('the language follows the idea until the user picks one', () {
      final f = CreateSongForm()..language = Language.english;
      f.setThoughts('mujhe tumhari yaad aati hai');
      expect(f.language, Language.hindi);
      f
        ..language = Language.punjabi
        ..languagePicked = true
        ..setThoughts('mujhe tumhari yaad aati hai, phir se');
      expect(f.language, Language.punjabi);
    });

    test('the oldest replaced lyrics go first when it gets too large', () {
      final big = SongLyrics(
        title: 'Big',
        lines: [for (var i = 0; i < 80; i++) LyricDraftLine(section: SectionKind.verse, text: 'x' * 200, part: Part.both)],
      );
      final f = CreateSongForm()
        ..setThoughts('an idea')
        ..older = [for (var i = 0; i < 40; i++) Suggestion(id: 'o$i', lyrics: big)];
      final older = f.toSaved()['older'] as List;
      expect(older.length, lessThan(CreateSongForm.olderMax));
      expect(older.first['id'], 'o0');
    });

    test('suggestKey matches the web suggestKey', () {
      final f = CreateSongForm()..setThoughts('  Chai  ');
      expect(f.suggestKey, '{"thoughts":"Chai","mood":"romantic","genre":"pop","language":"hindi","isDuet":true}');
    });
  });
}
