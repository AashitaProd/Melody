import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:songmate/api/api_client.dart';
import 'package:songmate/api/kv_store.dart';

Map<String, dynamic> _user(String id, {bool guest = true}) => {
  'id': id,
  'email': guest ? null : 'a@b.co',
  'displayName': guest ? 'Guest' : 'A',
  'plan': 'free',
  'songCredits': 3,
  'streakDays': 0,
  'isGuest': guest,
};

http.Response _json(Object body, [int status = 200]) => http.Response(jsonEncode(body), status);

/// A server that makes guests g1, g2, … and records who called what.
class _Server {
  final calls = <String>[];
  var guests = 0;
  var guestStatus = 201;
  final revoked = <String>{};

  late final client = MockClient((req) async {
    final auth = req.headers['Authorization']?.replaceFirst('Bearer ', '') ?? '-';
    calls.add('${req.method} ${req.url.path} $auth');
    if (revoked.contains(auth)) {
      return _json({'error': {'code': 'invalid_token', 'message': 'expired'}}, 401);
    }
    switch (req.url.path) {
      case '/api/auth/guest':
        if (guestStatus != 201) return _json({'error': {'code': 'too_many_guests', 'message': 'later'}}, guestStatus);
        guests++;
        return _json({'token': 'g$guests', 'user': _user('guest-$guests')}, 201);
      case '/api/auth/signup':
        return _json({'token': 'acct', 'user': _user('acct', guest: false)}, 201);
      case '/api/auth/login':
        return _json({'token': 'acct', 'user': _user('acct', guest: false)});
      case '/api/auth/logout':
        return http.Response('', 204);
      default:
        return _json({'ok': true});
    }
  });
}

void main() {
  late _Server server;
  late MemoryKeyValueStore storage;

  ApiClient client() => ApiClient(baseUrl: 'http://x', httpClient: server.client, storage: storage, deviceGuest: true);

  setUp(() {
    server = _Server();
    storage = MemoryKeyValueStore();
  });

  test('the first call makes one guest for this device and keeps it across restarts', () async {
    final api = client();
    await api.init();
    await Future.wait([api.health(), api.health()]);
    expect(server.guests, 1);
    expect(server.calls.where((c) => c.startsWith('GET')), ['GET /health g1', 'GET /health g1']);
    expect(api.hasToken, isFalse, reason: 'a guest is not signed in');
    expect(storage.values[ApiClient.guestTokenKey], 'g1');
    expect(storage.values.containsKey(ApiClient.tokenKey), isFalse);

    final again = client();
    await again.init();
    await again.health();
    expect(server.guests, 1);
    expect(server.calls.last, 'GET /health g1');
  });

  test('signing up as the guest makes it the account; signing out starts a new guest', () async {
    final api = client();
    await api.init();
    await api.health();
    await api.signup(email: 'a@b.co', password: 'secret123');
    expect(server.calls.last, 'POST /api/auth/signup g1');
    expect(api.hasToken, isTrue);
    expect(api.guestToken, isNull, reason: 'the guest became the account');

    await api.logout();
    expect(server.calls.last, 'POST /api/auth/logout acct');
    expect(api.hasToken, isFalse);
    await api.health();
    expect(server.guests, 2);
    expect(server.calls.last, 'GET /health g2');
  });

  test('signing in elsewhere keeps the guest, and signing out goes back to it', () async {
    final api = client();
    await api.init();
    await api.health();
    await api.login(email: 'a@b.co', password: 'secret123');
    expect(api.guestToken, 'g1');
    await api.health();
    expect(server.calls.last, 'GET /health acct');
    await api.logout();
    await api.health();
    expect(server.guests, 1);
    expect(server.calls.last, 'GET /health g1');
  });

  test('an expired guest is replaced by a new one', () async {
    final api = client();
    await api.init();
    await api.health();
    server.revoked.add('g1');
    await expectLater(api.health(), throwsA(isA<ApiException>()));
    await api.health();
    expect(server.calls.last, 'GET /health g2');
    expect(storage.values[ApiClient.guestTokenKey], 'g2');
  });

  test('when no guest can be made, calls go to the shared guest and the next call tries again', () async {
    server.guestStatus = 429;
    final api = client();
    await api.init();
    await api.health();
    expect(server.calls.last, 'GET /health -');
    server.guestStatus = 201;
    await api.health();
    expect(server.calls.last, 'GET /health g1');
  });
}
