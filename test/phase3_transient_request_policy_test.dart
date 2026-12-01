import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/transient_request_policy.dart';

DioException failure(int status, {String? retryAfter, Object? data}) {
  final request = RequestOptions(path: '/v1/company/contracts/12');
  return DioException(
    requestOptions: request,
    response: Response<dynamic>(
      requestOptions: request,
      statusCode: status,
      data: data,
      headers: Headers.fromMap(
        retryAfter == null ? {} : {'retry-after': [retryAfter]},
      ),
    ),
    type: DioExceptionType.badResponse,
  );
}

void main() {
  test('all transient GET errors remain in shimmer during bounded recovery', () {
    for (final code in [408, 425, 429, 500, 502, 503, 504]) {
      expect(TransientRequestPolicy.shouldRetryGet(failure(code)), isTrue,
          reason: 'GET HTTP $code is recoverable');
    }
    expect(TransientRequestPolicy.maxGetAttempts, 6);
    expect(TransientRequestPolicy.maxGetRecoveryWindow, const Duration(seconds: 90));
  });

  test('401 403 404 and validation 422 are never retried blindly', () {
    for (final code in [400, 401, 403, 404, 409, 422]) {
      expect(TransientRequestPolicy.shouldRetryGet(failure(code)), isFalse);
    }
    expect(TransientRequestPolicy.shouldRetryGet(failure(403,
        data: '<html>Just a moment - Cloudflare</html>')), isTrue);
  });

  test('Cloudflare challenge in an HTTP 200 is NOT success', () {
    expect(TransientRequestPolicy.isCloudflareChallenge(
        '<!doctype html><title>Just a moment...</title>'), isTrue);
    expect(TransientRequestPolicy.isCloudflareChallenge(
        {'success': true, 'data': []}), isFalse);
    expect(TransientRequestPolicy.isCloudflareChallenge(
        '<p>normal html</p>'), isFalse);
  });

  test('respects server Retry-After without unlimited waiting', () {
    expect(TransientRequestPolicy.delayFor(failure(429, retryAfter: '25'), 1),
        const Duration(seconds: 25));
    expect(TransientRequestPolicy.delayFor(failure(429, retryAfter: '600'), 1),
        const Duration(seconds: 60));
    expect(TransientRequestPolicy.delayFor(failure(500), 1),
        const Duration(milliseconds: 1200));
    expect(TransientRequestPolicy.delayFor(failure(500), 5),
        const Duration(seconds: 15));
  });

  test('HTTP-date Retry-After is parsed in UTC, not local timezone', () {
    final date = HttpDateParser.tryParse('Wed, 21 Oct 2015 07:28:00 GMT');
    expect(date, DateTime.utc(2015, 10, 21, 7, 28));
    expect(HttpDateParser.tryParse('Wed, 40 Oct 2015 07:28:00 GMT'), isNull);
  });
}
