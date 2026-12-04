import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/api/kv_store.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/create_song_form.dart';
import 'package:songmate/state/ideas_store.dart';

http.Response _json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

/// `/api/ideas` as the API answers it (see `checkIdeaSave` in apps/api/src/repo.ts).
class FakeIdeasServer {
  final ideas = <String, Map<String, dynamic>>{};
  final log = <String>[];

  /// Answers the next PUT with this status instead.
  int? failNextPut;

  late final client = MockClient((req) async {
    log.add('${req.method} ${req.url.path}');
    if (req.headers['Authorization'] == null) {
      return _json({
        'error': {'code': 'sign_in_required', 'message': 'Sign in.'},
      }, 403);
    }
    final path = req.url.path;
    if (req.method == 'GET' && path == '/api/ideas') return _json(ideas.values.toList());
    final id = path.split('/').last;
    if (req.method == 'DELETE') {
      ideas.remove(id);
      return http.Response('', 204);
    }
    if (req.method == 'PUT') {
      final fail = failNextPut;
      if (fail != null) {
        failNextPut = null;
        return _json({
          'error': {'code': fail == 413 ? 'idea_too_large' : 'internal', 'message': 'No.'},
        }, fail);
      }
      final b = jsonDecode(req.body) as Map<String, dynamic>;
      final stored = ideas[id];
      final base = b['baseUpdatedAt'] as String?;
      final next = {'id': id, 'form': b['form'], 'songId': b['songId'], 'createdAt': b['createdAt'], 'updatedAt': b['updatedAt']};
      final repeat = stored != null && stored['updatedAt'] == next['updatedAt'] && jsonEncode(stored['form']) == jsonEncode(next['form']);
      if (repeat) return _json(stored);
      final ok = stored == null ? base == null : stored['updatedAt'] == base;
      if (!ok) {
        return _json({
          'error': {'code': 'idea_changed', 'message': 'This idea was changed somewhere else.'},
        }, 409);
      }
      ideas[id] = {...next, 'createdAt': stored?['createdAt'] ?? next['createdAt']};
      return _json(ideas[id]);
    }
    return _json({
      'error': {'code': 'not_found', 'message': 'No route'},
    }, 404);
  });
}

Map<String, dynamic> form(String thoughts) => (CreateSongForm()..setThoughts(thoughts)).toSaved();

void main() {
  late FakeIdeasServer server;
  late MemoryKeyValueStore storage;
  late ApiClient api;

  IdeasStore make() {
    final s = IdeasStore(api: api, storage: storage);
    addTearDown(s.dispose);
    return s;
  }

  setUp(() {
    server = FakeIdeasServer();
    storage = MemoryKeyValueStore();
    api = ApiClient(baseUrl: 'http://api.test', httpClient: server.client);
  });

  test('a guest keeps ideas on the device only, and gets them back after a restart', () async {
    final ideas = make();
    await ideas.init();
    final r = ideas.saveIdea(newIdeaId(), form('Rain in Mumbai'), null);
    expect(ideas.statusOf(r.id), SaveStatus.device);
    await ideas.syncNow();
    await ideas.idle;
    expect(server.log, isEmpty);

    final again = make();
    await again.init();
    expect(again.ideas.single.form['thoughts'], 'Rain in Mumbai');
  });

  test('signing in takes the guest ideas along and saves them to the account', () async {
    final ideas = make();
    await ideas.init();
    final a = ideas.saveIdea(newIdeaId(), form('First'), null);
    final b = ideas.saveIdea(newIdeaId(), form('Second'), null);
    ideas.setOpen(b.id);

    await api.setToken('token-of-user-1');
    await ideas.signedIn('u1');
    expect(ideas.owner, 'u1');
    expect(ideas.statusOf(a.id), SaveStatus.saving);
    await ideas.syncNow();
    expect(server.ideas.keys, unorderedEquals([a.id, b.id]));
    expect(ideas.statusOf(a.id), SaveStatus.account);
    expect(ideas.ideas.map((i) => i.form['thoughts']), unorderedEquals(['First', 'Second']));
    await ideas.idle;
    // The guest's copies are gone; only the open idea stays on the device for the account.
    expect(storage.values[IdeasStore.localsKey(IdeasStore.guest)], isNull);
    final kept = jsonDecode(storage.values[IdeasStore.localsKey('u1')]!) as List;
    expect(kept.map((r) => r['id']), [b.id]);
    expect(ideas.openIdeaId, b.id);
  });

  test('a change saved over a version changed elsewhere keeps both', () async {
    await api.setToken('token-of-user-1');
    final ideas = make();
    await ideas.init();
    await ideas.signedIn('u1');
    final a = ideas.saveIdea(newIdeaId(), form('Mine'), null);
    await ideas.syncNow();
    final v1 = server.ideas[a.id]!['updatedAt'] as String;
    // Another device saves a newer version.
    server.ideas[a.id] = {...server.ideas[a.id]!, 'form': form('Theirs'), 'updatedAt': '2099-01-01T00:00:00.000Z'};

    final edited = ideas.saveIdea(a.id, form('Mine, edited'), v1);
    expect(edited.id, a.id);
    await ideas.syncNow();
    final copy = ideas.currentId(a.id);
    expect(copy, isNot(a.id));
    expect(server.ideas[a.id]!['form']['thoughts'], 'Theirs');
    expect(server.ideas[copy]!['form']['thoughts'], 'Mine, edited');
    expect(ideas.ideas.map((i) => i.form['thoughts']), unorderedEquals(['Theirs', 'Mine, edited']));
  });

  test('ideas from another device show up; deleted ones go', () async {
    await api.setToken('token-of-user-1');
    server.ideas['11111111-1111-4111-8111-111111111111'] = {
      'id': '11111111-1111-4111-8111-111111111111',
      'form': {'thoughts': 'Written on the web', 'mood': 'happy', 'unknownKey': 1},
      'songId': 'song-1',
      'createdAt': '2026-12-01T10:00:00.000Z',
      'updatedAt': '2026-12-01T10:00:00.000Z',
    };
    final ideas = make();
    await ideas.init();
    await ideas.signedIn('u1');
    expect(ideas.loading, isTrue);
    await ideas.syncNow();
    expect(ideas.loading, isFalse);
    final web = ideas.ideas.single;
    expect(web.songId, 'song-1');
    expect(CreateSongForm.parse(web.form).thoughts, 'Written on the web');

    ideas.deleteIdea(web.id);
    expect(ideas.ideas, isEmpty);
    await ideas.syncNow();
    expect(server.ideas, isEmpty);
    expect(server.log, contains('DELETE /api/ideas/${web.id}'));
  });

  test('a version the server refuses as too large is not sent again', () async {
    await api.setToken('token-of-user-1');
    final ideas = make();
    await ideas.init();
    await ideas.signedIn('u1');
    await ideas.syncNow();
    server.failNextPut = 413;
    final a = ideas.saveIdea(newIdeaId(), form('Huge'), null);
    await ideas.syncNow();
    expect(ideas.statusOf(a.id), SaveStatus.device);
    final puts = server.log.where((l) => l.startsWith('PUT')).length;
    await ideas.syncNow();
    expect(server.log.where((l) => l.startsWith('PUT')).length, puts);
  });

  test('signing out keeps only what the account does not have yet', () async {
    await api.setToken('token-of-user-1');
    final ideas = make();
    await ideas.init();
    await ideas.signedIn('u1');
    final saved = ideas.saveIdea(newIdeaId(), form('Saved'), null);
    await ideas.syncNow();
    server.failNextPut = 500;
    final unsent = ideas.saveIdea(newIdeaId(), form('Not sent yet'), null);
    ideas.setOpen(saved.id);
    await ideas.syncNow();
    expect(ideas.statusOf(unsent.id), SaveStatus.device);

    await api.setToken(null);
    await ideas.signedOut();
    await ideas.idle;
    expect(ideas.owner, IdeasStore.guest);
    expect(ideas.ideas, isEmpty);
    final kept = jsonDecode(storage.values[IdeasStore.localsKey('u1')]!) as List;
    expect(kept.map((r) => r['id']), [unsent.id]);
  });

  group('CreateIdea', () {
    Future<CreateIdea> open() async {
      final ideas = make();
      await ideas.init();
      final idea = CreateIdea(ideas);
      addTearDown(idea.dispose);
      return idea;
    }

    void type(CreateIdea idea, String text) {
      for (var i = 1; i <= text.length; i++) {
        idea.setThoughts(text.substring(0, i));
      }
    }

    test('every change is saved; wiping the text starts a new idea and keeps the old one', () async {
      final idea = await open();
      type(idea, 'We met on a rainy evening in Mumbai');
      final first = idea.id;
      expect(idea.ideas.ideas.single.form['thoughts'], 'We met on a rainy evening in Mumbai');
      idea.update((f) => f.mood = Mood.happy);
      expect(idea.ideas.getIdea(first)!.form['mood'], 'happy');

      idea.setThoughts('');
      type(idea, 'Chai at dawn');
      expect(idea.id, isNot(first));
      expect(idea.ideas.ideas.map((i) => i.form['thoughts']), unorderedEquals(['Chai at dawn', 'We met on a rainy evening in Mumbai']));
      // The new idea keeps the choices.
      expect(idea.form.mood, Mood.happy);
    });

    test('opens an idea from the history, and a new idea starts empty', () async {
      final idea = await open();
      type(idea, 'An old idea');
      final old = idea.id;
      idea.newIdea();
      expect(idea.form.thoughts, '');
      expect(idea.id, isNot(old));
      final gen = idea.generation;
      expect(idea.openIdea(old), isTrue);
      expect(idea.form.thoughts, 'An old idea');
      expect(idea.generation, greaterThan(gen));
      expect(idea.openIdea('nope'), isFalse);
    });

    test('the open idea comes back after a restart', () async {
      final idea = await open();
      type(idea, 'Keep me open');
      await idea.ideas.idle;
      final again = await open();
      expect(again.form.thoughts, 'Keep me open');
      expect(again.id, idea.id);
    });

    test('making a song marks the idea, and the draft key is saved with it', () async {
      final idea = await open();
      type(idea, 'A song idea');
      final key = idea.keyFor('body');
      expect(idea.keyFor('body'), key);
      expect(idea.keyFor('another body'), isNot(key));
      final id = idea.id;
      idea
        ..markSong('song-9')
        ..newIdea();
      expect(idea.ideas.getIdea(id)!.songId, 'song-9');
      expect(idea.ideas.openIdeaId, isNull);
    });

    test('deleting the open idea starts a new one', () async {
      final idea = await open();
      type(idea, 'Delete me please');
      final id = idea.id;
      idea.removeIdea(id);
      expect(idea.ideas.ideas, isEmpty);
      expect(idea.form.thoughts, '');
      expect(idea.id, isNot(id));
    });
  });
}
