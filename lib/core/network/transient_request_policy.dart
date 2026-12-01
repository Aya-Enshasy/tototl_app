import 'package:dio/dio.dart';

/// Read-only recovery policy. Intentionally does not authorize retries of POST,
/// PATCH, PUT or DELETE: a lost response can hide a successful mutation.
class TransientRequestPolicy {
  const TransientRequestPolicy._();

  static const int maxGetAttempts = 6;
  static const Duration maxGetRecoveryWindow = Duration(seconds: 180);

  static bool shouldRetryGet(DioException error) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.connectionError:
      case DioExceptionType.transformTimeout:
        return true;
      case DioExceptionType.cancel:
      case DioExceptionType.badCertificate:
        return false;
      case DioExceptionType.badResponse:
      case DioExceptionType.unknown:
        break;
    }
    final status = error.response?.statusCode;
    if (status == null) return error.type == DioExceptionType.unknown;
    if (status == 403) return isCloudflareChallenge(error.response?.data);
    return status == 408 || status == 425 || status == 429 ||
        status == 500 || status == 502 || status == 503 || status == 504;
  }

  /// A Cloudflare HTML challenge cannot be parsed as a successful API JSON
  /// result even when an intermediary returns HTTP 200.
  static bool isCloudflareChallenge(Object? response) {
    if (response is! String) return false;
    final value = response.trim().toLowerCase();
    if (value.isEmpty) return false;
    return value.contains('cf-chl') ||
        value.contains('cloudflare challenge') ||
        value.contains('just a moment') ||
        value.contains('challenge-platform') ||
        (value.contains('<html') && value.contains('cloudflare'));
  }

  static Duration delayFor(DioException error, int failedAttempt,
      {DateTime? now}) {
    final retryAfter = error.response?.headers.value('retry-after');
    if (retryAfter != null) {
      final asSeconds = int.tryParse(retryAfter.trim());
      if (asSeconds != null && asSeconds >= 0) {
        return Duration(seconds: asSeconds.clamp(1, 60).toInt());
      }
      final asDate = HttpDateParser.tryParse(retryAfter);
      if (asDate != null) {
        final seconds = asDate.difference(now ?? DateTime.now()).inSeconds;
        if (seconds > 0) {
          return Duration(seconds: seconds.clamp(1, 60).toInt());
        }
      }
    }
    // Progressive breathing room for a temporarily overloaded Laravel/CF API.
    const milliseconds = <int>[1200, 2500, 5000, 9500, 15000];
    final i = (failedAttempt - 1).clamp(0, milliseconds.length - 1).toInt();
    return Duration(milliseconds: milliseconds[i]);
  }
}

/// Parses Retry-After's HTTP-date form without a third-party dependency.
class HttpDateParser {
  const HttpDateParser._();

  static DateTime? tryParse(String text) {
    // The RFC 7231 HTTP-date uses a GMT timestamp, e.g.
    // Wed, 21 Oct 2015 07:28:00 GMT.
    final match = RegExp(
      r'^\w{3},\s*(\d{1,2})\s+(\w{3})\s+(\d{4})\s+(\d{2}):(\d{2}):(\d{2})\s+GMT$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (match == null) return null;
    const months = <String, int>{
      'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
      'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
    };
    final month = months[match.group(2)!.toLowerCase()];
    if (month == null) return null;
    final day = int.parse(match.group(1)!);
    final year = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6)!);
    if (day < 1 || day > 31 || hour > 23 || minute > 59 || second > 59) {
      return null;
    }
    final result = DateTime.utc(year, month, day, hour, minute, second);
    if (result.year != year || result.month != month || result.day != day) {
      return null;
    }
    return result;
  }
}
