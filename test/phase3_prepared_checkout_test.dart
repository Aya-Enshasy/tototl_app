import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/api_client.dart';
import 'package:tototl_app/features/company/models/company_contract_model.dart';
import 'package:tototl_app/features/company/services/company_checkout_prewarmer.dart';
import 'package:tototl_app/features/company/services/company_collection_service.dart';

final stripe = Uri.parse('https://checkout.stripe.com/c/pay/cs_test_prepared');

CompanyContractModel contract({String status = 'accepted',
    String? paymentStatus}) => CompanyContractModel.fromJson({
      'id': 12,
      'status': status,
      'amount': '1200.00',
      'currency': 'USD',
      'payments': paymentStatus == null ? [] : [
        {'id': 33, 'status': paymentStatus, 'contract_id': 12},
      ],
    });

class MemoryCheckoutStore implements CheckoutPreparationStore {
  int? attempt;
  Uri? uri;
  Map<String, dynamic>? quote;
  bool uncertain = false;
  bool markFails = false;
  @override Future<int?> readAttempt(int id) async => attempt;
  @override Future<Uri?> readCheckout(int id) async => uri;
  @override Future<Map<String, dynamic>?> readQuote(int id) async => quote;
  @override Future<bool> readUncertain(int id) async => uncertain;
  @override Future<void> saveAttempt(int id, int value) async { attempt = value; }
  @override Future<void> saveCheckout(int id, Uri value) async { uri = value; }
  @override Future<void> saveQuote(int id, Map<String, dynamic> value) async { quote = value; }
  @override Future<void> clearAttempt(int id) async { attempt = null; }
  @override Future<void> clearCheckout(int id) async { uri = null; }
  @override Future<void> clearQuote(int id) async { quote = null; }
  @override Future<void> markUncertain(int id) async {
    if (markFails) throw StateError('secure storage unavailable');
    uncertain = true;
  }
  @override Future<void> clearUncertain(int id) async { uncertain = false; }
}

class FakeCollection extends CompanyCollectionService {
  FakeCollection() : super(ApiClient());
  int quotes = 0;
  int funds = 0;
  int pendingChecks = 0;
  int recovers = 0;
  int? existingAttempt;
  bool failFund = false;
  bool failPendingCheck = false;
  bool incompleteFundResponse = false;
  bool knownAttemptWithoutUrl = false;
  Completer<void>? fundGate;
  @override
  Future<ContractFundingSnapshot?> keyedAttempt(int id, String key) async => null;
  @override
  Future<ContractFundingSnapshot?> latestActionableAttempt(int id) async {
    pendingChecks++;
    if (failPendingCheck) throw StateError('payment status temporarily unavailable');
    if (existingAttempt == null) return null;
    return ContractFundingSnapshot(
        contractStatus: 'accepted', paymentStatus: 'pending',
        paymentId: existingAttempt, checkoutUri: stripe);
  }
  @override
  Future<int?> findPendingAttemptForContract(int id) async => existingAttempt;
  @override
  Future<Uri?> recoverExistingCheckout(int id, {int? paymentId}) async {
    recovers++;
    return stripe;
  }
  @override
  Future<Map<String, dynamic>> quote(int id) async {
    quotes++;
    return {
      'quote_reference': 'quote_123',
      'currency': 'USD',
      'total_payable_amount': '1284.00',
      'expires_at': DateTime.now().add(const Duration(minutes: 10)).toIso8601String(),
    };
  }
  @override
  Future<ContractFundingSnapshot> fundWithRedirect(int id, String ref,
      {String? idempotencyKey}) async {
    funds++;
    if (fundGate != null) await fundGate!.future;
    if (failFund) throw const CompanyPaymentApiException(
      operation: 'fund', statusCode: 500,
      message: 'Gateway timeout; server outcome unknown',
    );
    if (incompleteFundResponse) {
      return const ContractFundingSnapshot(
        contractStatus: 'accepted', paymentStatus: '',
      );
    }
    if (knownAttemptWithoutUrl) {
      return const ContractFundingSnapshot(
        contractStatus: 'accepted', paymentStatus: 'pending', paymentId: 33,
      );
    }
    return ContractFundingSnapshot(
      contractStatus: 'accepted', paymentStatus: 'pending',
      paymentId: 33, checkoutUri: stripe,
    );
  }
}

void main() {
  test('opening details prefetches quote without creating a Stripe attempt', () async {
    final api = FakeCollection();
    final store = MemoryCheckoutStore();
    final prepared = await CompanyCheckoutPrewarmer(api, store: store)
        .prepare(contract());
    expect(api.pendingChecks, 1);
    expect(api.quotes, 1);
    expect(api.funds, 0, reason: 'Only user payment action may POST /fund');
    expect(prepared.hasFreshQuote, isTrue);
    expect(prepared.canOpenImmediately, isFalse);
    expect(store.uncertain, isFalse);
  });

  test('existing pending payment gets resumed without another quote/fund', () async {
    final api = FakeCollection();
    final ready = await CompanyCheckoutPrewarmer(api,
        store: MemoryCheckoutStore()).prepare(contract(paymentStatus: 'pending'));
    expect(ready.canOpenImmediately, isTrue);
    expect(ready.hasFreshQuote, isFalse);
    expect(api.quotes, 0);
    expect(api.funds, 0);
    expect(api.recovers, 1);
  });

  test('pending attempt from another device blocks a fresh attempt', () async {
    final api = FakeCollection()..existingAttempt = 51;
    final store = MemoryCheckoutStore();
    final prepared = await CompanyCheckoutPrewarmer(api, store: store)
        .prepare(contract());
    expect(prepared.attemptMayExist, isTrue);
    expect(store.attempt, 51);
    expect(api.funds, 0);
    expect(api.quotes, 0);
  });

  test('legacy unknown guard is cleared only after empty authoritative /collect', () async {
    final api = FakeCollection();
    final store = MemoryCheckoutStore()..uncertain = true;
    final prepared = await CompanyCheckoutPrewarmer(api, store: store)
        .prepare(contract());
    expect(prepared.fundingRequestUnconfirmed, isFalse);
    expect(prepared.hasFreshQuote, isTrue);
    expect(api.funds, 0, reason: 'Details must never POST /fund');
    expect(api.pendingChecks, 1);
    expect(api.quotes, 1);
    expect(store.uncertain, isFalse);
  });

  test('read-only preflight 503 does not start a payment or quote', () async {
    final api = FakeCollection()..failPendingCheck = true;
    final prepared = await CompanyCheckoutPrewarmer(api,
        store: MemoryCheckoutStore()).prepare(contract());
    expect(prepared.preflightUnavailable, isTrue);
    expect(prepared.attemptMayExist, isTrue);
    expect(api.pendingChecks, 1);
    expect(api.quotes, 0);
    expect(api.funds, 0);
  });

  test('two overlapping details get exactly one preflight and quote', () async {
    final api = FakeCollection();
    final store = MemoryCheckoutStore();
    final first = CompanyCheckoutPrewarmer(api, store: store).prepare(contract());
    final second = CompanyCheckoutPrewarmer(api, store: store).prepare(contract());
    final results = await Future.wait([first, second]);
    expect(results.every((r) => r.hasFreshQuote), isTrue);
    expect(api.pendingChecks, 1);
    expect(api.quotes, 1);
    expect(api.funds, 0);
  });

  test('cached quote is reused without another quote or funding POST', () async {
    final api = FakeCollection();
    final store = MemoryCheckoutStore();
    await CompanyCheckoutPrewarmer(api, store: store).prepare(contract());
    await CompanyCheckoutPrewarmer(api, store: store).prepare(contract());
    expect(api.quotes, 1);
    expect(api.funds, 0);
  });

  test('completed contract never requests a quote or funding', () async {
    final api = FakeCollection();
    await CompanyCheckoutPrewarmer(api, store: MemoryCheckoutStore())
        .prepare(contract(status: 'completed'));
    expect(api.pendingChecks, 0);
    expect(api.quotes, 0);
    expect(api.funds, 0);
  });

  test('prepared links must be trusted and quotes cannot be stale', () {
    final snapshot = ContractFundingSnapshot(
        contractStatus: 'accepted', paymentStatus: 'pending');
    expect(PreparedCompanyCheckout(snapshot: snapshot, checkoutUri: stripe,
      preparedAt: DateTime.now().subtract(const Duration(minutes: 4)))
        .canOpenImmediately, isFalse);
    expect(PreparedCompanyCheckout(snapshot: snapshot,
      checkoutUri: Uri.parse('https://malicious.example/c/pay/a'),
      preparedAt: DateTime.now()).canOpenImmediately, isFalse);
    final ready = PreparedCompanyCheckout(
        snapshot: const ContractFundingSnapshot(
            contractStatus: 'accepted', paymentStatus: ''),
        quote: {
          'quote_reference': 'valid',
          'expires_at': DateTime.now().add(const Duration(minutes: 5)).toIso8601String(),
        }, preparedAt: DateTime.now());
    expect(ready.hasFreshQuote, isTrue);
    final expired = PreparedCompanyCheckout(
        snapshot: ready.snapshot,
        quote: {'quote_reference': 'expired',
          'expires_at': DateTime.now().subtract(const Duration(seconds: 1)).toIso8601String()},
        preparedAt: DateTime.now());
    expect(expired.hasFreshQuote, isFalse);
  });
}
