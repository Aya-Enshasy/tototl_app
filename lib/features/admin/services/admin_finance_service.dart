import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/storage/token_storage.dart';

/// Server-authoritative administration. There are no implicit requests on
/// application launch, and never any automatic replay of financial mutations.
class AdminFinanceService {
  const AdminFinanceService(this.api);

  final ApiClient api;

  Future<Options> _auth() async {
    final token = await TokenStorage.getAccessToken();
    if (token == null || token.trim().isEmpty) {
      throw StateError('Sign in again to manage finances.');
    }
    return Options(headers: {'Authorization': 'Bearer $token'});
  }

  Object? _unwrap(Object? raw) {
    if (raw is! Map) throw const FormatException('Unexpected server response.');
    final body = Map<String, dynamic>.from(raw);
    if (body['success'] == false) {
      throw StateError(body['message']?.toString() ?? 'Server rejected the request.');
    }
    if (!body.containsKey('data')) throw const FormatException('Missing data from server.');
    return body['data'];
  }

  Map<String, dynamic> _asMap(Object? value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    throw const FormatException('Unexpected object returned by server.');
  }

  List<Map<String, dynamic>> _asList(Object? value) {
    // Supports both plain lists and Laravel's paginated {data: [...]}.
    final raw = value is Map ? value['data'] : value;
    if (raw is! List) throw const FormatException('Unexpected list returned by server.');
    return raw.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
  }

  Future<Object?> _get(String route, {Map<String, dynamic>? query}) async {
    try {
      final response = await api.get(route, queryParameters: query, options: await _auth());
      return _unwrap(response.data);
    } on DioException catch (error) {
      throw _safeError(error, mutation: false);
    }
  }

  Future<Object?> _write(String route, {Map<String, dynamic>? data, bool patch = false}) async {
    try {
      final auth = await _auth();
      final response = patch
          ? await api.patch(route, data: data, options: auth)
          : await api.post(route, data: data, options: auth);
      return _unwrap(response.data);
    } on DioException catch (error) {
      throw _safeError(error, mutation: true);
    }
  }

  StateError _safeError(DioException error, {required bool mutation}) {
    final status = error.response?.statusCode;
    final body = error.response?.data;
    final message = body is Map ? body['message']?.toString() : null;
    final hint = switch (status) {
      401 => 'Session expired. Sign in again.',
      403 => 'Administrator permission is required.',
      404 => 'The requested record was not found.',
      422 => message ?? 'Invalid values or this transition is not permitted.',
      429 => 'Server is rate limiting requests. Retry after the cooldown.',
      _ => mutation
          ? 'The result is not confirmed. Refresh the record before any retry.'
          : 'Unable to load the record. Please refresh.',
    };
    return StateError(hint);
  }

  Future<Map<String, dynamic>> payment(int id) async =>
      _asMap(await _get(ApiEndpoints.adminFinancePayment(id)));
  Future<Map<String, dynamic>> contract(int id) async =>
      _asMap(await _get(ApiEndpoints.adminFinanceContract(id)));
  Future<List<Map<String, dynamic>>> ledger(int contractId) async {
    final data = await _get(ApiEndpoints.adminContractLedger(contractId));
    if (data is List) return _asList(data);
    if (data is Map) {
      if (data['ledger'] is List) return _asList(data['ledger']);
      if (data['entries'] is List) return _asList(data['entries']);
      return _asList(data);
    }
    throw const FormatException('Unexpected contract ledger response.');
  }
  Future<List<Map<String, dynamic>>> decisions(int contractId) async {
    final data = await _get(ApiEndpoints.adminContractAdjudications(contractId));
    if (data is Map && data['decisions'] is List) return _asList(data['decisions']);
    return _asList(data);
  }

  Future<void> openDispute(int contractId, String reason) async {
    await _write(ApiEndpoints.adminContractDispute(contractId), data: {'reason': reason});
  }
  Future<void> resolveDispute(int contractId) async {
    await _write(ApiEndpoints.adminResolveDispute(contractId));
  }

  Future<Map<String, dynamic>> recordDecision(
    int contractId, {
    required String reason,
    required String decision,
    String? pilotEntitlement,
    Map<String, String>? dispositions,
    int? supersedes,
  }) async {
    // Amount is a decimal string in the UI, converted only at the JSON edge.
    final amount = pilotEntitlement?.trim();
    final parsed = amount == null || amount.isEmpty ? null : num.tryParse(amount);
    if (amount != null && amount.isNotEmpty && (parsed == null || parsed < 0)) {
      throw ArgumentError('Pilot entitlement must be a valid non-negative amount.');
    }
    final payload = <String, dynamic>{'reason': reason, 'decision': decision.trim()};
    if (parsed != null) payload['pilot_entitlement'] = parsed;
    if (dispositions != null && dispositions.isNotEmpty) {
      payload['dispositions'] = dispositions;
    }
    if (supersedes != null) payload['supersedes'] = supersedes;
    return _asMap(await _write(ApiEndpoints.adminContractAdjudications(contractId), data: payload));
  }

  Future<void> executeDecision(int id) async {
    await _write(ApiEndpoints.adminExecuteAdjudication(id));
  }
  Future<void> releaseDecision(int id) async {
    await _write(ApiEndpoints.adminReleaseAdjudication(id));
  }

  Future<void> clawback(int paymentId, {required String amount, required String reason}) async {
    final parsed = num.tryParse(amount.trim());
    if (parsed == null || parsed <= 0) throw ArgumentError('Enter a positive amount.');
    if (reason.trim().isEmpty) throw ArgumentError('A written reason is required.');
    await _write(ApiEndpoints.adminPaymentClawback(paymentId),
        data: {'amount': parsed, 'reason': reason.trim()});
  }

  Future<void> refundPayment(int paymentId, {String? amount, String? reason}) async {
    final data = <String, dynamic>{};
    if (amount != null && amount.trim().isNotEmpty) {
      final parsed = num.tryParse(amount.trim());
      if (parsed == null || parsed <= 0) throw ArgumentError('Enter a positive refund amount.');
      data['amount'] = parsed;
    }
    if (reason != null && reason.trim().isNotEmpty) data['reason'] = reason.trim();
    await _write(ApiEndpoints.adminPaymentRefund(paymentId), data: data);
  }

  Future<Map<String, dynamic>> refundSubscription(int subscriptionId,
      {required String reason}) async {
    if (reason.trim().isEmpty) throw ArgumentError('Refund reason is required.');
    // The supplied HTML example includes a reason even though the OpenAPI
    // export omits requestBody; backend validation is authoritative.
    return _asMap(await _write(ApiEndpoints.adminRefundSubscription(subscriptionId),
      data: {'reason': reason.trim()}));
  }

  Future<List<Map<String, dynamic>>> withdrawalMethods({bool activeOnly = false}) async =>
      _asList(await _get(ApiEndpoints.adminWithdrawalMethods,
          query: activeOnly ? {'active_only': 1} : null));

  Future<Map<String, dynamic>> withdrawalMethod(int id) async =>
      _asMap(await _get(ApiEndpoints.adminWithdrawalMethod(id)));

  Future<Object?> withdrawalTypes() => _get(ApiEndpoints.adminWithdrawalMethodTypes);
  Future<Object?> withdrawalCountries() => _get(ApiEndpoints.adminWithdrawalMethodCountries);

  Future<Map<String, dynamic>> createWithdrawalMethod(Map<String, dynamic> form) async =>
      _asMap(await _write(ApiEndpoints.adminWithdrawalMethods, data: form));
  Future<Map<String, dynamic>> updateWithdrawalMethod(int id, Map<String, dynamic> form) async =>
      _asMap(await _write(ApiEndpoints.adminWithdrawalMethod(id), data: form, patch: true));
  Future<void> deactivateWithdrawalMethod(int id) async {
    await _write(ApiEndpoints.adminDeactivateWithdrawalMethod(id));
  }

  Future<List<Map<String, dynamic>>> paymentProviders() async =>
      _asList(await _get(ApiEndpoints.adminPaymentProviders));
  Future<List<Map<String, dynamic>>> feePolicies() async =>
      _asList(await _get(ApiEndpoints.adminFeePolicies));
  Future<Map<String, dynamic>> paymentProvider(int id) async =>
      _asMap(await _get(ApiEndpoints.adminPaymentProvider(id)));

  Future<Map<String, dynamic>> createPaymentProvider(Map<String, dynamic> payload) async {
    for (final field in ['provider_key', 'capability', 'environment']) {
      if (payload[field]?.toString().trim().isNotEmpty != true) {
        throw ArgumentError('$field is required.');
      }
    }
    return _asMap(await _write(ApiEndpoints.adminPaymentProviders, data: payload));
  }

  Future<void> deactivatePaymentProvider(int id) async {
    await _write(ApiEndpoints.adminDeactivatePaymentProvider(id));
  }

  Future<Map<String, dynamic>> feePolicy(int id) async =>
      _asMap(await _get(ApiEndpoints.adminFeePolicy(id)));

  Future<Map<String, dynamic>> createFeePolicy(Map<String, dynamic> payload) async {
    if (payload['name']?.toString().trim().isNotEmpty != true) {
      throw ArgumentError('Policy name is required.');
    }
    return _asMap(await _write(ApiEndpoints.adminFeePolicies, data: payload));
  }

  Future<Map<String, dynamic>> createFeePolicyVersion(
      int id, Map<String, dynamic> payload) async =>
      _asMap(await _write(ApiEndpoints.adminFeePolicyVersions(id), data: payload));

  Future<Map<String, dynamic>> setFeePolicyActive(
      int id, {required bool active, required String reason}) async {
    if (reason.trim().isEmpty || reason.trim().length > 2000) {
      throw ArgumentError('A reason of at most 2000 characters is required.');
    }
    return _asMap(await _write(active
      ? ApiEndpoints.adminActivateFeePolicy(id)
      : ApiEndpoints.adminDeactivateFeePolicy(id),
      data: {'reason': reason.trim()}));
  }
}
