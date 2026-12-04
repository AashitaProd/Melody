import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart' show Idea, newIdempotencyKey;
import '../core/core.dart';
import '../core/ideas.dart';
import 'ideas_store.dart';

/// Limits from the API's `SongLyricsSchema` / `CreateSongInputSchema`.
abstract final class LyricLimits {
  static const titleMax = 120;
  static const lineMax = 200;
  static const linesMax = 80;
  static const thoughtsMin = 3;
  static const thoughtsMax = 2000;
  static const instrumentsMax = 8;
}

/// The Create flow's steps, in order.
enum CreateStep { idea, pick, edit, style }

/// The language a new idea's song gets, unless the user picks one (as on the web).
const defaultLanguage = Language.hindi;

/// The languages in the order the picker shows them (shared `LANGUAGES`).
const createLanguages = [
  Language.hindi,
  Language.hinglish,
  Language.english,
  Language.punjabi,
  Language.urdu,
  Language.bengali,
  Language.tamil,
  Language.telugu,
  Language.nepali,
  Language.spanish,
  Language.french,
];

/// `picked` / `editing` value for the lyrics the user writes from scratch.
const ownLyrics = 'own';

/// One AI take on the idea.
class Suggestion {
  const Suggestion({required this.id, required this.lyrics, this.edited = false});

  final String id;
  final SongLyrics lyrics;

  /// The user changed it, so "New ideas" keeps it.
  final bool edited;

  Map<String, dynamic> toJson() => {'id': id, 'lyrics': lyrics.toJson(), 'edited': edited};
}

/// Everything the Create flow collects (thought → lyrics → style); [toInput]
/// turns it into the `POST /api/songs/draft` body. [toSaved] / [parse] use
/// the web's `CreateForm` shape, so an idea opens on either app.
class CreateSongForm {
  CreateSongForm();

  /// The step on screen (not saved).
  CreateStep step = CreateStep.idea;

  String thoughts = '';
  Mood mood = Mood.romantic;
  Genre genre = Genre.pop;
  Language language = defaultLanguage;

  /// The user chose the language, so the idea's text no longer changes it.
  bool languagePicked = false;
  Tempo tempo = Tempo.medium;
  Rhythm rhythm = Rhythm.auto;
  bool light = false;
  bool isDuet = true;
  final Set<Instrument> instruments = {};
  bool ownVoice = false;

  /// Null until the first answer. Editing a suggestion changes it here.
  List<Suggestion>? suggestions;

  /// Suggestions that "New ideas" replaced, newest first.
  List<Suggestion> older = [];

  /// The inputs [suggestions] were asked for ([suggestKey]).
  String? askedFor;

  /// The suggestion in view on the pick step (not saved).
  String? shown;

  /// Lyrics typed from scratch; null until the user starts.
  SongLyrics? own;

  /// The lyrics being edited: [ownLyrics] or a suggestion id (not saved).
  String? editing;

  /// The lyrics the song will use: [ownLyrics] or a suggestion id.
  String? picked;

  /// The lyrics the song will use. Setting them makes them the user's own.
  SongLyrics? get lyrics => lyricsOf(picked);
  set lyrics(SongLyrics? l) {
    if (l == null) {
      picked = null;
    } else {
      own = l;
      picked = ownLyrics;
    }
  }

  /// Long enough to ask for lyric suggestions.
  bool get canSuggest => thoughts.trim().length >= LyricLimits.thoughtsMin;

  /// A new idea text. The song is in Hindi, unless the user chose the language.
  void setThoughts(String text) {
    thoughts = text;
    if (!languagePicked) language = isHindi(text) ? Language.hindi : defaultLanguage;
  }

  /// The inputs the suggestions depend on, as the web writes them.
  String get suggestKey => jsonEncode({
    'thoughts': thoughts.trim(),
    'mood': mood.name,
    'genre': genre.name,
    'language': language.name,
    'isDuet': isDuet,
  });

  SongLyrics? lyricsOf(String? source) {
    if (source == null) return null;
    if (source == ownLyrics) return own ?? const SongLyrics(title: '', lines: []);
    for (final s in suggestions ?? const <Suggestion>[]) {
      if (s.id == source) return s.lyrics;
    }
    return null;
  }

  /// Puts edited lyrics back where they came from.
  void setLyrics(String source, SongLyrics l) {
    if (source == ownLyrics) {
      own = l;
    } else {
      suggestions = suggestions
          ?.map((s) => s.id == source ? Suggestion(id: s.id, lyrics: l, edited: true) : s)
          .toList();
    }
  }

  /// Adds or removes [i]; returns false when adding would pass the limit.
  bool toggleInstrument(Instrument i) {
    if (instruments.remove(i)) return true;
    if (instruments.length >= LyricLimits.instrumentsMax) return false;
    instruments.add(i);
    return true;
  }

  /// Nothing is being asked for when a form is picked up again, so it can't wait on the pick step.
  void settle() {
    if (step == CreateStep.pick && suggestions == null) step = CreateStep.idea;
  }

  /// The request for `POST /api/songs/draft`. [ownVoiceAllowed] is false
  /// when the profile has no voice recording (own voice is then not sent).
  CreateSongInput toInput({bool ownVoiceAllowed = true}) {
    final clean = cleanLyrics(lyrics, isDuet: isDuet);
    return CreateSongInput(
      thoughts: thoughtsFor(thoughts, clean),
      mood: mood,
      genre: genre,
      language: language,
      isDuet: isDuet,
      tempo: tempo,
      rhythm: rhythm,
      light: light,
      lyrics: clean,
      // Stable (enum) order, so the same choice always sends the same body.
      instruments: [
        for (final i in Instrument.values)
          if (instruments.contains(i)) i,
      ],
      ownVoice: ownVoice && ownVoiceAllowed,
    );
  }

  void reset() => _copyFrom(CreateSongForm());

  CreateSongForm copy() => CreateSongForm().._copyFrom(this);

  void _copyFrom(CreateSongForm f) {
    step = f.step;
    thoughts = f.thoughts;
    mood = f.mood;
    genre = f.genre;
    language = f.language;
    languagePicked = f.languagePicked;
    tempo = f.tempo;
    rhythm = f.rhythm;
    light = f.light;
    isDuet = f.isDuet;
    instruments
      ..clear()
      ..addAll(f.instruments);
    ownVoice = f.ownVoice;
    suggestions = f.suggestions == null ? null : [...f.suggestions!];
    older = [...f.older];
    askedFor = f.askedFor;
    shown = f.shown;
    own = f.own;
    editing = f.editing;
    picked = f.picked;
  }

  // ---------------------------------------------------------------- saved form

  static const olderMax = 30;

  /// The server takes 256 KB.
  static const maxBytes = 240 * 1024;

  static bool _typed(SongLyrics? l) =>
      l != null && (l.title.trim().isNotEmpty || l.lines.any((x) => x.text.trim().isNotEmpty));

  /// Anything to keep: a text, own lyrics or suggestions.
  bool get worthSaving =>
      thoughts.trim().isNotEmpty || _typed(own) || (suggestions?.isNotEmpty ?? false) || older.isNotEmpty;

  /// What is saved of the form (the web's `CreateForm` without the view). The
  /// oldest replaced lyrics go first when it gets too large.
  Map<String, dynamic> toSaved({Map<String, String>? draft}) {
    Map<String, dynamic> build(List<Suggestion> older) => {
      'thoughts': thoughts,
      'mood': mood.name,
      'genre': genre.name,
      'language': language.name,
      'languagePicked': languagePicked,
      'isDuet': isDuet,
      'tempo': tempo.name,
      'rhythm': rhythm.name,
      'light': light,
      'instruments': [for (final i in instruments) i.name],
      'ownVoice': ownVoice,
      'suggestions': suggestions?.map((s) => s.toJson()).toList(),
      'older': older.map((s) => s.toJson()).toList(),
      'askedFor': askedFor,
      'own': own?.toJson(),
      'picked': picked,
      'draft': ?draft,
    };
    var keep = older.length > olderMax ? older.sublist(0, olderMax) : older;
    var saved = build(keep);
    while (keep.isNotEmpty && utf8.encode(jsonEncode(saved)).length > maxBytes) {
      keep = keep.sublist(0, keep.length - 1);
      saved = build(keep);
    }
    return saved;
  }

  static Map<String, dynamic> _obj(Object? v) => v is Map ? v.cast<String, dynamic>() : const {};
  static String _text(Object? v, [int max = 1 << 30]) =>
      v is String ? (v.length > max ? v.substring(0, max) : v) : '';
  static T _oneOf<T extends Enum>(List<T> all, Object? v, T or) =>
      v is String ? (all.asNameMap()[v] ?? or) : or;

  static SongLyrics? _parseLyrics(Object? v) {
    final o = _obj(v);
    final lines = o['lines'];
    if (lines is! List) return null;
    return SongLyrics(
      title: _text(o['title']),
      lines: [
        for (final l in lines)
          LyricDraftLine(
            section: _oneOf(SectionKind.values, _obj(l)['section'], SectionKind.verse),
            text: _text(_obj(l)['text']),
            part: _oneOf(Part.values, _obj(l)['part'], Part.both),
          ),
      ],
    );
  }

  static List<Suggestion> _parseSuggestions(Object? v) {
    if (v is! List) return [];
    return [
      for (final s in v)
        if (_obj(s)['id'] is String && _parseLyrics(_obj(s)['lyrics']) != null)
          Suggestion(
            id: _obj(s)['id'] as String,
            lyrics: _parseLyrics(_obj(s)['lyrics'])!,
            edited: _obj(s)['edited'] == true,
          ),
    ];
  }

  /// A saved form, checked field by field: it may be old, or from the web app.
  static CreateSongForm parse(Map<String, dynamic> raw) {
    final f = CreateSongForm();
    final suggestions = _parseSuggestions(raw['suggestions']);
    final own = _parseLyrics(raw['own']);
    final picked = raw['picked'] is String ? raw['picked'] as String : null;
    final instruments = raw['instruments'] is List ? raw['instruments'] as List : const [];
    f
      ..thoughts = _text(raw['thoughts'], LyricLimits.thoughtsMax)
      ..mood = _oneOf(Mood.values, raw['mood'], f.mood)
      ..genre = raw['genre'] is String ? Genre.fromJson(raw['genre'] as String) : f.genre
      ..language = _oneOf(Language.values, raw['language'], f.language)
      // It was seen with this language, so the text doesn't change it any more.
      ..languagePicked = true
      ..isDuet = raw['isDuet'] != false
      ..tempo = _oneOf(Tempo.values, raw['tempo'], f.tempo)
      ..rhythm = _oneOf(Rhythm.values, raw['rhythm'], f.rhythm)
      ..light = raw['light'] == true
      ..ownVoice = raw['ownVoice'] == true
      ..suggestions = suggestions.isEmpty ? null : suggestions
      ..older = _parseSuggestions(raw['older'])
      ..askedFor = raw['askedFor'] is String ? raw['askedFor'] as String : null
      ..own = own
      ..picked = picked == ownLyrics
          ? (own != null ? picked : null)
          : suggestions.any((s) => s.id == picked)
          ? picked
          : null;
    f.instruments.addAll(
      Instrument.values.where((i) => instruments.contains(i.name)).take(LyricLimits.instrumentsMax),
    );
    return f;
  }
}

/// What a saved idea is called in the history: its text, else its own lyrics' title or first line.
String ideaTitle(CreateSongForm f) {
  final t = f.thoughts.trim();
  if (t.isNotEmpty) return t;
  final title = f.own?.title.trim() ?? '';
  if (title.isNotEmpty) return title;
  for (final l in f.own?.lines ?? const <LyricDraftLine>[]) {
    if (l.text.trim().isNotEmpty) return l.text.trim();
  }
  return 'Lyrics without an idea';
}

/// `thoughts` is required (3+ characters) even when the user brings their own
/// lyrics: use the thought when there is one, else the title (with the first
/// line when the title is very short).
String thoughtsFor(String thoughts, SongLyrics? lyrics) {
  final t = thoughts.trim();
  if (t.length >= LyricLimits.thoughtsMin || lyrics == null) return _cap(t, LyricLimits.thoughtsMax);
  final title = lyrics.title.trim();
  if (title.length >= LyricLimits.thoughtsMin) return title;
  final first = lyrics.lines.isEmpty ? '' : lyrics.lines.first.text.trim();
  return _cap([title, first].where((s) => s.isNotEmpty).join(': '), LyricLimits.thoughtsMax);
}

String _cap(String s, int max) => s.length <= max ? s : s.substring(0, max);

/// Lyrics ready to send: trimmed, empty lines dropped, within the API's
/// limits. A solo song sings every line, so its lines are [Part.both] (as the
/// AI writes them). Null when [lyrics] is null.
SongLyrics? cleanLyrics(SongLyrics? lyrics, {required bool isDuet}) {
  if (lyrics == null) return null;
  final lines = <LyricDraftLine>[
    for (final l in lyrics.lines)
      if (l.text.trim().isNotEmpty)
        LyricDraftLine(
          section: l.section,
          text: _cap(l.text.trim().replaceAll(RegExp(r'\s+'), ' '), LyricLimits.lineMax),
          part: isDuet ? l.part : Part.both,
        ),
  ];
  return SongLyrics(
    title: _cap(lyrics.title.trim(), LyricLimits.titleMax),
    lines: lines.length > LyricLimits.linesMax ? lines.sublist(0, LyricLimits.linesMax) : lines,
  );
}

/// Why [lyrics] can't be used yet, or null when they're fine.
String? lyricsProblem(SongLyrics? lyrics) {
  if (lyrics == null) return 'Pick or write your lyrics first';
  if (lyrics.title.trim().isEmpty) return 'Give your song a title';
  if (!lyrics.lines.any((l) => l.text.trim().isNotEmpty)) return 'Write at least one line';
  return null;
}

// ------------------------------------------------------------------ the open idea

/// The idea being written on the Create screen (port of the "saved ideas" half
/// of apps/web/src/components/create/useCreateForm.ts).
///
/// Holds the form outside the screen, saves it to [IdeasStore] on every
/// change, and starts a new idea when the text is wiped or replaced
/// ([trackText]): the old one stays in the history with the text it had.
class CreateIdea extends ChangeNotifier {
  CreateIdea(this.ideas) {
    _owner = ideas.owner;
    _reset();
    ideas.addListener(_onIdeas);
    if (ideas.ready) _load();
  }

  final IdeasStore ideas;

  /// The form of the idea being written. Change it through [update].
  CreateSongForm form = CreateSongForm();

  /// Grows whenever the form is replaced by another idea (opened, new,
  /// signed in or out), so the screen can drop what it was doing for the old one.
  int generation = 0;

  IdeaTrack _track = newTrack('');

  /// The box holds only a piece of the idea just wiped (track.base): nothing new to save yet.
  bool _leftover = false;

  /// Idempotency-Key for `POST /api/songs/draft`, saved with the idea so a restart sends the same key again.
  Map<String, String>? _draft;
  String _owner = IdeasStore.guest;

  /// The open idea, not fetched from the account yet.
  String? _pending;

  /// The version of each idea this screen has, and what it says.
  final _seen = <String, String>{};
  final _savedJson = <String, String>{};
  bool _saving = false;
  bool _loaded = false;

  /// The idea changes are saved to.
  String get id => _leftover && _track.base != null ? _track.base!.id : _track.id;

  /// Where the idea is kept.
  SaveStatus? get status => ideas.statusOf(id);

  /// IdeasStore calls back while it saves; those changes are our own.
  void _quietly(void Function() fn) {
    final before = _saving;
    _saving = true;
    try {
      fn();
    } finally {
      _saving = before;
    }
  }

  int _now() => DateTime.now().millisecondsSinceEpoch;

  void _save(String id, CreateSongForm f, {String? songId}) {
    if (!f.worthSaving) return;
    final body = f.toSaved(draft: _draft);
    final json = jsonEncode(body);
    if (json == _savedJson[id] && songId == null) return;
    _quietly(() {
      if (id == this.id && songId == null) ideas.setOpen(id);
      final r = ideas.saveIdea(id, body, _seen[id], songId: songId);
      _seen[r.id] = r.updatedAt;
      _savedJson[r.id] = json;
      // It had changed somewhere else, so this text was saved as an idea of its own.
      if (r.id != id) _rename(id, r.id);
    });
  }

  void _rename(String from, String to) {
    if (_track.id == from) _track = _track.copyWith(id: to);
    final base = _track.base;
    if (base?.id == from) _track = _track.copyWith(base: (id: to, text: base!.text));
  }

  CreateSongForm _withBaseText() {
    final base = _track.base;
    return _leftover && base != null ? (form.copy()..setThoughts(base.text)) : form;
  }

  void _saveNow() => _save(id, _withBaseText());

  /// Shows a kept idea.
  void _adopt(Idea idea, {CreateSongForm? view}) {
    form = CreateSongForm.parse(idea.form);
    if (view == null) generation++;
    if (view != null) {
      form
        ..step = view.step
        ..shown = view.shown
        ..editing = view.editing;
    }
    _track = newTrack(idea.id, form.thoughts, _now());
    _leftover = false;
    _pending = null;
    final d = idea.form['draft'];
    _draft = d is Map && d['hash'] is String && d['key'] is String
        ? {'hash': d['hash'] as String, 'key': d['key'] as String}
        : null;
    _seen[idea.id] = idea.updatedAt;
    _savedJson[idea.id] = jsonEncode(form.toSaved(draft: _draft));
  }

  void _reset() {
    generation++;
    form = CreateSongForm();
    _track = newTrack(newIdeaId());
    _leftover = false;
    _pending = null;
    _draft = null;
  }

  /// Brings back the idea that was open.
  void _restore() {
    _reset();
    _owner = ideas.owner;
    final id = ideas.openIdeaId;
    if (id == null) return;
    final idea = ideas.getIdea(id);
    if (idea == null) {
      _pending = id;
      return;
    }
    _adopt(idea);
    _quietly(() => ideas.setOpen(id, idea));
  }

  void _load() {
    _loaded = true;
    if (!form.worthSaving) _restore();
  }

  /// Ideas changed: loaded, another device, or signing in or out.
  void _onIdeas() {
    if (_saving) return;
    final beforeId = id;
    if (!_loaded) {
      if (!ideas.ready) return;
      _load();
      notifyListeners();
      return;
    }
    if (ideas.owner != _owner) {
      final wasGuest = _owner == IdeasStore.guest;
      _owner = ideas.owner;
      // Signing in takes the guest's ideas along; any other change is somebody else's desk.
      if (!wasGuest || !form.worthSaving) {
        _seen.clear();
        _savedJson.clear();
        _restore();
        notifyListeners();
        return;
      }
    }
    for (final old in [_track.id, _track.base?.id]) {
      if (old == null) continue;
      final now = ideas.currentId(old);
      if (now == old) continue;
      if (_seen.containsKey(old)) _seen[now] = _seen[old]!;
      if (_savedJson.containsKey(old)) _savedJson[now] = _savedJson[old]!;
      _rename(old, now);
    }
    final pending = _pending;
    if (pending != null) {
      final idea = form.worthSaving ? null : ideas.getIdea(pending);
      if (form.worthSaving) _pending = null;
      if (idea != null) {
        _adopt(idea);
        _quietly(() => ideas.setOpen(idea.id, idea));
        notifyListeners();
        return;
      }
    }
    final current = id;
    final version = ideas.localVersion(current);
    final idea = version != null && version != _seen[current] ? ideas.getIdea(current) : null;
    if (idea != null) _adopt(idea, view: form);
    if (idea != null || id != beforeId) notifyListeners();
  }

  /// Changes the form and saves it. A new text may start a new idea.
  void update(void Function(CreateSongForm f) change) {
    if (!_loaded && ideas.ready) _load();
    final before = form.copy();
    change(form);
    _pending = null;
    if (form.thoughts != before.thoughts) {
      final r = trackText(_track, form.thoughts, _now(), newIdeaId);
      final keep = r.keep;
      // The old idea keeps the text it had.
      if (keep != null) _save(keep.id, before..setThoughts(keep.text));
      // Saving can give it another id (it had changed somewhere else).
      final old = keep != null && _track.id != keep.id ? (from: keep.id, to: _track.id) : null;
      _track = r.track;
      _leftover = r.leftover;
      if (old != null) _rename(old.from, old.to);
      if (keep != null) _draft = null;
    }
    _saveNow();
    notifyListeners();
  }

  /// A new idea text, typed or spoken.
  void setThoughts(String text) {
    if (text == form.thoughts) return;
    update((f) => f.setThoughts(text));
  }

  /// An empty form. The one before stays in the history.
  void newIdea() {
    _reset();
    _quietly(() => ideas.setOpen(null));
    notifyListeners();
  }

  /// Opens a kept idea at its first step. False when it is gone.
  bool openIdea(String id) {
    final idea = ideas.getIdea(id);
    if (idea == null) return false;
    if (id != this.id) {
      _adopt(idea);
      _quietly(() => ideas.setOpen(id, idea));
      notifyListeners();
    } else if (form.step != CreateStep.idea) {
      form.step = CreateStep.idea;
      notifyListeners();
    }
    return true;
  }

  void removeIdea(String id) {
    if (id == this.id) {
      newIdea();
    } else if (_track.base?.id == id) {
      _track = _track.copyWith(clearBase: true);
    }
    ideas.deleteIdea(id);
  }

  /// The song was made from this idea: the next one starts empty.
  void markSong(String songId) {
    _draft = null;
    _save(id, _withBaseText(), songId: songId);
    _quietly(() => ideas.setOpen(null));
  }

  /// The Idempotency-Key for this draft body, saved with the idea before it is used.
  String keyFor(String body) {
    final h = _hash(body);
    final d = _draft;
    if (d != null && d['hash'] == h) return d['key']!;
    final key = newIdempotencyKey();
    _draft = {'hash': h, 'key': key};
    _saveNow();
    return key;
  }

  /// FNV-1a (32 bit): short enough to save along.
  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in utf8.encode(s)) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return '${h.toRadixString(36)}-${s.length.toRadixString(36)}';
  }

  @override
  void dispose() {
    ideas.removeListener(_onIdeas);
    super.dispose();
  }
}
