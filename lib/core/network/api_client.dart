import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api_endpoints.dart';
import 'api_request_focus.dart';
import 'request_concurrency_gate.dart';
import 'server_throttle.dart';
import 'transient_request_policy.dart';

class ApiClient {
  // ===========================================================================
  // SINGLETON
  // ===========================================================================

  static final ApiClient _instance =
  ApiClient._internal();

  factory ApiClient() => _instance;

  late final Dio _dio;
  int _traceSerial = 0;

  // One request per resource/account while a GET is in flight. This is not
  // an HTTP cache: once completed, subsequent fetches can get fresh data.
  final Map<String, Future<Response<dynamic>>> _pendingGets = {};
  final ServerThrottle _throttle = ServerThrottle();

  /// Exposed so payment verification can wait for the same cooldown as GETs.
  Duration get rateLimitRemaining => _throttle.remaining;
  // One global FIFO gate, not one gate per screen or service instance.
  final RequestConcurrencyGate _requestGate = RequestConcurrencyGate(maxConcurrent: 2);
  DateTime _nextDispatchAt = DateTime.fromMillisecondsSinceEpoch(0);


  ApiClient._internal() {
    _dio = Dio(
      BaseOptions(
        baseUrl: ApiEndpoints.baseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 28),
        sendTimeout: const Duration(seconds: 18),
        headers: const {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
        },
        responseType: ResponseType.json,
      ),
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (
            RequestOptions options,
            RequestInterceptorHandler handler,
            ) {
          if (options.method.toUpperCase() == 'GET') {
            options.headers.putIfAbsent(
              'Cache-Control',
                  () => 'no-cache',
            );

            options.headers.putIfAbsent(
              'Pragma',
                  () => 'no-cache',
            );
          }

          if (kDebugMode) {
            final id = ++_traceSerial;
            options.extra['tototl_trace_id'] = id;
            options.extra['tototl_trace_started'] =
                DateTime.now().millisecondsSinceEpoch;
            debugPrint('[TOTOTL][API][#$id][START] '
                '${options.method.toUpperCase()} ${options.uri.path}');
          }
          handler.next(options);
        },
        onResponse: (response, handler) {
          if (kDebugMode) {
            final request = response.requestOptions;
            final id = request.extra['tototl_trace_id'] ?? '-';
            final started = request.extra['tototl_trace_started'];
            final ms = started is int
                ? DateTime.now().millisecondsSinceEpoch - started
                : -1;
            debugPrint('[TOTOTL][API][#$id][OK] '
                '${request.method} ${request.uri.path} '
                'http=${response.statusCode} elapsedMs=$ms');
          }
          handler.next(response);
        },
        onError: (
            DioException error,
            ErrorInterceptorHandler handler,
            ) {
          if (kDebugMode) {
            final request = error.requestOptions;
            final id = request.extra['tototl_trace_id'] ?? '-';
            final started = request.extra['tototl_trace_started'];
            final ms = started is int
                ? DateTime.now().millisecondsSinceEpoch - started
                : -1;
            final requestId = error.response?.headers.value('x-request-id') ??
                error.response?.headers.value('cf-ray') ?? '-';
            debugPrint('[TOTOTL][API][#$id][FAIL] '
                '${request.method} ${request.uri.path} '
                'http=${error.response?.statusCode ?? '-'} '
                'type=${error.type.name} elapsedMs=$ms '
                'serverRequestId=$requestId');
            if (error.response?.statusCode == 422) {
              final raw = error.response?.data;
              if (raw is Map) {
                final validation = raw['errors'];
                final fields = validation is Map
                    ? validation.keys.map((e) => e.toString()).toList()
                    : const <String>[];
                debugPrint('[TOTOTL][API][#$id][VALIDATION] '
                    'fields=${fields.join(',')} '
                    'code=${ApiClient.errorCodeFromDio(error) ?? '-'}');
              }
            }
          }
          // Services receive the original structured DioException.
          handler.next(error);
        },
      ),
    );
  }

  // ===========================================================================
  // GET — one in-flight read per resource/session, bounded recovery for
  // 429/5xx/network errors, no error screen while a read is still recovering.
  // ===========================================================================

  Future<Response<dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) {
    final params = (queryParameters ?? const <String, dynamic>{}).entries
        .map((e) => '${e.key}=${e.value}').toList()..sort();
    final auth = options?.headers?['Authorization']?.toString() ??
        options?.headers?['authorization']?.toString() ?? '';
    // Per-user single flight. Never print a token or include it in logs.
    final key = '$path|${params.join('&')}|$auth';
    final existing = _pendingGets[key];
    if (existing != null) {
      if (kDebugMode) {
        debugPrint('[TOTOTL][API][COALESCED] GET ${Uri.parse(path).path}');
      }
      return existing;
    }
    final future = _getWithRetry(
      path, queryParameters: queryParameters, options: options,
    );
    _pendingGets[key] = future;
    void clear() {
      if (identical(_pendingGets[key], future)) _pendingGets.remove(key);
    }
    future.then((_) => clear(), onError: (Object _, StackTrace __) => clear());
    return future;
  }

  Future<Response<dynamic>> _getWithRetry(
    String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) async {
    final startedAt = DateTime.now();
    for (var attempt = 1;
        attempt <= TransientRequestPolicy.maxGetAttempts;
        attempt++) {
      try {
        final response = await _limited(() => _dio.get<dynamic>(
          path, queryParameters: queryParameters, options: options,
        ), path);
        if (TransientRequestPolicy.isCloudflareChallenge(response.data)) {
          throw DioException(
            requestOptions: response.requestOptions,
            response: Response<dynamic>(
              requestOptions: response.requestOptions,
              statusCode: 503,
              data: 'Cloudflare challenge',
            ),
            type: DioExceptionType.badResponse,
          );
        }
        return response;
      } on DioException catch (error) {
        final elapsed = DateTime.now().difference(startedAt);
        if (!TransientRequestPolicy.shouldRetryGet(error) ||
            attempt >= TransientRequestPolicy.maxGetAttempts ||
            elapsed >= TransientRequestPolicy.maxGetRecoveryWindow) {
          rethrow;
        }
        final delay = TransientRequestPolicy.delayFor(error, attempt);
        if (elapsed + delay > TransientRequestPolicy.maxGetRecoveryWindow) {
          rethrow;
        }
        if (kDebugMode) {
          debugPrint('[TOTOTL][API][RECOVERING] '
              'GET ${Uri.parse(path).path} '
              'attempt=$attempt http=${error.response?.statusCode ?? '-'}');
        }
        await Future<void>.delayed(delay);
      }
    }
    // The loop always returns or throws.
    throw StateError('GET recovery attempts exhausted');
  }

  /// One network attempt. Interactive chat and payment recovery should not
  /// leave the user on a skeleton while the generic GET policy retries for
  /// up to three minutes. Caller may offer an explicit retry instead.
  Future<Response<dynamic>> getOnce(String path, {
    Map<String, dynamic>? queryParameters,
    Options? options,
  }) => _limited(() => _dio.get<dynamic>(path,
      queryParameters: queryParameters, options: options), path);

  // ===========================================================================
  // POST
  //
  // Mutation requests are NEVER auto-retried.
  // ===========================================================================

  Future<Response<dynamic>> post(
      String endpoint, {
        dynamic data,
        Map<String, dynamic>? queryParameters,
        Options? options,
      }) async {
    return _limited(() => _dio.post<dynamic>(
      endpoint, data: data, queryParameters: queryParameters, options: options,
    ), endpoint);
  }

  // ===========================================================================
  // PUT
  // ===========================================================================

  Future<Response<dynamic>> put(
      String endpoint, {
        dynamic data,
        Map<String, dynamic>? queryParameters,
        Options? options,
      }) async {
    return _limited(() => _dio.put<dynamic>(
      endpoint, data: data, queryParameters: queryParameters, options: options,
    ), endpoint);
  }

  // ===========================================================================
  // PATCH
  // ===========================================================================

  Future<Response<dynamic>> patch(
      String endpoint, {
        dynamic data,
        Map<String, dynamic>? queryParameters,
        Options? options,
      }) async {
    return _limited(() => _dio.patch<dynamic>(
      endpoint, data: data, queryParameters: queryParameters, options: options,
    ), endpoint);
  }

  // ===========================================================================
  // DELETE
  // ===========================================================================

  Future<Response<dynamic>> delete(
      String endpoint, {
        dynamic data,
        Map<String, dynamic>? queryParameters,
        Options? options,
      }) async {
    return _limited(() => _dio.delete<dynamic>(
      endpoint, data: data, queryParameters: queryParameters, options: options,
    ), endpoint);
  }

  /// Every request passes through one shared, paced, two-permit priority gate.
  /// During 429 cooldown requests WAIT instead of receiving an artificial 429.
  /// Writes are sent ONCE; only the read-only GET loop above can retry.
  Future<Response<dynamic>> _limited(
    Future<Response<dynamic>> Function() operation,
    String path,
  ) async {
    // Do not occupy one of the two network permits while the reverse proxy
    // has placed the account in a 429 cooldown. High-priority calls can still
    // enter the queue ahead of background reads when the window opens.
    await ApiRequestFocus.waitForBackgroundIfPaying(path);
    await _waitForCooldown();
    await ApiRequestFocus.waitForBackgroundIfPaying(path);
    if (kDebugMode && _requestGate.waitingCount > 0) {
      debugPrint('[TOTOTL][API][QUEUED] ${Uri.parse(path).path} '
          'active=${_requestGate.activeCount} '
          'waiting=${_requestGate.waitingCount}');
    }
    return _requestGate.run(() async {
      await _waitForCooldown();
      await _paceDispatch();
      // Another response may have established a cooldown during pacing.
      await _waitForCooldown();
      try {
        return await operation();
      } on DioException catch (error) {
        if (error.response?.statusCode == 429) {
          final quiet = _throttle.onRateLimited(
            serverDelay: TransientRequestPolicy.delayFor(error, 1),
          );
          if (kDebugMode) {
            debugPrint('[TOTOTL][API][THROTTLED] waitSeconds='
                '${quiet.inSeconds} incident=${_throttle.incidents}');
          }
        }
        rethrow;
      }
    }, priority: _requestPriority(path));
  }

  /// Prioritize contract-specific reads and payment mutations over home-screen
  /// dashboards, applicant listings and background pagination. The priority
  /// affects queued work only; it never interrupts an in-flight request.
  static RequestPriority _requestPriority(String path) {
    final endpoint = Uri.parse(path).path;
    final normalized = endpoint.replaceFirst(RegExp(r'^/api/v1/'), '/')
        .replaceFirst(RegExp(r'^/v1/'), '/');
    if (normalized == '/messages/conversations' ||
        RegExp(r'^/contracts/\d+/messages(?:/\d+/media)?/?$').hasMatch(normalized)) {
      return RequestPriority.foreground;
    }
    if (RegExp(r'^/company/contracts/\d+(?:/(?:quote|fund|collect(?:/\d+)?))?/?$')
        .hasMatch(normalized) ||
        normalized == '/company/payments') {
      return RequestPriority.foreground;
    }
    return RequestPriority.normal;
  }

  Future<void> _waitForCooldown() async {
    // Re-read the shared deadline: an in-flight response can extend it while
    // other requests are sleeping. A sleep is not itself a network request.
    while (true) {
      final delay = _throttle.remaining;
      if (delay <= Duration.zero) return;
      await Future<void>.delayed(delay);
    }
  }

  Future<void> _paceDispatch() async {
    final now = DateTime.now();
    final readyAt = now.isAfter(_nextDispatchAt) ? now : _nextDispatchAt;
    _nextDispatchAt = readyAt.add(_throttle.dispatchSpacing);
    final wait = readyAt.difference(now);
    if (wait > Duration.zero) await Future<void>.delayed(wait);
  }

  // ===========================================================================
  // STRUCTURED API ERROR HELPERS
  // ===========================================================================

  static String? errorCodeFromDio(
      DioException error,
      ) {
    final raw = error.response?.data;

    if (raw is! Map) {
      return null;
    }

    final body =
    Map<String, dynamic>.from(raw);

    final direct =
    body['error_code']?.toString().trim();

    if (direct != null &&
        direct.isNotEmpty) {
      return direct;
    }

    final errors = body['errors'];

    if (errors is! Map) {
      return null;
    }

    final value =
        errors['error_code'] ??
            errors['code'];

    if (value is List &&
        value.isNotEmpty) {
      final text =
      value.first.toString().trim();

      return text.isEmpty
          ? null
          : text;
    }

    final text =
        value?.toString().trim() ??
            '';

    return text.isEmpty
        ? null
        : text;
  }

  static int? retryAfterSecondsFromDio(
      DioException error,
      ) {
    final value =
    error.response?.headers.value(
      'retry-after',
    );

    if (value == null) {
      return null;
    }

    final seconds =
    int.tryParse(
      value.trim(),
    );

    if (seconds == null ||
        seconds < 0) {
      return null;
    }

    return seconds;
  }

  // ===========================================================================
  // OPTIONAL RAW DIO ACCESS
  // ===========================================================================

  Dio get dio => _dio;
}
