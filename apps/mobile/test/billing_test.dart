import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/core/core.dart';
import 'package:songmate/state/app_store.dart';

const _input = CreateSongInput(
  thoughts: 'Monsoon evening and chai',
  mood: Mood.romantic,
  genre: Genre.pop,
  language: Language.english,
  isDuet: true,
  tempo: Tempo.medium,
);

Map<String, dynamic> _user() => {
  'id': 'u1',
  'email': null,
  'displayName': 'Guest',
  'plan': 'free',
  'songCredits': 0,
  'streakDays': 0,
  'isGuest': true,
};

Map<String, dynamic> _billing({required bool enabled, int credits = 0, bool? canCreate}) => {
  'plan': 'free',
  'enabled': enabled,
  'songCredits': credits,
  'unlimited': !enabled,
  'songCost': enabled ? 1 : 0,
  'canCreateSong': canCreate ?? (!enabled || credits > 0),
  'dailyFreeCredits': 3,
  'creditsResetAt': '2026-12-02T00:00:00.000Z',
};

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

void main() {
  group('BillingInfo', () {
    test('parses billing from /api/me', () {
      final me = MeResponse.fromJson({'user': _user(), 'voiceProfile': null, 'billing': _billing(enabled: true, credits: 2)});
      final b = me.billing!;
      expect(b.enabled, isTrue);
      expect(b.songCredits, 2);
      expect(b.canCreateSong, isTrue);
      expect(b.songCost, 1);
      expect(b.creditsResetAt, DateTime.utc(2026, 12, 2).toLocal());
    });

    test('billing is optional, and a missing `enabled` means everything is free', () {
      expect(MeResponse.fromJson({'user': _user(), 'voiceProfile': null}).billing, isNull);
      final b = BillingInfo.fromJson({'plan': 'free', 'songCredits': 0, 'canCreateSong': false, 'songCost': 1});
      expect(b.enabled, isFalse);
      expect(b.canCreateSong, isTrue);
      expect(b.songCost, 0);
      expect(b.unlimited, isTrue);
    });

    test('formatResetTime is local and relative', () {
      final now = DateTime(2026, 12, 1, 20, 0);
      expect(formatResetTime(DateTime(2026, 12, 1, 23, 5), now: now), '11:05 PM');
      expect(formatResetTime(DateTime(2026, 12, 2, 5, 30), now: now), 'tomorrow 5:30 AM');
      expect(formatResetTime(DateTime(2026, 12, 4, 0, 0), now: now), 'Fri 12:00 AM');
    });

    test('newIdempotencyKey makes distinct UUID v4s', () {
      final a = newIdempotencyKey();
      expect(a, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(newIdempotencyKey(), isNot(a));
    });
  });

  group('ApiClient.draftSong', () {
    test('sends the Idempotency-Key and reuses it when the connection drops', () async {
      final keys = <String?>[];
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          keys.add(req.headers['Idempotency-Key']);
          if (keys.length == 1) throw http.ClientException('connection reset');
          return _json(mockSongs[1].toJson(), 201);
        }),
      );
      final song = await api.draftSong(_input, idempotencyKey: 'key-1');
      expect(song.id, mockSongs[1].id);
      expect(keys, ['key-1', 'key-1']);
    });

    test('generates a key when none is given', () async {
      String? key;
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          key = req.headers['Idempotency-Key'];
          return _json(mockSongs[1].toJson(), 201);
        }),
      );
      await api.draftSong(_input);
      expect(key, isNotNull);
      expect(key, isNotEmpty);
    });

    test('maps 402 to a clear out-of-credits error without an upgrade pitch', () async {
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient(
          (_) async => _json({
            'error': {
              'code': 'out_of_credits',
              'message': "You've used your free song credits for today. New ones arrive at midnight UTC, or upgrade to Pro.",
              'details': _billing(enabled: true),
            },
          }, 402),
        ),
      );
      await expectLater(
        api.draftSong(_input),
        throwsA(
          isA<ApiException>()
              .having((e) => e.isOutOfCredits, 'isOutOfCredits', isTrue)
              .having((e) => e.status, 'status', 402)
              .having((e) => e.userMessage, 'userMessage', startsWith("You've used today's free songs. New ones arrive "))
              .having((e) => e.userMessage, 'userMessage', isNot(contains('Pro'))),
        ),
      );
    });
  });

  group('AppStore billing', () {
    AppStore storeWith(Map<String, dynamic>? billing, {http.Response Function()? draft, void Function()? onMe}) {
      final api = ApiClient(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          if (req.url.path == '/api/me') {
            onMe?.call();
            return _json({'user': _user(), 'voiceProfile': null, 'billing': ?billing});
          }
          if (req.url.path == '/api/songs/draft') return draft!();
          return _json([]);
        }),
      );
      return AppStore(api: api);
    }

    test('billing off: free, nothing blocked, no plan UI', () async {
      final store = storeWith(_billing(enabled: false));
      await store.loadMe();
      expect(store.billingEnabled, isFalse);
      expect(store.canCreateSong, isTrue);
      expect(store.outOfCredits, isFalse);
    });

    test('older server without billing is treated as billing off', () async {
      final store = storeWith(null);
      await store.loadMe();
      expect(store.billing, isNull);
      expect(store.billingEnabled, isFalse);
      expect(store.canCreateSong, isTrue);
      expect(store.plan, 'free');
    });

    test('billing on with no credits left blocks creating', () async {
      final store = storeWith(_billing(enabled: true, credits: 0));
      await store.loadMe();
      expect(store.billingEnabled, isTrue);
      expect(store.canCreateSong, isFalse);
      expect(store.outOfCredits, isTrue);
    });

    test('a 402 reloads the account, then rethrows', () async {
      var meCalls = 0;
      final store = storeWith(
        _billing(enabled: true, credits: 0),
        onMe: () => meCalls++,
        draft: () => _json({
          'error': {'code': 'out_of_credits', 'message': 'out', 'details': _billing(enabled: true)},
        }, 402),
      );
      await expectLater(
        store.createDraft(_input, idempotencyKey: 'k'),
        throwsA(isA<ApiException>().having((e) => e.isOutOfCredits, 'isOutOfCredits', isTrue)),
      );
      expect(meCalls, 1);
      expect(store.outOfCredits, isTrue);
    });
  });
}
