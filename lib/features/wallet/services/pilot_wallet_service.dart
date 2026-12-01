import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/token_storage.dart';
import '../models/pilot_wallet_models.dart';

/// All wallet amounts, availability and withdrawal statuses come from Laravel.
/// Mutations have no automatic retries and cannot be sent without a deliberate
/// user action. The client never assumes a successful payout from HTTP 201.
class PilotWalletService {
  const PilotWalletService(this.api);
  final ApiClient api;

  Future<Options> _auth() async {
    final token = await TokenStorage.getAccessToken();
    if (token == null || token.isEmpty) {
      throw const WalletServiceException('Please sign in again.');
    }
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Map<String, dynamic> _envelope(Object? raw) {
    if (raw is! Map) throw const WalletServiceException('Invalid server response.');
    final result = Map<String, dynamic>.from(raw);
    if (result['success'] != true) {
      throw WalletServiceException(result['message']?.toString() ?? 'Request failed.');
    }
    return result;
  }

  Map<String, dynamic> _map(Object? value) {
    if (value is! Map) throw const WalletServiceException('Missing server data.');
    return Map<String, dynamic>.from(value);
  }

  List<Map<String, dynamic>> _items(Object? value, {String? nestedKey}) {
    final raw = value is Map ? (value[nestedKey] ?? value['data']) : value;
    if (raw is! List) throw const WalletServiceException('Invalid list response.');
    return raw.whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> _get(String path, {Map<String, dynamic>? query}) async {
    try {
      final result = await api.get(path, options: await _auth(), queryParameters: query);
      return _envelope(result.data);
    } on DioException catch (error) {
      throw WalletServiceException.fromDio(error);
    }
  }

  Future<Map<String, dynamic>> _post(String path, Object? data) async {
    try {
      final result = await api.post(path, options: await _auth(), data: data);
      return _envelope(result.data);
    } on DioException catch (error) {
      throw WalletServiceException.fromDio(error);
    }
  }

  Future<PilotWalletSummary> wallet() async => PilotWalletSummary.fromJson(
      _map((await _get(ApiEndpoints.pilotWallet))['data']));

  Future<List<PilotWithdrawalMethod>> methods({required String amount}) async {
    return _items((await _get(ApiEndpoints.pilotWithdrawalMethods,
        query: {'amount': amount}))['data'])
        .map(PilotWithdrawalMethod.fromJson).where((m) => m.id > 0).toList();
  }

  Future<List<PilotPayoutAccount>> accounts() async {
    return _items((await _get(ApiEndpoints.pilotPayoutAccounts))['data'])
        .map(PilotPayoutAccount.fromJson).where((a) => a.id > 0).toList();
  }

  Future<PilotPayoutAccount> saveAccount({
    required int methodId,
    required String label,
    required Map<String, String> destination,
  }) async {
    final body = await _post(ApiEndpoints.pilotPayoutAccounts, {
      'withdrawal_method_id': methodId,
      'label': label,
      'destination': destination,
    });
    return PilotPayoutAccount.fromJson(_map(body['data']));
  }

  Future<PilotWithdrawal> requestWithdrawal({
    required String amount,
    required int methodId,
    int? accountId,
    Map<String, String>? destination,
  }) async {
    final body = await _post(ApiEndpoints.pilotWithdrawals, {
      'amount': amount,
      'withdrawal_method_id': methodId,
      if (accountId != null) 'payout_account_id': accountId,
      if (accountId == null && destination != null) 'destination': destination,
    });
    return PilotWithdrawal.fromJson(_map(body['data']));
  }

  Future<List<PilotWithdrawal>> withdrawals() async {
    return _items((await _get(ApiEndpoints.pilotWithdrawals))['data'])
        .map(PilotWithdrawal.fromJson).where((w) => w.id > 0).toList();
  }

  Future<List<WalletTransaction>> transactions() async {
    return _items((await _get(ApiEndpoints.pilotWalletTransactions))['data'],
      nestedKey: 'transactions')
        .map(WalletTransaction.fromJson).toList();
  }

  Future<void> cancelWithdrawal(int id) async {
    await _post(ApiEndpoints.cancelPilotWithdrawal(id), null);
  }

  Future<void> removeAccount(int id) async {
    try {
      final result = await api.delete(
        ApiEndpoints.pilotPayoutAccount(id), options: await _auth());
      _envelope(result.data);
    } on DioException catch (error) {
      throw WalletServiceException.fromDio(error);
    }
  }
}

class WalletServiceException implements Exception {
  const WalletServiceException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  factory WalletServiceException.fromDio(DioException error) {
    final http = error.response?.statusCode;
    final raw = error.response?.data;
    if (http == 429) {
      return const WalletServiceException('Too many requests. Try again shortly.');
    }
    if (http == 401) return const WalletServiceException('Please sign in again.');
    if (http == 403) return const WalletServiceException('This account cannot use this service.');
    if (raw is Map) {
      final errors = raw['errors'];
      if (errors is Map) {
        for (final value in errors.values) {
          final first = value is List && value.isNotEmpty ? value.first : value;
          if (first is String && first.isNotEmpty && !first.contains('<')) {
            return WalletServiceException(first, statusCode: http);
          }
        }
      }
      final message = raw['message'];
      if (message is String && message.isNotEmpty && message.length < 220 &&
          !message.contains('<')) {
        return WalletServiceException(message, statusCode: http);
      }
    }
    return const WalletServiceException('The wallet service is unavailable. Retry later.');
  }

  @override
  String toString() => message;
}
