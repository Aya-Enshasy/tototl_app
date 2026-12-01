import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final api = ApiClient();
  late Interceptor interceptor;
  tearDown(() => api.dio.interceptors.remove(interceptor));

  Response<dynamic> successful(RequestOptions req) => Response<dynamic>(
    requestOptions: req, statusCode: 200,
    data: {'success': true, 'data': {'value': 1}},
  );
  DioException failed(RequestOptions req, int status, {String? retryAfter}) =>
      DioException(requestOptions: req, type: DioExceptionType.badResponse,
        response: Response<dynamic>(requestOptions: req, statusCode: status,
          headers: Headers.fromMap(retryAfter == null ? {} :
              {'retry-after': [retryAfter]}),
        ),
      );

  test('HTTP 500 GET recovers without reporting an intermediate failure', () async {
    var count = 0;
    interceptor = InterceptorsWrapper(onRequest: (req, handler) {
      count++;
      if (count == 1) {
        handler.reject(failed(req, 500));
      } else {
        handler.resolve(successful(req));
      }
    });
    api.dio.interceptors.insert(0, interceptor);
    final reply = await api.get('/v1/test/phase3/500');
    expect(reply.data['success'], isTrue);
    expect(count, 2, reason: 'retry GET after HTTP 500 exactly once');
  });

  test('HTTP 429 Retry-After GET waits and then recovers', () async {
    var count = 0;
    interceptor = InterceptorsWrapper(onRequest: (req, handler) {
      count++;
      if (count == 1) {
        handler.reject(failed(req, 429, retryAfter: '1'));
      } else {
        handler.resolve(successful(req));
      }
    });
    api.dio.interceptors.insert(0, interceptor);
    final watch = Stopwatch()..start();
    final reply = await api.get('/v1/test/phase3/429');
    watch.stop();
    expect(reply.statusCode, 200);
    expect(count, 2);
    expect(watch.elapsed, greaterThanOrEqualTo(const Duration(milliseconds: 900)));
  });

  test('even HTTP 200 Cloudflare HTML cannot be accepted as JSON', () async {
    var count = 0;
    interceptor = InterceptorsWrapper(onRequest: (req, handler) {
      count++;
      if (count == 1) {
        handler.resolve(Response<dynamic>(requestOptions: req,
          statusCode: 200,
          data: '<!doctype html><title>Just a moment...</title>',
        ));
      } else {
        handler.resolve(successful(req));
      }
    });
    api.dio.interceptors.insert(0, interceptor);
    final reply = await api.get('/v1/test/phase3/cloudflare');
    expect(reply.data['success'], isTrue);
    expect(count, 2);
  });

  test('ten duplicate GETs share one network operation', () async {
    var count = 0;
    interceptor = InterceptorsWrapper(onRequest: (req, handler) {
      count++;
      Future<void>.delayed(const Duration(milliseconds: 150), () {
        handler.resolve(successful(req));
      });
    });
    api.dio.interceptors.insert(0, interceptor);
    final batch = List.generate(10, (_) => api.get(
      '/v1/test/phase3/dedupe', queryParameters: {'page': 1},
    ));
    final results = await Future.wait(batch);
    expect(results.length, 10);
    expect(count, 1);
  });

  test('different GET routes are paced and never exceed two in flight', () async {
    var active = 0;
    var peak = 0;
    var count = 0;
    final dispatchedAt = <DateTime>[];
    interceptor = InterceptorsWrapper(onRequest: (req, handler) {
      count++;
      active++;
      if (active > peak) peak = active;
      dispatchedAt.add(DateTime.now());
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        active--;
        handler.resolve(successful(req));
      });
    });
    api.dio.interceptors.insert(0, interceptor);
    final replies = await Future.wait(List.generate(8, (i) => api.get(
      '/v1/test/phase3/unique/$i',
    )));
    expect(replies.length, 8);
    expect(count, 8);
    expect(peak, lessThanOrEqualTo(2),
        reason: 'the shared API queue must never exceed two active requests');
    for (var i = 1; i < dispatchedAt.length; i++) {
      expect(dispatchedAt[i].difference(dispatchedAt[i - 1]),
          greaterThanOrEqualTo(const Duration(milliseconds: 200)),
          reason: 'independent GETs must be dispatched gradually, not in bursts');
    }
  });

  test('HTTP 500 POST is sent exactly once, never automatically retried', () async {
    var count = 0;
    interceptor = InterceptorsWrapper(onRequest: (req, handler) {
      count++;
      handler.reject(failed(req, 500));
    });
    api.dio.interceptors.insert(0, interceptor);
    await expectLater(api.post('/v1/test/phase3/no-repost',
      data: {'money': 'do-not-double-charge'}), throwsA(isA<DioException>()));
    expect(count, 1);
  });
}
