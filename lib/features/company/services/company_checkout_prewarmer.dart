import '../../../core/storage/user_session_storage.dart';
import '../models/company_contract_model.dart';
import 'company_collection_service.dart';
import 'pending_stripe_checkout_store.dart';
import 'stripe_checkout_url.dart';

/// Contract details may prepare a quote and recover existing checkout URLs,
/// but NEVER create a new financial attempt before the user selects Pay.
/// POST /fund is initiated only from the checkout route after that action.
///
/// A failed/unknown funding POST is never sent twice. A different device may
/// already have created an attempt, so GET recovery always precedes creation.
class PreparedCompanyCheckout {
  const PreparedCompanyCheckout({
    required this.snapshot,
    required this.preparedAt,
    this.checkoutUri,
    this.quote,
    this.attemptMayExist = false,
    this.fundingRequestUnconfirmed = false,
    this.preflightUnavailable = false,
  });

  final ContractFundingSnapshot snapshot;
  final DateTime preparedAt;
  final Uri? checkoutUri;
  final Map<String, dynamic>? quote;
  final bool attemptMayExist;

  /// A POST /fund was sent but the server did not prove its result.
  /// Distinct from a server-confirmed pending attempt.
  final bool fundingRequestUnconfirmed;

  /// The read-only preflight failed, so NO funding POST was sent.
  final bool preflightUnavailable;

  /// A safe, already-quoted session. It requires no extra /quote POST on tap.
  bool get hasFreshQuote {
    final cached = quote;
    if (cached == null || attemptMayExist || snapshot.isFunded ||
        snapshot.hasPendingPayment) return false;
    final reference = cached['quote_reference']?.toString().trim() ?? '';
    if (reference.isEmpty) return false;
    final expiry = DateTime.tryParse('${cached['expires_at'] ?? ''}');
    return expiry != null && expiry.isAfter(DateTime.now()) &&
        DateTime.now().difference(preparedAt) < const Duration(minutes: 3);
  }

  bool get canOpenImmediately =>
      checkoutUri != null &&
      isTrustedStripeCheckoutUri(checkoutUri) &&
      !snapshot.isFunded &&
      !isProviderPaymentConfirmedStatus(snapshot.paymentStatus) &&
      DateTime.now().difference(preparedAt) < const Duration(minutes: 3);
}

abstract class CheckoutPreparationStore {
  Future<int?> readAttempt(int id);
  Future<Uri?> readCheckout(int id);
  Future<Map<String, dynamic>?> readQuote(int id);
  Future<void> saveAttempt(int id, int attempt);
  Future<void> saveCheckout(int id, Uri uri);
  Future<void> saveQuote(int id, Map<String, dynamic> quote);
  Future<void> clearQuote(int id);
  Future<void> clearAttempt(int id);
  Future<void> clearCheckout(int id);
  Future<bool> readUncertain(int id);
  Future<void> markUncertain(int id);
  Future<void> clearUncertain(int id);
}

class EncryptedCheckoutPreparationStore implements CheckoutPreparationStore {
  const EncryptedCheckoutPreparationStore();

  @override
  Future<int?> readAttempt(int id) => PendingStripeAttemptStore.read(id);
  @override
  Future<Uri?> readCheckout(int id) => PendingStripeCheckoutStore.read(id);
  @override
  Future<Map<String, dynamic>?> readQuote(int id) => PendingStripeQuoteStore.read(id);
  @override
  Future<void> saveAttempt(int id, int attempt) =>
      PendingStripeAttemptStore.save(id, attempt);
  @override
  Future<void> saveCheckout(int id, Uri uri) =>
      PendingStripeCheckoutStore.save(id, uri);
  @override
  Future<void> saveQuote(int id, Map<String, dynamic> quote) =>
      PendingStripeQuoteStore.save(id, quote);
  @override
  Future<void> clearQuote(int id) => PendingStripeQuoteStore.clear(id);
  @override
  Future<void> clearAttempt(int id) => PendingStripeAttemptStore.clear(id);
  @override
  Future<void> clearCheckout(int id) => PendingStripeCheckoutStore.clear(id);
  @override
  Future<bool> readUncertain(int id) => PendingStripeUncertainStore.read(id);
  @override
  Future<void> markUncertain(int id) => PendingStripeUncertainStore.mark(id);
  @override
  Future<void> clearUncertain(int id) => PendingStripeUncertainStore.clear(id);
}

class CompanyCheckoutPrewarmer {
  CompanyCheckoutPrewarmer(this.service, {
    CheckoutPreparationStore? store,
  }) : store = store ?? const EncryptedCheckoutPreparationStore();

  final CompanyCollectionService service;
  final CheckoutPreparationStore store;

  // One preparation per authenticated company/contract, even when two detail
  // pages are briefly alive. This lock covers the read/quote/fund sequence;
  // GET coalescing alone cannot prevent two distinct financial POSTs.
  static final Map<String, Future<PreparedCompanyCheckout>> _inFlight = {};

  Future<PreparedCompanyCheckout> prepare(
    CompanyContractModel contract, {
    void Function(Map<String, dynamic>)? onQuote,
  }) async {
    // Real app stores are shared across widgets but isolated by user.
    // Injected in-memory test stores stay isolated from one another.
    final owner = store is EncryptedCheckoutPreparationStore
        ? await UserSessionStorage.getUserId()
        : null;
    final scope = store is EncryptedCheckoutPreparationStore
        ? 'user:${owner ?? 'unknown'}'
        : 'store:${identityHashCode(store)}';
    final key = '$scope:contract:${contract.id}';
    final running = _inFlight[key];
    if (running != null) return running;
    final task = _prepareOnce(contract, onQuote: onQuote);
    _inFlight[key] = task;
    try {
      return await task;
    } finally {
      if (identical(_inFlight[key], task)) _inFlight.remove(key);
    }
  }

  Future<PreparedCompanyCheckout> _prepareOnce(
    CompanyContractModel contract, {
    void Function(Map<String, dynamic>)? onQuote,
  }) async {
    final id = contract.id;
    final latest = contract.latestPayment;
    final snapshot = ContractFundingSnapshot(
      contractStatus: contract.normalizedStatus,
      paymentStatus: latest?.status.trim().toLowerCase() ?? '',
      paymentId: latest?.id,
    );
    PreparedCompanyCheckout result({
      Uri? uri,
      Map<String, dynamic>? quote,
      bool uncertain = false,
      bool requestUnconfirmed = false,
      bool verificationUnavailable = false,
      ContractFundingSnapshot? state,
    }) => PreparedCompanyCheckout(
      snapshot: state ?? snapshot,
      checkoutUri: uri,
      quote: quote,
      attemptMayExist: uncertain,
      fundingRequestUnconfirmed: requestUnconfirmed,
      preflightUnavailable: verificationUnavailable,
      preparedAt: DateTime.now(),
    );

    if (!contract.canFund || snapshot.isFunded ||
        isProviderPaymentConfirmedStatus(snapshot.paymentStatus)) {
      await _bestEffort(() => store.clearUncertain(id));
      return result();
    }
    if (snapshot.paymentStatus == 'failed' ||
        snapshot.paymentStatus == 'cancelled') {
      // Failure is an authoritative state, not a reason to keep an old
      // unconfirmed marker indefinitely.
      await _bestEffort(() => store.clearUncertain(id));
      await _bestEffort(() => store.clearAttempt(id));
      await _bestEffort(() => store.clearCheckout(id));
    }
    var uncertainBefore = await store.readUncertain(id);
    Future<String?> readFundingKey() => store is EncryptedCheckoutPreparationStore
        ? PendingStripeIdempotencyStore.read(id)
        : Future<String?>.value(null);

    final savedAttempt = await store.readAttempt(id);
    final savedCheckout = await store.readCheckout(id);
    final knownAttempt = latest?.id ?? savedAttempt;
    // An already cached provider-issued URL can open immediately; otherwise
    // use the scoped /collect endpoint (NOT a full company payments scan).
    if (savedCheckout != null &&
        !isProviderPaymentConfirmedStatus(snapshot.paymentStatus)) {
      return result(uri: savedCheckout, uncertain: true,
        state: ContractFundingSnapshot(
          contractStatus: snapshot.contractStatus,
          paymentStatus: snapshot.paymentStatus.isEmpty ? 'pending' : snapshot.paymentStatus,
          paymentId: knownAttempt, checkoutUri: savedCheckout,
        ));
    }

    // The December 1 API exposes all recent attempts scoped to this contract.
    // One GET /collect replaces expensive global /company/payments scans.
    ContractFundingSnapshot? remoteAttempt;
    try {
      final key = await readFundingKey();
      if (key != null) remoteAttempt = await service.keyedAttempt(id, key);
      remoteAttempt ??= await service.latestActionableAttempt(id);
    } catch (_) {
      return result(uncertain: true, verificationUnavailable: true);
    }
    if (remoteAttempt == null && snapshot.hasPendingPayment) {
      // Contract GET confirms a pending attempt; preserve it even if a
      // deployment's /collect list does not include the payment yet.
      final uri = await service.recoverExistingCheckout(
          id, paymentId: knownAttempt);
      return result(uri: uri, uncertain: true,
        state: ContractFundingSnapshot(
          contractStatus: snapshot.contractStatus,
          paymentStatus: snapshot.paymentStatus,
          paymentId: knownAttempt, checkoutUri: uri,
        ));
    }
    if (remoteAttempt != null) {
      if (remoteAttempt.finalState && remoteAttempt.retryAllowed) {
        if (store is EncryptedCheckoutPreparationStore) {
          await _bestEffort(() => PendingStripeIdempotencyStore.clear(id));
        }
        await _bestEffort(() => store.clearUncertain(id));
        await _bestEffort(() => store.clearAttempt(id));
        await _bestEffort(() => store.clearCheckout(id));
        uncertainBefore = false;
      } else {
        if (remoteAttempt.paymentId != null) {
          await _bestEffort(() => store.saveAttempt(id, remoteAttempt!.paymentId!));
        }
        if (remoteAttempt.checkoutUri != null) {
          await _bestEffort(() => store.saveCheckout(id, remoteAttempt!.checkoutUri!));
        }
        return result(uri: remoteAttempt.checkoutUri, uncertain: true,
          state: ContractFundingSnapshot(
            contractStatus: snapshot.contractStatus,
            paymentStatus: remoteAttempt.paymentStatus,
            paymentId: remoteAttempt.paymentId,
            checkoutUri: remoteAttempt.checkoutUri,
            finalState: remoteAttempt.finalState,
            retryAllowed: remoteAttempt.retryAllowed,
          ));
      }
    } else if (uncertainBefore &&
        await readFundingKey() == null) {
      // A legacy unknown marker without a UUID is cleared ONLY after the
      // authoritative contract-specific list succeeded and was empty.
      await _bestEffort(() => store.clearUncertain(id));
      uncertainBefore = false;
    }
    // A 500 after /fund might have created an attempt which isn't visible
    // in the paginated API yet. Fail closed rather than initiating another.
    if (uncertainBefore &&
        await readFundingKey() == null) {
      return result(uncertain: true, requestUnconfirmed: true);
    }

    // A quote is read-like (no charge). Keep the server-issued amount only;
    // never compute the provider/platform fee in the app.
    final cached = await store.readQuote(id);
    final expires = DateTime.tryParse('${cached?['expires_at'] ?? ''}');
    final cachedRef = cached?['quote_reference']?.toString().trim() ?? '';
    final usableCachedQuote = cachedRef.isNotEmpty &&
        expires != null &&
        expires.isAfter(DateTime.now().add(const Duration(seconds: 30)));
    if (cached != null && !usableCachedQuote) {
      await _bestEffort(() => store.clearQuote(id));
    }
    final quote = usableCachedQuote ? cached! : await service.quote(id);
    onQuote?.call(quote);
    if (!usableCachedQuote) {
      await _bestEffort(() => store.saveQuote(id, quote));
    }
    final ref = quote['quote_reference']?.toString().trim() ?? '';
    if (ref.isEmpty) return result(quote: quote);

    // Opening details is NOT authorization to create a Stripe payment attempt.
    // Quote and pending-attempt recovery are safe preflight operations.
    // The actual POST /fund is made once, on explicit "Pay" navigation only.
    // This avoids locking a contract in "outcome unknown" merely because the
    // backend returned 503 while the user was reading details.
    return result(quote: quote);

  }

  static Future<void> _bestEffort(Future<void> Function() op) async {
    try { await op().timeout(const Duration(seconds: 2)); } catch (_) {}
  }
}
