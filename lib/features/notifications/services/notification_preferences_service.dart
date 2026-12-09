import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';

/// Preferences affect remote PUSH delivery, not the authenticated inbox.
/// GET/PATCH /notifications/preferences — the HTML API examples explicitly
/// describe `preferences` as an object keyed by the eight categories.
class NotificationPreferencesService {
  NotificationPreferencesService(this._client);
  final ApiClient _client;

  static const categories = <String>[
    'account', 'jobs', 'applications', 'contracts', 'payments',
    'subscriptions', 'messages', 'reminders',
  ];

  static Map<String, bool> parse(Object? response) {
    if (response is! Map || response['success'] != true) {
      throw const FormatException('Notification preferences response is invalid.');
    }
    final data = response['data'];
    final raw = data is Map ? data['preferences'] : null;
    if (raw is! Map) {
      throw const FormatException('Server did not return preferences.');
    }
    return {for (final category in categories)
      category: raw[category] is bool ? raw[category] as bool : true};
  }

  Future<Options> _options() async {
    final token = (await TokenStorage.getAccessToken())?.trim();
    if (token == null || token.isEmpty) {
      throw const FormatException('Please sign in to edit push preferences.');
    }
    return Options(headers: {'Authorization': 'Bearer $token',
      'Accept': 'application/json'});
  }

  Future<Map<String, bool>> load() async {
    final response = await _client.get('/notifications/preferences',
      options: await _options());
    return parse(response.data);
  }

  Future<Map<String, bool>> update(String category, bool enabled) async {
    if (!categories.contains(category)) {
      throw ArgumentError.value(category, 'category', 'Unsupported category');
    }
    final response = await _client.patch('/notifications/preferences',
      data: <String, dynamic>{'preferences': <String, bool>{category: enabled}},
      options: await _options());
    return parse(response.data);
  }
}
