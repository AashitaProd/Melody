/// Ideas people write on the Create screen: when a new text is a new idea
/// (port of packages/shared/src/ideas.ts), and when an idea is in Hindi
/// (port of packages/shared/src/language.ts).
library;

/// Follows the text of one idea while it is edited.
class IdeaTrack {
  const IdeaTrack({required this.id, required this.text, required this.peak, required this.at, this.base});

  final String id;

  /// The text as it is now.
  final String text;

  /// The fullest text since the last pause: what is kept when the text is wiped.
  final String peak;

  /// When the text last changed (ms).
  final int at;

  /// The idea this one was wiped from, so undoing goes back to it.
  final ({String id, String text})? base;

  IdeaTrack copyWith({String? id, String? text, String? peak, int? at, ({String id, String text})? base, bool clearBase = false}) =>
      IdeaTrack(
        id: id ?? this.id,
        text: text ?? this.text,
        peak: peak ?? this.peak,
        at: at ?? this.at,
        base: clearBase ? null : (base ?? this.base),
      );

  @override
  String toString() => 'IdeaTrack($id, "$text", peak "$peak", at $at, base $base)';
}

/// What [trackText] decided.
class TrackResult {
  const TrackResult(this.track, {this.keep, required this.leftover});

  final IdeaTrack track;

  /// The idea the text was wiped (or pasted over) from, and the text it keeps.
  final ({String id, String text})? keep;

  /// The text is only a piece of the idea just wiped: nothing new to save yet.
  final bool leftover;
}

/// A text left alone this long is finished: what was deleted before that was meant to go.
const ideaPauseMs = 3000;

/// Shorter texts only count as wiped when nothing is left of them.
const _short = 12;

IdeaTrack newTrack(String id, [String text = '', int at = 0]) =>
    IdeaTrack(id: id, text: text.trim(), peak: text.trim(), at: at);

/// True when hardly anything of [from] is left at the start and end of [to]: another text was put in its place.
bool _replaced(String from, String to) {
  if (from.length < _short) return false;
  final max = from.length < to.length ? from.length : to.length;
  var a = 0;
  while (a < max && from.codeUnitAt(a) == to.codeUnitAt(a)) {
    a++;
  }
  var b = 0;
  while (b < max - a && from.codeUnitAt(from.length - 1 - b) == to.codeUnitAt(to.length - 1 - b)) {
    b++;
  }
  return (a + b) * 4 < from.length && !to.contains(from);
}

/// The text changed. Wiping it (or most of it), or pasting another text over
/// it, starts a new idea: `keep` then says what the old one has to be saved
/// as. `leftover` means the text is only a piece of the idea just wiped, so
/// there is nothing new to save yet.
TrackResult trackText(IdeaTrack track, String text, int at, String Function() newId) {
  final t = text.trim();
  final base = track.base;
  if (base != null && t == base.text) return TrackResult(newTrack(base.id, t, at), leftover: false);
  if (base != null && track.peak.isEmpty && base.text.contains(t)) {
    return TrackResult(track.copyWith(text: t, peak: '', at: at), leftover: true);
  }
  final peak = at - track.at > ideaPauseMs ? track.text : track.peak;
  if (peak.isNotEmpty && t.length * 2 < peak.length && (t.isEmpty || peak.length >= _short)) {
    final keep = (id: track.id, text: peak);
    return TrackResult(
      IdeaTrack(id: newId(), text: t, peak: peak.contains(t) ? '' : t, at: at, base: keep),
      keep: keep,
      leftover: peak.contains(t),
    );
  }
  if (peak.isNotEmpty && t.isNotEmpty && _replaced(track.text, t)) {
    final keep = (id: track.id, text: track.text);
    return TrackResult(IdeaTrack(id: newId(), text: t, peak: t, at: at, base: keep), keep: keep, leftover: false);
  }
  return TrackResult(track.copyWith(text: t, peak: t.length >= peak.length ? t : peak, at: at), leftover: false);
}

// ------------------------------------------------------------------ language

final _word = RegExp(r'[\p{L}\p{M}]+', unicode: true);

/// Devanagari, and Urdu script: spoken Hindi is sometimes written down in it.
final _script = RegExp(r'[\p{Script=Devanagari}\p{Script=Arabic}]', unicode: true);

/// Common Hindi words in English letters. Hindi words that are also everyday
/// English ("main", "to", "the", "me", "is", "in", "hum", "are", "par",
/// "tab", "hue", "jab", "din") are left out, so English doesn't match by accident.
final _romanHindi = (
  'hai hain hoon tha thi thay hota hoti hote hua hui hoga hogi raha rahi rahe gaya gayi gaye kar karna karta karti karte kiya '
  'kya kyu kyun kyon kaise kaisa kaisi kahan kab kaun kitna kitni agar lekin magar phir fir kyunki '
  'mein mai mera meri mere mujhe mujhko tera teri tere tujhe tujhko tum tumhara tumhari tumhare tumhe tumhein '
  'humara humari hamara hamari humein hamein apna apni apne uska uski uske usko unka unki unke iska iski iske '
  'nahi nahin nhi bahut bohot bhut sirf bhi aur toh woh yeh ye ki ka ke ko se wala wali wale '
  'dil pyaar pyar ishq mohabbat yaad yaadein yaadon zindagi jindagi khushi dukh dard sapna sapne dost dosti yaar '
  'ghar maa papa bhai behen raat shaam subah barish baarish chai baat baatein pehli pehla saath sath bina liye '
  'aata aati aate aaya aayi jaata jaati jaate chahta chahti chahiye likho likha bolo gaana gana accha acha'
).split(' ').toSet();

/// The share of words that must be Hindi: a few Hindi words in an English idea don't make it Hindi.
const _share = 0.4;

/// True when an idea is written in Hindi, in its own script or in English letters.
bool isHindi(String text) {
  final words = _word.allMatches(text.toLowerCase()).map((m) => m[0]!).toList();
  final hindi = words.where((w) => _script.hasMatch(w) || _romanHindi.contains(w)).toList();
  final script = hindi.any(_script.hasMatch);
  // One word in English letters is too little to go by.
  return hindi.length >= (script ? 1 : 2) && hindi.length >= words.length * _share;
}
