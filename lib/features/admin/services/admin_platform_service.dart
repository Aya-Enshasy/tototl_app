import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/token_storage.dart';

/// API-backed admin operations. Write requests are deliberately not retried.
/// A timeout after a mutation is ambiguous: refresh the authoritative record
/// instead of replaying a creation, price change, or moderation operation.
class AdminPlatformService {
  AdminPlatformService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;

  Future<Options> _auth() async {
    final token = await TokenStorage.getAccessToken();
    if (token == null || token.trim().isEmpty) {
      throw const AdminPlatformException('Please sign in again.');
    }
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  static dynamic unwrap(dynamic response) {
    if (response is! Map) {
      throw const FormatException('Invalid API response.');
    }
    final body = Map<String, dynamic>.from(response);
    if (body['success'] == false) {
      throw AdminPlatformException(
        body['message']?.toString() ?? 'The server rejected the request.',
      );
    }
    if (!body.containsKey('data')) {
      throw const FormatException('Missing server data.');
    }
    return body['data'];
  }

  Future<dynamic> _get(String path, {Map<String, dynamic>? query}) async {
    try {
      final result = await _api.getOnce(path,
        queryParameters: query, options: await _auth());
      return unwrap(result.data);
    } on DioException catch (error) {
      throw _problem(error, action: false);
    }
  }

  Future<dynamic> _write(String method, String path,
      {Map<String, dynamic>? data}) async {
    try {
      final options = await _auth();
      final response = method == 'PATCH'
          ? await _api.patch(path, data: data, options: options)
          : await _api.post(path, data: data, options: options);
      return unwrap(response.data);
    } on DioException catch (error) {
      throw _problem(error, action: true);
    }
  }

  static AdminPlatformException _problem(DioException error,
      {required bool action}) {
    final status = error.response?.statusCode;
    final raw = error.response?.data;
    final body = raw is Map ? raw : const {};
    if (status == 401) {
      return const AdminPlatformException('Please sign in again.');
    }
    if (status == 403) {
      return const AdminPlatformException('Administrator permission is required.');
    }
    if (status == 404) {
      return const AdminPlatformException('The server record was not found.');
    }
    if (status == 422) {
      return AdminPlatformException(
        body['message']?.toString() ?? 'The server rejected these values.',
      );
    }
    if (status == 429) {
      return const AdminPlatformException('The server is busy. Retry later.');
    }
    return AdminPlatformException(action
        ? 'The outcome is unknown. Refresh before attempting this action again.'
        : 'Unable to load server data. Please try refreshing.');
  }

  Future<Map<String, dynamic>> statistics() async =>
      _map(await _get(ApiEndpoints.adminStatistics));

  Future<AdminPlatformPage> jobPostings(int page) async =>
      AdminPlatformPage.parse(await _get(ApiEndpoints.adminAllJobPostings,
          query: {'page': page}));

  Future<AdminPlatformPage> applications(int page) async =>
      AdminPlatformPage.parse(await _get(ApiEndpoints.adminAllApplications,
          query: {'page': page}));

  Future<AdminPlatformPage> reviews(int page) async =>
      AdminPlatformPage.parse(await _get(ApiEndpoints.adminAllReviews,
          query: {'page': page}));

  Future<List<Map<String, dynamic>>> plans() async {
    final data = await _get(ApiEndpoints.adminSubscriptionPlans);
    if (data is! List) throw const FormatException('Unexpected plan list.');
    return data.whereType<Map>().map(_map).toList(growable: false);
  }

  Future<void> moderateReview(int reviewId, {required bool hide}) async {
    if (reviewId <= 0) throw ArgumentError.value(reviewId, 'reviewId');
    await _write('POST', hide
        ? ApiEndpoints.adminHideReview(reviewId)
        : ApiEndpoints.adminUnhideReview(reviewId));
  }

  Future<void> createPlan(Map<String, dynamic> data) async {
    await _write('POST', ApiEndpoints.adminSubscriptionPlans, data: data);
  }

  Future<void> updatePlan(int id, Map<String, dynamic> data) async {
    if (id <= 0) throw ArgumentError.value(id, 'id');
    await _write('PATCH', ApiEndpoints.adminSubscriptionPlan(id), data: data);
  }

  Future<void> syncPlan(int id) async {
    if (id <= 0) throw ArgumentError.value(id, 'id');
    await _write('POST', ApiEndpoints.adminSyncSubscriptionPlan(id));
  }

  static Map<String, dynamic> _map(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const FormatException('Expected an object from the server.');
  }
}

class AdminPlatformPage {
  const AdminPlatformPage({
    required this.items,
    required this.page,
    required this.lastPage,
    required this.total,
  });

  final List<Map<String, dynamic>> items;
  final int page;
  final int lastPage;
  final int total;

  bool get hasNextPage => page < lastPage;

  static int _positive(dynamic value, int fallback) {
    final parsed = int.tryParse(value?.toString() ?? '');
    return parsed == null || parsed < 1 ? fallback : parsed;
  }

  static AdminPlatformPage parse(dynamic raw) {
    // Laravel LengthAwarePaginator is nested under envelope.data.
    // Some list endpoints are unpaginated; never infer fake next pages.
    final map = raw is Map ? Map<String, dynamic>.from(raw) : null;
    final data = map?['data'] ?? raw;
    if (data is! List) throw const FormatException('Expected a paginated list.');
    final page = _positive(map?['current_page'], 1);
    final last = _positive(map?['last_page'], 1);
    final count = int.tryParse(map?['total']?.toString() ?? '') ?? data.length;
    return AdminPlatformPage(
      items: data.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e)).toList(growable: false),
      page: page,
      lastPage: last < page ? page : last,
      total: count,
    );
  }
}

class AdminPlatformException implements Exception {
  const AdminPlatformException(this.message);
  final String message;
  @override
  String toString() => message;
}
