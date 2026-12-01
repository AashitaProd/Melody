// Response shapes that only exist on the API (not in packages/shared types).
import '../core/core.dart';

/// `user` from `GET /api/me` and the auth endpoints.
class ApiUser {
  const ApiUser({
    required this.id,
    required this.email,
    required this.displayName,
    required this.plan,
    required this.songCredits,
    required this.streakDays,
    required this.isGuest,
  });

  final String id;
  final String? email;
  final String displayName;

  /// `'free'` or `'pro'`.
  final String plan;
  final int songCredits;
  final int streakDays;
  final bool isGuest;

  factory ApiUser.fromJson(Map<String, dynamic> j) {
    final email = j['email'] as String?;
    final name = (j['displayName'] as String?)?.trim();
    return ApiUser(
      id: j['id'] as String,
      email: email,
      displayName: (name == null || name.isEmpty) ? (email?.split('@').first ?? 'Guest') : name,
      plan: (j['plan'] as String?) ?? 'free',
      songCredits: (j['songCredits'] as num?)?.toInt() ?? 0,
      streakDays: (j['streakDays'] as num?)?.toInt() ?? 0,
      isGuest: (j['isGuest'] as bool?) ?? email == null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'email': email,
    'displayName': displayName,
    'plan': plan,
    'songCredits': songCredits,
    'streakDays': streakDays,
    'isGuest': isGuest,
  };
}

/// Plan and credits: `billing` on `GET /api/me`, `GET /api/billing`, and the
/// `details` of a 402 `out_of_credits`.
///
/// While [enabled] is false (the server's default) SongMate is free: songs cost
/// nothing and nobody is blocked, so the app shows no credits, plan badges or
/// upgrade prompts. Turning billing on server-side brings that UI back.
class BillingInfo {
  const BillingInfo({
    required this.plan,
    required this.enabled,
    required this.songCredits,
    required this.unlimited,
    required this.songCost,
    required this.canCreateSong,
    required this.dailyFreeCredits,
    this.creditsResetAt,
  });

  /// Everything free: what an older server (no `billing`, or no `enabled`) means.
  const BillingInfo.free({this.plan = 'free', this.songCredits = 0})
    : enabled = false,
      unlimited = true,
      songCost = 0,
      canCreateSong = true,
      dailyFreeCredits = 3,
      creditsResetAt = null;

  /// `'free'` or `'pro'`.
  final String plan;

  /// Credits are enforced. Missing on older servers: treated as false.
  final bool enabled;

  /// Credits left now (after today's top-up). Pro doesn't spend them.
  final int songCredits;

  /// Creating songs spends no credits (Pro, or billing off).
  final bool unlimited;

  /// What one new song costs on this plan (0 on Pro or while billing is off).
  final int songCost;

  /// Whether `POST /api/songs/draft` would be allowed right now.
  final bool canCreateSong;
  final int dailyFreeCredits;

  /// Next free top-up (00:00 UTC on the server), in local time. Null if unknown.
  final DateTime? creditsResetAt;

  bool get isPro => plan == 'pro';

  static BillingInfo? tryParse(Object? j) {
    if (j is! Map) return null;
    try {
      return BillingInfo.fromJson(j.cast<String, dynamic>());
    } catch (_) {
      return null;
    }
  }

  factory BillingInfo.fromJson(Map<String, dynamic> j) {
    final enabled = (j['enabled'] as bool?) ?? false;
    final reset = j['creditsResetAt'];
    return BillingInfo(
      plan: (j['plan'] as String?) ?? 'free',
      enabled: enabled,
      songCredits: (j['songCredits'] as num?)?.toInt() ?? 0,
      unlimited: !enabled || ((j['unlimited'] as bool?) ?? false),
      songCost: enabled ? ((j['songCost'] as num?)?.toInt() ?? 1) : 0,
      canCreateSong: !enabled || ((j['canCreateSong'] as bool?) ?? true),
      dailyFreeCredits: (j['dailyFreeCredits'] as num?)?.toInt() ?? 3,
      creditsResetAt: reset is String ? DateTime.tryParse(reset)?.toLocal() : null,
    );
  }
}

/// "5:30 AM" today, or "Wed 5:30 AM" on another day, in local time.
String formatResetTime(DateTime at, {DateTime? now}) {
  final t = at.toLocal();
  final n = (now ?? DateTime.now()).toLocal();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final time = '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  final sameDay = t.year == n.year && t.month == n.month && t.day == n.day;
  if (sameDay) return time;
  final tomorrow = DateTime(n.year, n.month, n.day + 1);
  if (t.year == tomorrow.year && t.month == tomorrow.month && t.day == tomorrow.day) return 'tomorrow $time';
  const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return '${days[t.weekday - 1]} $time';
}

/// `GET /api/me`.
class MeResponse {
  const MeResponse({required this.user, required this.voiceProfile, this.billing});

  final ApiUser user;
  final VoiceProfile? voiceProfile;

  /// Null on servers that predate billing (treat as everything free).
  final BillingInfo? billing;

  factory MeResponse.fromJson(Map<String, dynamic> j) => MeResponse(
    user: ApiUser.fromJson(j['user'] as Map<String, dynamic>),
    voiceProfile: j['voiceProfile'] == null
        ? null
        : VoiceProfile.fromJson(j['voiceProfile'] as Map<String, dynamic>),
    billing: BillingInfo.tryParse(j['billing']),
  );
}

/// `POST /api/auth/signup` and `/login`.
class AuthResult {
  const AuthResult({required this.token, required this.user});

  final String token;
  final ApiUser user;

  factory AuthResult.fromJson(Map<String, dynamic> j) => AuthResult(
    token: j['token'] as String,
    user: ApiUser.fromJson(j['user'] as Map<String, dynamic>),
  );
}

/// `POST /api/catalog/songs` (201): the new song (`generating`) and the
/// import job to poll.
class CatalogImportResult {
  const CatalogImportResult({required this.song, required this.jobId});

  final Song song;
  final String jobId;

  factory CatalogImportResult.fromJson(Map<String, dynamic> j) =>
      CatalogImportResult(song: Song.fromJson(j['song'] as Map<String, dynamic>), jobId: j['jobId'] as String);
}

/// `POST /api/songs/:id/generate` (202).
class GenerateStart {
  const GenerateStart({required this.jobId, required this.status, required this.existing});

  final String jobId;
  final JobStatus status;

  /// True when a job was already running for the song.
  final bool existing;

  factory GenerateStart.fromJson(Map<String, dynamic> j) => GenerateStart(
    jobId: j['jobId'] as String,
    status: JobStatus.fromJson(j['status'] as String? ?? 'queued'),
    existing: (j['existing'] as bool?) ?? false,
  );
}

enum JobStatus {
  queued,
  running,
  done,
  failed;

  static JobStatus fromJson(String v) =>
      JobStatus.values.firstWhere((s) => s.name == v, orElse: () => JobStatus.running);

  bool get finished => this == done || this == failed;
}

/// Generation steps, in order: (downloading →) composing → recording_voices → splitting_parts
/// (→ converting_voice) → done. `downloading` is only used by catalog imports, `converting_voice`
/// only by own-voice songs.
enum JobStep {
  downloading('downloading'),
  composing('composing'),
  recordingVoices('recording_voices'),
  splittingParts('splitting_parts'),
  convertingVoice('converting_voice'),
  done('done');

  const JobStep(this.wire);
  final String wire;

  static JobStep fromJson(String? v) =>
      JobStep.values.firstWhere((s) => s.wire == v, orElse: () => JobStep.composing);
}

/// `GET /api/jobs/:id`.
class JobView {
  const JobView({
    required this.id,
    required this.songId,
    required this.status,
    required this.progress,
    required this.step,
    this.error,
    this.song,
  });

  final String id;
  final String songId;
  final JobStatus status;

  /// 0..100, only goes up.
  final int progress;
  final JobStep step;

  /// Set when [status] is `failed`.
  final String? error;

  /// The finished song (with `audio`), set when [status] is `done`.
  final Song? song;

  factory JobView.fromJson(Map<String, dynamic> j) {
    final err = j['error'];
    return JobView(
      id: j['id'] as String,
      songId: j['songId'] as String,
      status: JobStatus.fromJson(j['status'] as String),
      progress: (j['progress'] as num?)?.toInt() ?? 0,
      step: JobStep.fromJson(j['step'] as String?),
      // Accept both a plain string and the `{code, message}` error shape.
      error: err is String ? err : (err is Map ? err['message'] as String? : null),
      song: j['song'] is Map<String, dynamic> && (j['song'] as Map).containsKey('lines')
          ? Song.fromJson(j['song'] as Map<String, dynamic>)
          : null,
    );
  }
}

/// `POST /api/voice/analyze`.
class VoiceAnalysis {
  const VoiceAnalysis({
    required this.lowestMidi,
    required this.highestMidi,
    required this.comfortLowMidi,
    required this.comfortHighMidi,
    required this.voiceType,
    required this.stability,
    required this.rangeSemitones,
    required this.heldNotes,
    required this.voicedMs,
    required this.profile,
  });

  final int lowestMidi;
  final int highestMidi;
  final int comfortLowMidi;
  final int comfortHighMidi;
  final VoiceType voiceType;
  final int stability;
  final int rangeSemitones;
  final int heldNotes;
  final int voicedMs;

  /// A ready-to-save profile (accuracy 0, consentVerified false).
  final VoiceProfile profile;

  factory VoiceAnalysis.fromJson(Map<String, dynamic> j) => VoiceAnalysis(
    lowestMidi: (j['lowestMidi'] as num).toInt(),
    highestMidi: (j['highestMidi'] as num).toInt(),
    comfortLowMidi: (j['comfortLowMidi'] as num).toInt(),
    comfortHighMidi: (j['comfortHighMidi'] as num).toInt(),
    voiceType: VoiceType.fromJson(j['voiceType'] as String),
    stability: (j['stability'] as num).toInt(),
    rangeSemitones: (j['rangeSemitones'] as num?)?.toInt() ??
        ((j['highestMidi'] as num) - (j['lowestMidi'] as num)).toInt(),
    heldNotes: (j['heldNotes'] as num?)?.toInt() ?? 0,
    voicedMs: (j['voicedMs'] as num?)?.toInt() ?? 0,
    profile: VoiceProfile.fromJson(j['profile'] as Map<String, dynamic>),
  );
}
