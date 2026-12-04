import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../api/kv_store.dart';

/// Ideas people write on the Create screen: kept on this device on every
/// keystroke, then saved to the account (port of apps/web/src/lib/ideas.ts).
///
/// The device keeps the ideas of one owner at a time: every idea of a guest
/// (all guests share one server account, so theirs never leave the device),
/// and for a signed-in user the ones the server doesn't have yet plus the open
/// one. The server refuses a save over a version this device hasn't seen
/// (409 `idea_changed`); the idea is then kept twice, so neither text is lost.
///
/// The `form` of an idea is whatever the Create screen saves (the web's
/// `CreateForm` shape); this store never looks inside it.

/// Where an idea is kept: the account, this device (so far), or on its way to the account.
enum SaveStatus { account, device, saving }

/// An idea as this device keeps it.
class LocalIdea {
  const LocalIdea({
    required this.id,
    required this.form,
    required this.songId,
    required this.createdAt,
    required this.updatedAt,
    required this.base,
    this.sent,
    this.deleted = false,
    this.rejected,
  });

  factory LocalIdea.of(Idea i, {required String? base}) => LocalIdea(
    id: i.id,
    form: i.form,
    songId: i.songId,
    createdAt: i.createdAt,
    updatedAt: i.updatedAt,
    base: base,
  );

  final String id;
  final Map<String, dynamic> form;
  final String? songId;
  final String createdAt;
  final String updatedAt;

  /// The version (updatedAt) the server has; null when it has none.
  final String? base;

  /// Versions sent without hearing back: the server may have one of them.
  final List<String>? sent;

  /// Deleted here, not yet on the server.
  final bool deleted;

  /// The server can't take this version (too large): don't try it again.
  final String? rejected;

  bool get isDirty => deleted || base != updatedAt;

  Idea get idea => Idea(id: id, form: form, songId: songId, createdAt: createdAt, updatedAt: updatedAt);

  static const _same = Object();

  LocalIdea copyWith({
    String? id,
    Map<String, dynamic>? form,
    Object? base = _same,
    Object? sent = _same,
    bool? deleted,
    Object? rejected = _same,
  }) => LocalIdea(
    id: id ?? this.id,
    form: form ?? this.form,
    songId: songId,
    createdAt: createdAt,
    updatedAt: updatedAt,
    base: identical(base, _same) ? this.base : base as String?,
    sent: identical(sent, _same) ? this.sent : sent as List<String>?,
    deleted: deleted ?? this.deleted,
    rejected: identical(rejected, _same) ? this.rejected : rejected as String?,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'form': form,
    'songId': songId,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
    'base': base,
    if (sent != null) 'sent': sent,
    if (deleted) 'deleted': true,
    if (rejected != null) 'rejected': rejected,
  };

  /// Null when [j] isn't a kept idea.
  static LocalIdea? tryParse(Object? j) {
    if (j is! Map || j['id'] is! String || j['updatedAt'] is! String || j['form'] is! Map) return null;
    final sent = j['sent'];
    return LocalIdea(
      id: j['id'] as String,
      form: (j['form'] as Map).cast<String, dynamic>(),
      songId: j['songId'] is String ? j['songId'] as String : null,
      createdAt: j['createdAt'] is String ? j['createdAt'] as String : j['updatedAt'] as String,
      updatedAt: j['updatedAt'] as String,
      base: j['base'] is String ? j['base'] as String : null,
      sent: sent is List ? sent.whereType<String>().toList() : null,
      deleted: j['deleted'] == true,
      rejected: j['rejected'] is String ? j['rejected'] as String : null,
    );
  }
}

/// A new idea id: the server wants a lower-case UUID.
String newIdeaId() => newIdempotencyKey();

/// An ISO time with milliseconds in UTC, the one format the server sends back (so times compare as text).
String isoMs(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String();

class IdeasStore extends ChangeNotifier {
  IdeasStore({required this.api, KeyValueStore? storage, DateTime Function()? clock})
    : _storage = storage ?? MemoryKeyValueStore(),
      _clock = clock ?? DateTime.now;

  static const guest = 'guest';
  static const ownerKey = 'songmate.ideas.owner';
  static String localsKey(String owner) => 'songmate.ideas.$owner';
  static String openKey(String owner) => 'songmate.ideas.open.$owner';

  static const debounce = Duration(milliseconds: 1500);
  static const pullEvery = Duration(seconds: 30);

  final ApiClient api;
  final KeyValueStore _storage;
  final DateTime Function() _clock;

  String _owner = guest;

  /// Which session the owner was stored for, so ideas are never sent with someone else's token.
  String? _stamp;
  Map<String, LocalIdea> _local = {};

  /// The open idea of this owner, as stored (comes back after a restart).
  String? _openStored;

  /// The idea open on the Create screen right now.
  String? _openId;

  /// [init] has read what this device keeps.
  bool ready = false;

  Map<String, Idea>? _server;
  Object? _pullError;
  DateTime? _pulledAt;
  Future<void>? _running;
  bool _again = false;
  Timer? _timer;

  /// Failures in a row.
  int _failures = 0;

  /// Ideas that got a new id because the old one changed somewhere else.
  final _renamed = <String, String>{};

  /// Storage writes and owner changes, one after the other.
  Future<void> _chain = Future.value();
  Future<void> _ownerOps = Future.value();
  bool _localsQueued = false;

  int _version = 0;
  ({int version, List<Idea> ideas})? _listCache;

  /// Whose ideas these are ([guest] when signed out). An expired session keeps
  /// its owner: the ideas stay in view until they can be saved again.
  String get owner => _owner;

  /// Finishes when every storage write so far is done (tests).
  Future<void> get idle => _chain;

  // ---------------------------------------------------------------- storage

  void _enqueue(Future<void> Function() f) {
    _chain = _chain.then((_) => f()).catchError((Object e) {
      debugPrint('[ideas] storage: $e');
    });
  }

  Future<T> _read<T>(Future<T> Function() f) {
    final c = Completer<T>();
    _enqueue(() async {
      try {
        c.complete(await f());
      } catch (e, st) {
        c.completeError(e, st);
      }
    });
    return c.future;
  }

  static String _encode(Map<String, LocalIdea> m) => jsonEncode([for (final r in m.values) r.toJson()]);

  static Map<String, LocalIdea> _decode(String? raw) {
    if (raw == null) return {};
    try {
      final list = jsonDecode(raw);
      if (list is! List) return {};
      return {for (final r in list.map(LocalIdea.tryParse).whereType<LocalIdea>()) r.id: r};
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, LocalIdea>> _readLocals(String owner) async => _decode(await _read(() => _storage.get(localsKey(owner))));

  void _persist() {
    if (_localsQueued) return;
    _localsQueued = true;
    final owner = _owner;
    _enqueue(() async {
      _localsQueued = false;
      // The owner changed meanwhile: that change wrote the old owner's ideas
      // itself, and the new owner's (read in the same step) are saved now.
      if (_owner != owner) return _persist();
      await _storage.set(localsKey(owner), _local.isEmpty ? null : _encode(_local));
    });
  }

  void _writeLocal(LocalIdea r) {
    _local[r.id] = r;
    _persist();
  }

  void _removeLocal(String id) {
    if (_local.remove(id) != null) _persist();
  }

  void _saveOwner() {
    final v = _owner == guest ? null : jsonEncode({'id': _owner, 'stamp': _stamp});
    _enqueue(() => _storage.set(ownerKey, v));
  }

  static String _stampOf(String token) => token.length <= 8 ? token : token.substring(token.length - 8);

  /// Reads what this device keeps. Call once at start.
  Future<void> init() => _serial(() async {
    if (ready) return;
    final raw = await _read(() => _storage.get(ownerKey));
    try {
      final o = raw == null ? null : jsonDecode(raw);
      if (o is Map && o['id'] is String) {
        _owner = o['id'] as String;
        _stamp = o['stamp'] is String ? o['stamp'] as String : null;
      }
    } catch (_) {}
    final loaded = await _readLocals(_owner);
    // Anything written before this finished wins.
    _local = {...loaded, ..._local};
    _openStored ??= await _read(() => _storage.get(openKey(_owner)));
    ready = true;
    _changed();
    _schedule(Duration.zero);
  });

  // ---------------------------------------------------------------- reading

  void _changed() {
    _version++;
    notifyListeners();
  }

  /// The id [id] goes by now.
  String currentId(String id) {
    for (var next = _renamed[id]; next != null; next = _renamed[id]) {
      id = next;
    }
    return id;
  }

  /// The idea as it is kept now, if it is.
  Idea? getIdea(String id) {
    final r = _local[id];
    if (r != null) return r.deleted ? null : r.idea;
    return _server?[id];
  }

  /// Only what this device keeps: for noticing that the idea changed under the Create screen.
  String? localVersion(String id) {
    final r = _local[id];
    return r != null && !r.deleted ? r.updatedAt : null;
  }

  /// Where an idea is kept; null when there is nothing of it to keep.
  SaveStatus? statusOf(String id) {
    final r = _local[id];
    if (r == null) return (_server?.containsKey(id) ?? false) ? SaveStatus.account : null;
    if (_owner != guest && !r.isDirty) return SaveStatus.account;
    if (_owner != guest && api.hasToken && _failures == 0 && r.rejected != r.updatedAt) return SaveStatus.saving;
    return SaveStatus.device;
  }

  /// Every idea of this owner, last changed first.
  List<Idea> get ideas {
    final cached = _listCache;
    if (cached != null && cached.version == _version) return cached.ideas;
    final all = <String, Idea>{...?_server};
    for (final r in _local.values) {
      if (r.deleted) {
        all.remove(r.id);
      } else {
        all[r.id] = r.idea;
      }
    }
    final list = all.values.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _listCache = (version: _version, ideas: List.unmodifiable(list));
    return _listCache!.ideas;
  }

  /// The account's ideas are still on their way.
  bool get loading => api.hasToken && _owner != guest && _server == null && _pullError == null;

  /// Why the account's ideas couldn't be fetched (null once they were).
  Object? get error => _server == null ? _pullError : null;

  // ---------------------------------------------------------------- writing

  /// Now, but after every given version: device clocks differ, and each version needs its own time.
  String _later(List<String?> versions) {
    var ms = _clock().millisecondsSinceEpoch;
    for (final v in versions) {
      final t = v == null ? null : DateTime.tryParse(v);
      if (t != null) ms = math.max(ms, t.millisecondsSinceEpoch + 1);
    }
    return isoMs(ms);
  }

  /// Saves an idea. [seen] is the version the caller started from (null: a
  /// new idea). When the idea has changed since, both are kept: the saved one
  /// gets a new id, which is returned.
  ({String id, String updatedAt}) saveIdea(String id, Map<String, dynamic> form, String? seen, {String? songId}) {
    var prev = _local[id];
    if (prev != null && (prev.deleted || prev.updatedAt != seen)) {
      final copy = newIdeaId();
      if (_openId == id) _openId = copy;
      id = copy;
      prev = null;
      seen = null;
    }
    final known = prev?.idea ?? _server?[id];
    // Not kept here any more means the server has it: the version the caller saw is the server's.
    final base = prev != null ? prev.base : (_owner == guest ? null : seen);
    final now = isoMs(_clock().millisecondsSinceEpoch);
    final r = LocalIdea(
      id: id,
      form: form,
      songId: songId ?? known?.songId,
      createdAt: known?.createdAt ?? now,
      updatedAt: _later([seen, base]),
      base: base,
      sent: prev?.sent,
    );
    _writeLocal(r);
    if (_openId == id) _rememberOpen(id);
    _changed();
    _schedule();
    return (id: id, updatedAt: r.updatedAt);
  }

  void deleteIdea(String id) {
    final r = _local[id];
    final known = r ?? (_server?[id] == null ? null : LocalIdea.of(_server![id]!, base: _server![id]!.updatedAt));
    if (known == null) return;
    if (_owner == guest) {
      _removeLocal(id);
    } else {
      _writeLocal(known.copyWith(base: r != null ? r.base : known.updatedAt, form: const {}, deleted: true));
    }
    _changed();
    _schedule(Duration.zero);
  }

  /// Keeps the idea that is open on the Create screen, so a restart brings it back.
  void setOpen(String? id, [Idea? idea]) {
    _openId = id;
    _rememberOpen(id);
    if (idea != null && _owner != guest && !_local.containsKey(idea.id)) {
      _writeLocal(LocalIdea.of(idea, base: idea.updatedAt));
    }
  }

  void _rememberOpen(String? id) {
    if (_openStored == id) return;
    _openStored = id;
    final key = openKey(_owner);
    _enqueue(() => _storage.set(key, id));
  }

  /// The idea that was open when the app was last used.
  String? get openIdeaId => _openStored;

  // ---------------------------------------------------------------- session

  Future<void> _serial(Future<void> Function() f) {
    final run = _ownerOps.then((_) => f());
    _ownerOps = run.catchError((Object e) => debugPrint('[ideas] $e'));
    return run;
  }

  /// Signed in (or a restored session's user is known). Call after the token is set.
  /// A guest's ideas move into the account.
  Future<void> signedIn(String userId) => _serial(() async {
    final token = api.token;
    if (token == null || (userId == _owner && _stamp == _stampOf(token))) return;
    if (userId != _owner) {
      final open = _openId ?? (_owner == guest ? _openStored : null);
      final wasGuest = _owner == guest;
      final mine = await _readLocals(userId);
      final storedOpen = await _read(() => _storage.get(openKey(userId)));
      if (wasGuest) {
        for (final r in _local.values) {
          final id = mine.containsKey(r.id) ? newIdeaId() : r.id;
          mine[id] = r.copyWith(id: id, base: null);
        }
        _enqueue(() => _storage.set(localsKey(guest), null));
        _enqueue(() => _storage.set(openKey(guest), null));
      }
      _owner = userId;
      _local = mine;
      _openStored = storedOpen;
      _persist();
      if (wasGuest && open != null) _rememberOpen(open);
    }
    _stamp = _stampOf(token);
    _saveOwner();
    _server = null;
    _pullError = null;
    _pulledAt = null;
    _failures = 0;
    _changed();
    _schedule(Duration.zero);
  });

  /// Called before signing out, while the token still works: saves what it
  /// can, without keeping the user waiting.
  Future<void> flush() async {
    if (!_local.values.any((r) => r.isDirty)) return;
    await Future.any([syncNow(), Future<void>.delayed(const Duration(seconds: 4))]);
  }

  /// Signed out: nothing of the account stays here, except what it doesn't have yet.
  Future<void> signedOut() => _serial(() async {
    _timer?.cancel();
    if (_owner != guest) {
      setOpen(null);
      final mine = await _readLocals(guest);
      final open = await _read(() => _storage.get(openKey(guest)));
      // The switch happens in one step, so what is kept always belongs to the owner.
      final old = _owner;
      final keep = {
        for (final r in _local.values)
          if (r.isDirty) r.id: r,
      };
      _enqueue(() => _storage.set(localsKey(old), keep.isEmpty ? null : _encode(keep)));
      _owner = guest;
      _stamp = null;
      _saveOwner();
      _local = mine;
      _openStored = open;
    }
    _openId = null;
    _server = null;
    _pullError = null;
    _failures = 0;
    _changed();
  });

  // ---------------------------------------------------------------- sync

  void _schedule([Duration delay = debounce]) {
    if (!api.hasToken || _owner == guest) return;
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(syncNow()));
  }

  /// True while the token is still [owner]'s.
  bool _mine(String owner) {
    final token = api.token;
    return token != null && owner != guest && _owner == owner && _stamp == _stampOf(token);
  }

  /// Sends what the account doesn't have, and fetches its ideas when the last look was a while ago.
  Future<void> syncNow() {
    if (!api.hasToken || _owner == guest) return Future.value();
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    _timer?.cancel();
    final run = () async {
      do {
        _again = false;
        await _syncOnce();
      } while (_again && _failures == 0);
    }();
    _running = run.whenComplete(() {
      _running = null;
      _changed();
    });
    return _running!;
  }

  /// Fetches the account's ideas now (the history screen).
  Future<void> refresh() {
    _pulledAt = null;
    _pullError = null;
    _changed();
    return syncNow();
  }

  Future<void> _syncOnce() async {
    try {
      final owner = _owner;
      if (!_mine(owner)) return;
      // What did the server get?
      if (_local.values.any((r) => r.deleted || (r.sent?.isNotEmpty ?? false))) await _pull(owner);
      for (final id in [..._local.keys]) {
        if (!_mine(owner)) return;
        final r = _local[id];
        if (r != null && r.isDirty && r.rejected != r.updatedAt) await _push(owner, id);
      }
      final pulled = _pulledAt;
      if (pulled == null || _clock().difference(pulled) > pullEvery) await _pull(owner);
      _failures = 0;
    } catch (e) {
      _failures++;
      _pullError = e;
      _schedule(Duration(milliseconds: math.min(60000, 2500 * (1 << math.min(_failures, 5)))));
    }
  }

  Future<void> _pull(String owner) async {
    final got = await api.listIdeas();
    if (!_mine(owner)) return;
    final server = {for (final i in got) i.id: i};
    _server = server;
    _pulledAt = _clock();
    _pullError = null;
    for (final r in [..._local.values]) {
      final s = server[r.id];
      if (r.isDirty) {
        // An answer got lost: the server has a version this device sent.
        if (s != null && s.updatedAt != r.base && (r.sent?.contains(s.updatedAt) ?? false)) {
          _writeLocal(r.copyWith(base: s.updatedAt, sent: null));
        } else if (r.sent != null && !r.deleted) {
          _writeLocal(r.copyWith(sent: null));
        }
      } else if (s == null) {
        _removeLocal(r.id);
      } else if (s.updatedAt != r.updatedAt) {
        _writeLocal(LocalIdea.of(s, base: s.updatedAt));
      }
    }
    _changed();
  }

  Future<void> _push(String owner, String id) async {
    final r = _local[id];
    if (r == null) return;
    if (r.deleted) {
      await api.deleteIdea(id);
      _server?.remove(id);
      _removeLocal(id);
      _changed();
      return;
    }
    _writeLocal(r.copyWith(sent: [...?r.sent, r.updatedAt]));
    try {
      final saved = await api.saveIdea(
        id,
        form: r.form,
        songId: r.songId,
        createdAt: r.createdAt,
        updatedAt: r.updatedAt,
        baseUpdatedAt: r.base,
      );
      if (!_mine(owner)) return;
      _server?[id] = saved;
      final now = _local[id];
      if (now == null) return;
      final next = now.copyWith(base: r.updatedAt, sent: null);
      // The account has it: only the open idea stays here too.
      if (!next.isDirty && id != _openId && id != _openStored) {
        _removeLocal(id);
      } else {
        _writeLocal(next);
      }
      if (next.isDirty) _again = true;
    } on ApiException catch (e) {
      final now = _local[id];
      if (now == null || now.deleted || !_mine(owner)) rethrow;
      if (e.code == 'idea_changed') {
        // Changed or deleted somewhere else: keep this one as an idea of its own.
        final copy = newIdeaId();
        _writeLocal(now.copyWith(id: copy, base: null, sent: null));
        _removeLocal(id);
        _renamed[id] = copy;
        if (_openStored == id) _rememberOpen(copy);
        if (_openId == id) _openId = copy;
        _pulledAt = null;
        _again = true;
        _changed();
      } else if (e.status == 400 || e.status == 413) {
        _writeLocal(now.copyWith(rejected: r.updatedAt, sent: null));
      } else {
        rethrow;
      }
    }
    _changed();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
