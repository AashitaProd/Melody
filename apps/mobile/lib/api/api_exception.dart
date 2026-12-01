/// Error raised by [ApiClient] for every failed request.
///
/// Server errors use the API's shape `{error: {code, message, details?}}`.
/// Transport problems (no connection, DNS, CORS, timeout) are mapped to
/// [ApiException.unreachable] so screens can show one friendly message.
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.status,
    this.details,
    this.retryAfter,
  });

  /// The server could not be reached (or did not answer in time).
  const ApiException.unreachable({this.code = networkError})
    : message = unreachableMessage,
      status = null,
      details = null,
      retryAfter = null;

  static const networkError = 'network_error';
  static const timeoutError = 'timeout';
  static const badResponse = 'bad_response';

  /// 402 from `POST /api/songs/draft`: no song credits left today (only while billing is on).
  static const outOfCredits = 'out_of_credits';
  static const unreachableMessage =
      "Can't reach the SongMate server. Check your connection and try again.";

  /// Machine-readable code, e.g. `validation_error`, `ai_refused`, `not_found`.
  final String code;

  /// User-facing message. For `ai_refused` it is meant to be shown as is.
  final String message;

  /// HTTP status, or null when the server was not reached.
  final int? status;

  /// Optional `details` from the server (for `validation_error`: a list of
  /// `{path, message}`).
  final Object? details;

  /// From the `Retry-After` header (`ai_busy`).
  final Duration? retryAfter;

  bool get isUnreachable => code == networkError || code == timeoutError;
  bool get isNotFound => status == 404;
  bool get isUnauthorized => status == 401;
  bool get isOutOfCredits => code == outOfCredits;

  /// Field messages from a `validation_error`, if any.
  List<({String path, String message})> get fieldErrors {
    final d = details;
    if (d is! List) return const [];
    return [
      for (final e in d)
        if (e is Map && e['message'] is String) (path: '${e['path'] ?? ''}', message: e['message'] as String),
    ];
  }

  /// Best text to show the user: the first field error for validation
  /// problems, otherwise the server message.
  String get userMessage {
    if (code == 'validation_error') {
      final f = fieldErrors;
      if (f.isNotEmpty) return f.first.message;
    }
    return message;
  }

  @override
  String toString() => 'ApiException(${status ?? '-'} $code: $message)';
}
