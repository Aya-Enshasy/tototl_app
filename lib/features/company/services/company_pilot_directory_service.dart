import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';

/// Read-only search plus explicitly user-initiated invites. Never automatically
/// retry a POST: the backend might have sent the invitation before an error.
class CompanyPilotDirectoryService {
  CompanyPilotDirectoryService(this.api);
  final ApiClient api;

  Future<Options> _auth() async {
    final token = await TokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      throw StateError('Please sign in to continue.');
    }
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Future<DirectoryPage> list({
    String search = '', String country = '', String state = '', String city = '',
    String sort = 'top_rated', int page = 1,
    int? minExperienceYears, double? minRating,
    List<String> capabilities = const [],
    List<String> licenseTypes = const [],
  }) async {
    final query = <String, dynamic>{
      'page': page.clamp(1, 10000), 'per_page': 15,
      'sort': ['top_rated', 'most_missions', 'newest'].contains(sort)
          ? sort : 'top_rated',
      if (search.trim().isNotEmpty) 'search': (search.trim().length > 100 ? search.trim().substring(0, 100) : search.trim()),
      if (country.trim().isNotEmpty) 'country': country.trim(),
      if (state.trim().isNotEmpty) 'state': state.trim(),
      if (city.trim().isNotEmpty) 'city': city.trim(),
      if (minExperienceYears != null)
        'min_experience_years': minExperienceYears.clamp(0, 80),
      if (minRating != null) 'min_rating': minRating.clamp(0, 5),
      if (capabilities.isNotEmpty) 'capabilities[]': capabilities,
      if (licenseTypes.isNotEmpty) 'license_types[]': licenseTypes,
    };
    final response = await api.get('/company/pilots',
        queryParameters: query, options: await _auth());
    return parseDirectoryPage(response.data, fallbackPage: page);

  }

  /// Only consumes data sent by the documented API; supports both the older
  /// data-list + meta form and the Laravel nested paginator form.
  /// Keeping this pure makes it possible to test without hitting the server.
  static DirectoryPage parseDirectoryPage(dynamic payload, {int fallbackPage = 1}) {
    if (payload is! Map || payload['success'] != true) {
      throw const FormatException('Invalid pilot directory response.');
    }
    final raw = payload['data'];
    final entries = raw is List ? raw : (raw is Map ? raw['data'] : null);
    if (entries is! List) throw const FormatException('Invalid pilot directory rows.');
    final paginator = raw is Map ? raw : const <String, dynamic>{};
    final meta = payload['meta'] is Map ? payload['meta'] as Map :
        (paginator['meta'] is Map ? paginator['meta'] as Map : const {});
    return DirectoryPage(
      pilots: [for (final row in entries) if (row is Map)
        Map<String, dynamic>.from(row)],
      currentPage: _number(paginator['current_page']) ??
          _number(meta['current_page']) ?? fallbackPage,
      lastPage: _number(paginator['last_page']) ??
          _number(meta['last_page']) ?? fallbackPage,
      hiddenByPlan: _number(meta['hidden_by_plan']) ??
          _number(paginator['hidden_by_plan']) ?? 0,
    );
  }

  Future<Map<String, dynamic>> facets() async {
    final response = await api.get('/company/pilots/facets',
        options: await _auth());
    final raw = _body(response.data)['data'];
    return raw is Map ? Map<String, dynamic>.from(raw) : {};
  }

  Future<Map<String, dynamic>> profile(int pilotId) async {
    final response = await api.get('/company/pilots/$pilotId',
        options: await _auth());
    final raw = _body(response.data)['data'];
    if (raw is! Map) throw const FormatException('Pilot profile unavailable.');
    return Map<String, dynamic>.from(raw);
  }

  Future<List<Map<String, dynamic>>> publishedJobs() async {
    final response = await api.get('/company/job-postings',
        queryParameters: {'status': 'published', 'per_page': 50, 'page': 1},
        options: await _auth());
    final raw = _body(response.data)['data'];
    final rows = raw is List ? raw : (raw is Map ? raw['data'] : null);
    if (rows is! List) return [];
    return [for (final e in rows) if (e is Map && e['status'] == 'published')
      Map<String, dynamic>.from(e)];
  }

  Future<void> invite({required int pilotId, required int jobPostingId,
      String message = ''}) async {
    final response = await api.post('/company/pilots/$pilotId/invitations',
      data: {'job_posting_id': jobPostingId,
        if (message.trim().isNotEmpty)
          'message': (message.trim().length > 500 ? message.trim().substring(0, 500) : message.trim())},
      options: await _auth());
    _body(response.data);
  }

  Map<String, dynamic> _body(dynamic data) {
    if (data is! Map) throw const FormatException('Unexpected server response.');
    final body = Map<String, dynamic>.from(data);
    if (body['success'] != true) {
      throw StateError(body['message']?.toString() ?? 'Request failed.');
    }
    return body;
  }

  static int? _number(dynamic value) => value is num
      ? value.toInt() : int.tryParse(value?.toString() ?? '');
}

class DirectoryPage {
  const DirectoryPage({required this.pilots, required this.currentPage,
    required this.lastPage, required this.hiddenByPlan});
  final List<Map<String, dynamic>> pilots;
  final int currentPage;
  final int lastPage;
  final int hiddenByPlan;
}
