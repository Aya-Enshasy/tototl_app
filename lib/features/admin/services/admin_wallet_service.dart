import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/token_storage.dart';

/// Only the authenticated administrator sees payout destination details.
/// A status change is a one-shot POST with no automatic retry.
class AdminWalletService {
  const AdminWalletService(this.api);
  final ApiClient api;

  Future<Options> _auth() async {
    final token = await TokenStorage.getAccessToken();
    if (token == null || token.trim().isEmpty) throw StateError('Sign in again.');
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Map<String, dynamic> _parse(Object? raw) {
    if (raw is! Map) throw const FormatException('Invalid response.');
    final data = Map<String, dynamic>.from(raw);
    if (data['success'] != true) {
      throw StateError(data['message']?.toString() ?? 'Operation failed.');
    }
    return data;
  }

  Future<List<Map<String, dynamic>>> queue() async {
    try {
      final response = await api.get(ApiEndpoints.adminWalletWithdrawals,
        options: await _auth());
      final raw = _parse(response.data)['data'];
      if (raw is! List) throw const FormatException('Invalid withdrawal queue.');
      return raw.whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item)).toList();
    } on DioException catch (e) {
      throw StateError('Withdrawals unavailable (HTTP ${e.response?.statusCode ?? 'network'}).');
    }
  }

  Future<Map<String, dynamic>> details(int id) async {
    try {
      final response = await api.get(ApiEndpoints.adminWalletWithdrawal(id),
        options: await _auth());
      final raw = _parse(response.data)['data'];
      if (raw is! Map) throw const FormatException('Invalid withdrawal details.');
      return Map<String, dynamic>.from(raw);
    } on DioException catch (e) {
      throw StateError('Unable to read withdrawal (HTTP ${e.response?.statusCode ?? 'network'}).');
    }
  }

  Future<void> act(int id, String action, {String? note, String? reference}) async {
    final route = switch (action) {
      'approve' => ApiEndpoints.approveAdminWithdrawal(id),
      'reject' => ApiEndpoints.rejectAdminWithdrawal(id),
      'paid' => ApiEndpoints.paidAdminWithdrawal(id),
      'reverse' => ApiEndpoints.reverseAdminWithdrawal(id),
      _ => throw ArgumentError('Invalid withdrawal action.'),
    };
    if (action == 'paid' && (reference?.trim().isEmpty ?? true)) {
      throw ArgumentError('Transaction reference is required.');
    }
    if (action == 'reverse' && (note?.trim().isEmpty ?? true)) {
      throw ArgumentError('A reversal reason is required.');
    }
    final body = switch (action) {
      'approve' => null,
      'reject' => <String, dynamic>{'notes': note?.trim()},
      'paid' => <String, dynamic>{'reference': reference?.trim(), 'notes': note?.trim()},
      'reverse' => <String, dynamic>{'reason': note?.trim()},
      _ => null,
    };
    try {
      final response = await api.post(route, data: body,
          options: await _auth());
      _parse(response.data);
    } on DioException catch (e) {
      // For a lost response, the UI must reload the row BEFORE any retry.
      throw StateError('Action status unconfirmed (HTTP ${e.response?.statusCode ?? 'network'}). '
          'Check the request before trying again.');
    }
  }
}
