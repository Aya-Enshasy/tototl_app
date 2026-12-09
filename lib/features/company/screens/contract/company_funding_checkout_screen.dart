import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../core/localization/app_language.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/widgets/network_shimmer.dart';
import '../../../../core/theme/app_colors.dart';
import '../../services/company_collection_service.dart';
import '../../services/company_checkout_prewarmer.dart';
import '../../services/pending_stripe_checkout_store.dart';
import '../../services/stripe_checkout_url.dart';
import 'stripe_checkout_webview_screen.dart';

/// Kept compatible with CompanyContractDetailScreen's navigation callback.
enum CompanyFundingOutcome { collectionStarted, collectionUnconfirmed, fundingConfirmed }

/// Server-quoted funding -> POST /fund with method=redirect -> Stripe Checkout
/// -> webhook-confirmed contract status. A redirect is never payment proof.
class CompanyFundingCheckoutScreen extends StatefulWidget {
  const CompanyFundingCheckoutScreen({
    super.key,
    required this.contractId,
    required this.amountLabel,
    this.initialPreparedSession,
    this.initialPreparationFuture,
  });

  final int contractId;
  final String amountLabel;
  final PreparedCompanyCheckout? initialPreparedSession;
  final Future<PreparedCompanyCheckout>? initialPreparationFuture;

  @override
  State<CompanyFundingCheckoutScreen> createState() =>
      _CompanyFundingCheckoutScreenState();
}

class _CompanyFundingCheckoutScreenState
    extends State<CompanyFundingCheckoutScreen> with WidgetsBindingObserver {
  late final CompanyCollectionService _service =
      CompanyCollectionService(ApiClient());

  Map<String, dynamic>? _quote;
  ContractFundingSnapshot? _snapshot;
  Uri? _checkoutUri;
  Timer? _statusTimer;
  Timer? _quoteRetryTicker;
  Timer? _bootstrapRecoveryTimer;
  Timer? _statusRecoveryTimer;
  Timer? _preflightRecoveryTimer;
  int _automaticBootstrapRecoveries = 0;
  int _automaticStatusRecoveries = 0;
  int _automaticPreflightRecoveries = 0;
  DateTime? _quoteCooldownUntil;
  bool _bootstrapInFlight = false;
  bool _autoCheckoutScheduled = false;
  bool _fundingNavigationCompleted = false;
  bool _autoFundStarted = false;
  int _pollCount = 0;
  bool _preparing = true;
  bool _creatingPayment = false;
  bool _checking = false;
  bool _openedProvider = false;
  bool _paymentStarted = false;
  // A lost response to /fund must not be displayed as a pending Stripe charge.
  bool _fundingRequestUnconfirmed = false;
  // A failed read-only preflight made NO new financial POST.
  bool _preflightUnavailable = false;
  bool _statusTemporarilyUnavailable = false;
  int? _pendingAttemptId;
  String? _latestAttemptStatus;
  String? _error;

  String _tr(String en, String ar, String de) =>
      switch (AppLanguage.locale.value.languageCode) {
        'ar' => ar,
        'es' => AppLanguage.text(en),
        _ => en,
      };

  bool get _funded => _snapshot?.isFunded == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final prepared = widget.initialPreparedSession;
    if (prepared != null) {
      _adoptPrepared(prepared);
    } else if (widget.initialPreparationFuture != null) {
      // Navigate immediately, even if the original details preflight is slow.
      // The funding route awaits the SAME future rather than issuing a second
      // contract/payment/quote request while the spinner is visible.
      unawaited(_awaitSharedPreparation(widget.initialPreparationFuture!));
    } else {
      unawaited(_bootstrap());
    }
  }

  Future<void> _awaitSharedPreparation(
      Future<PreparedCompanyCheckout> pending) async {
    try {
      final ready = await pending;
      if (!mounted) return;
      _adoptPrepared(ready);
    } catch (_) {
      if (mounted) unawaited(_bootstrap());
    }
  }

  void _adoptPrepared(PreparedCompanyCheckout prepared) {
    if (!mounted) return;
    if (prepared.canOpenImmediately) {
      // Existing provider session opens without any mutation/read round trip.
      _snapshot = prepared.snapshot;
      _checkoutUri = prepared.checkoutUri;
      _quote = prepared.quote;
      _autoCheckoutScheduled = true;
      _paymentStarted = true;
      _pendingAttemptId = prepared.snapshot.paymentId;
      _latestAttemptStatus = prepared.snapshot.paymentStatus;
      _preparing = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openCheckout());
      });
    } else if (prepared.hasFreshQuote) {
      // The user chose Pay: the quote is ready and /fund has NOT been sent.
      _snapshot = prepared.snapshot;
      _quote = prepared.quote;
      _preparing = false;
      _autoFundStarted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_startFunding(skipDialog: true));
      });
    } else if (prepared.attemptMayExist) {
      // A previous POST may have succeeded despite a 503/timeout. Only GET
      // reconciliation is allowed until the backend proves its result.
      _snapshot = prepared.snapshot;
      _pendingAttemptId = prepared.snapshot.paymentId;
      _fundingRequestUnconfirmed = prepared.fundingRequestUnconfirmed;
      _preflightUnavailable = prepared.preflightUnavailable;
      _paymentStarted = true;
      _preparing = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_checkServerStatus().then((_) {
          if (mounted) _beginStatusWatch();
        }));
      });
    } else {
      unawaited(_bootstrap());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The checkout route itself reconciles after returning from Chrome.
    // Avoid a competing API poll while Stripe / 3DS is on screen.
    if (state == AppLifecycleState.resumed && _paymentStarted &&
        !_openedProvider && !_checking && !_funded) {
      unawaited(_checkServerStatus());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _statusTimer?.cancel();
    _quoteRetryTicker?.cancel();
    _bootstrapRecoveryTimer?.cancel();
    _statusRecoveryTimer?.cancel();
    _preflightRecoveryTimer?.cancel();
    super.dispose();
  }

  int get _quoteRetrySeconds {
    final until = _quoteCooldownUntil;
    if (until == null) return 0;
    final remaining = until.difference(DateTime.now()).inSeconds + 1;
    return remaining > 0 ? remaining : 0;
  }

  void _pauseQuoteRetries(int seconds) {
    final bounded = seconds.clamp(8, 120).toInt();
    _quoteCooldownUntil = DateTime.now().add(Duration(seconds: bounded));
    _quoteRetryTicker?.cancel();
    _quoteRetryTicker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _quoteRetrySeconds == 0) {
        timer.cancel();
      }
      if (mounted) setState(() {});
    });
  }

  /// Only read-only checks are rescheduled. Never reissue POST /fund after a
  /// timeout or 503, even if contract GET still reports `accepted`.
  bool _temporaryReadFailure(Object error) {
    final status = error is CompanyPaymentApiException
        ? error.statusCode
        : error is DioException ? error.response?.statusCode : null;
    if (const {429, 500, 502, 503, 504}.contains(status)) return true;
    return error is DioException && const {
      DioExceptionType.receiveTimeout,
      DioExceptionType.connectionTimeout,
      DioExceptionType.connectionError,
      DioExceptionType.sendTimeout,
    }.contains(error.type);
  }

  Duration _safeReadDelay(Object error) {
    Duration delay = const Duration(seconds: 12);
    final serverWindow = ApiClient().rateLimitRemaining;
    if (serverWindow > delay) delay = serverWindow;
    final quoteWindow = Duration(seconds: _quoteRetrySeconds);
    if (quoteWindow > delay) delay = quoteWindow;
    int? retryAfter;
    if (error is CompanyPaymentApiException) {
      retryAfter = error.retryAfterSeconds;
    } else if (error is DioException) {
      retryAfter = ApiClient.retryAfterSecondsFromDio(error);
    }
    if (retryAfter != null && Duration(seconds: retryAfter) > delay) {
      delay = Duration(seconds: retryAfter);
    }
    // Slight margin: the proxy may still count the previous second.
    return delay + const Duration(seconds: 2);
  }

  bool _scheduleBootstrapReadRecovery(Object error) {
    if (!mounted || !_temporaryReadFailure(error) ||
        _paymentStarted || _automaticBootstrapRecoveries >= 2) return false;
    if (_bootstrapRecoveryTimer?.isActive == true) return true;
    _automaticBootstrapRecoveries++;
    _bootstrapRecoveryTimer = Timer(_safeReadDelay(error), () {
      _bootstrapRecoveryTimer = null;
      if (!mounted || _paymentStarted) return;
      unawaited(_bootstrap());
    });
    return true;
  }

  void _schedulePaymentStatusReadRecovery(Object error) {
    if (!mounted || !_temporaryReadFailure(error) || _funded ||
        _automaticStatusRecoveries >= 1 ||
        _statusRecoveryTimer?.isActive == true) return;
    _automaticStatusRecoveries++;
    _statusRecoveryTimer = Timer(_safeReadDelay(error), () {
      _statusRecoveryTimer = null;
      if (!mounted || _funded || _openedProvider) return;
      unawaited(_checkServerStatus());
    });
  }

  String _safeError(Object e) {
    if (e is CompanyPaymentApiException) {
      final suffix = e.requestId == null || e.requestId!.isEmpty
          ? ''
          : ' (Request: ${e.requestId})';
      if (e.statusCode == 429) {
        return _tr(
          'The server is rate-limiting payment quotes. Please retry after the countdown.',
          'السيرفر محدد عدد طلبات عروض السعر. أعيدي المحاولة بعد العد التنازلي.',
          'Zu viele Anfragen. Bitte nach dem Countdown erneut versuchen.',
        ) + suffix;
      }
      if (e.isPendingAttemptConflict) {
        return _tr('This contract already has a pending payment attempt. '
            'Resume that checkout or ask support to recover/cancel it; do not pay twice.',
            'في محاولة دفع معلّقة على هذا العقد. كمّلي رابط الدفع القديم، '
            'أو اطلبي من الدعم استعادة الرابط أو إلغاء المحاولة؛ لا تعيدي الدفع.',
            'Es gibt bereits einen ausstehenden Zahlungsversuch.') + suffix;
      }
      if (e.statusCode == 422) {
        return _tr('The server rejected this payment request: ',
            'السيرفر رفض طلب الدفع والسبب: ',
            'Der Server hat die Zahlung abgelehnt: ') + e.message + suffix;
      }
      return _tr('Payment API error (HTTP ${e.statusCode ?? 'network'}): ',
          'خطأ في طلب الدفع (HTTP ${e.statusCode ?? 'network'}): ',
          'Zahlungsfehler (HTTP ${e.statusCode ?? 'Netzwerk'}): ') +
          e.message + suffix;
    }
    if (e is DioException) {
      final http = e.response?.statusCode;
      if (http == 429) {
        return _tr('Too many requests. Retry after a short pause.',
            'طلبات كثيرة. حاولي بعد قليل.', 'Zu viele Anfragen.');
      }
      if (http == 502 || http == 503) {
        return _tr('Payment service is temporarily unavailable.',
            'خدمة الدفع غير متاحة مؤقتًا.', 'Zahlungsdienst nicht verfügbar.');
      }
      if (http == 401) {
        return _tr('Please sign in again.', 'يرجى تسجيل الدخول مجددًا.',
            'Bitte erneut anmelden.');
      }
      if (http == 403) {
        return _tr('This company cannot fund this contract.',
            'هذا الحساب غير مخوّل بتمويل العقد.', 'Keine Berechtigung.');
      }
      if (http == 422) {
        return _tr('Quote expired or was rejected. Check the contract status.',
            'عرض السعر منتهي أو مرفوض. افحصي حالة العقد.',
            'Angebot abgelaufen oder abgelehnt.');
      }
    }
    if (e is FormatException) {
      return _tr('The server returned incomplete payment information.',
          'السيرفر رجّع معلومات دفع غير مكتملة.',
          'Unvollständige Zahlungsdaten vom Server.');
    }
    return _tr('Could not complete this request. Check payment status.',
        'تعذّر إكمال الطلب. افحصي حالة الدفع.',
        'Anfrage fehlgeschlagen. Zahlungsstatus prüfen.');
  }

  /// Updating the screen from the authoritative contract must never fail
  /// because optional encrypted cache cleanup throws or takes too long.
  Future<void> _clearCompletedPaymentCache() async {
    for (final task in <Future<void> Function()>[
      () => PendingStripeCheckoutStore.clear(widget.contractId),
      () => PendingStripeQuoteStore.clear(widget.contractId),
      () => PendingStripeAttemptStore.clear(widget.contractId),
      () => PendingStripeUncertainStore.clear(widget.contractId),
      () => PendingStripeIdempotencyStore.clear(widget.contractId),
    ]) {
      try {
        await task().timeout(const Duration(seconds: 3));
      } catch (_) { /* Local cleanup is best-effort. */ }
    }
  }

  /// Checkout opens automatically whenever the backend has issued a complete
  /// Stripe URL. Merely having an attempt ID is NOT enough to open WebView.
  void _scheduleExistingCheckout() {
    if (_autoCheckoutScheduled || _openedProvider || _funded ||
        _checkoutUri == null || !mounted) return;
    _autoCheckoutScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_funded && _checkoutUri != null) {
        unawaited(_openCheckout());
      }
    });
  }

  /// The contract detail screen refreshes itself after this route pops.
  /// Never claim success from a redirect alone; only a funded server snapshot
  /// may trigger this navigation.
  void _returnWhenFunded() {
    if (_fundingNavigationCompleted || !mounted || !_funded || _openedProvider) return;
    _fundingNavigationCompleted = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        if (kDebugMode) debugPrint(
          '[TOTOTL][PAYMENT][ROUTE_CLOSE] reason=server_confirmed '
          'contract=${widget.contractId}');
        Navigator.of(context).pop(CompanyFundingOutcome.fundingConfirmed);
      }
    });
  }

  /// A single authoritative attempt response is enough to open the original
  /// Stripe session. Never invent an URL and never regard redirect as payment.
  Future<void> _adoptServerAttempt(
      ContractFundingSnapshot attempt, {bool openCheckout = true}) async {
    if (attempt.finalState && attempt.retryAllowed) {
      await _clearCompletedPaymentCache();
      if (!mounted) return;
      setState(() {
        _paymentStarted = false;
        _fundingRequestUnconfirmed = false;
        _pendingAttemptId = null;
        _checkoutUri = null;
        _quote = null;
        _latestAttemptStatus = attempt.paymentStatus;
      });
      return;
    }
    // The keyed identity was stored BEFORE the financial POST. Opening the
    // provider must not wait for 2-3 optional secure-cache writes afterward.
    final knownAttempt = attempt.paymentId != null ||
        attempt.checkoutUri != null || attempt.isFunded ||
        isProviderPaymentConfirmedStatus(attempt.paymentStatus);
    unawaited(_persistRecoveredAttempt(attempt, knownAttempt));
    if (!mounted) return;
    setState(() {
      _paymentStarted = true;
      _fundingRequestUnconfirmed = !knownAttempt;
      _preflightUnavailable = false;
      _snapshot = ContractFundingSnapshot(
        contractStatus: _snapshot?.contractStatus ?? attempt.contractStatus,
        paymentStatus: attempt.paymentStatus,
        paymentId: attempt.paymentId,
        checkoutUri: attempt.checkoutUri,
        isTestSession: attempt.isTestSession,
        finalState: attempt.finalState,
        retryAllowed: attempt.retryAllowed,
      );
      _latestAttemptStatus = attempt.paymentStatus;
      _pendingAttemptId = attempt.paymentId;
      _checkoutUri = attempt.checkoutUri;
      _quote = null;
      _error = null;
    });
    if (attempt.checkoutUri != null && openCheckout) {
      _scheduleExistingCheckout();
    } else if (!attempt.finalState) {
      _beginStatusWatch();
    }
  }

  Future<void> _persistRecoveredAttempt(
      ContractFundingSnapshot attempt, bool knownAttempt) async {
    if (attempt.paymentId != null) {
      try { await PendingStripeAttemptStore.save(widget.contractId,
          attempt.paymentId!).timeout(const Duration(seconds: 3)); }
      catch (_) { /* The keyed attempt remains recoverable from the server. */ }
    }
    if (attempt.checkoutUri != null) {
      try { await PendingStripeCheckoutStore.save(widget.contractId,
          attempt.checkoutUri!).timeout(const Duration(seconds: 3)); }
      catch (_) { /* The URL already opened; the key is still durable. */ }
    }
    if (knownAttempt) {
      try { await PendingStripeUncertainStore.clear(widget.contractId)
          .timeout(const Duration(seconds: 3)); }
      catch (_) { /* Older markers are reconciled by the server on reopen. */ }
    }
  }

  /// Explicit same-key recovery for a 503/timeout. The documented backend
  /// returns the same payment.id and Checkout URL for an already used key.
  /// No new UUID is created here, even if the first response was lost.
  Future<void> _resumeSameFundingAttempt() async {
    if (_creatingPayment || _checking || _openedProvider || _funded) return;
    setState(() { _creatingPayment = true; _error = null; });
    try {
      final key = await PendingStripeIdempotencyStore.read(widget.contractId);
      if (key == null) {
        // Legacy builds had only an unknown marker. Read the authoritative
        // attempt list: never clear the marker on a failed GET.
        final legacy = await _service.collectionAttempts(widget.contractId);
        if (!mounted) return;
        for (final attempt in legacy) {
          if (!attempt.finalState ||
              isProviderPaymentConfirmedStatus(attempt.paymentStatus)) {
            await _adoptServerAttempt(attempt);
            return;
          }
        }
        // There is no active payment on the server. Clear the old marker and
        // prepare a NEW quote on explicit user action.
        await _clearCompletedPaymentCache();
        if (!mounted) return;
        setState(() {
          _paymentStarted = false;
          _fundingRequestUnconfirmed = false;
          _preparing = false;
          _quote = null;
        });
        return;
      }
      final saved = await _service.keyedAttempt(widget.contractId, key);
      if (!mounted) return;
      if (saved != null) {
        await _adoptServerAttempt(saved);
      } else {
        // No matching attempt was recorded. Keep the SAME UUID and send an
        // authenticated quote; the server either creates the first attempt
        // or returns the original one if it arrived in the meantime.
        final quote = await PendingStripeQuoteStore.read(widget.contractId) ??
            await _service.quote(widget.contractId);
        final ref = quote['quote_reference']?.toString() ?? '';
        if (ref.isEmpty) throw const FormatException('Missing quote reference.');
        final replayed = await _service.fundWithRedirect(
            widget.contractId, ref, idempotencyKey: key);
        if (!mounted) return;
        await _adoptServerAttempt(replayed);
      }
    } catch (e) {
      if (mounted) setState(() {
        _fundingRequestUnconfirmed = true;
        _paymentStarted = true;
        _error = _safeError(e);
      });
    } finally {
      if (mounted) setState(() => _creatingPayment = false);
    }
  }

  Future<void> _bootstrap() async {
    if (_bootstrapInFlight || _creatingPayment || _checking ||
        _quoteRetrySeconds > 0) return;
    _bootstrapInFlight = true;
    _autoFundStarted = false;
    if (mounted) setState(() { _preparing = true; _error = null; });
    try {
      // GET contract before starting any payment to avoid duplicate charges.
      final snapshot = await _service.contractSnapshot(widget.contractId);
      if (!mounted) return;
      final savedUri = await PendingStripeCheckoutStore.read(widget.contractId);
      var savedAttempt = await PendingStripeAttemptStore.read(widget.contractId);
      if (!mounted) return;
      _snapshot = snapshot;
      _latestAttemptStatus = snapshot.paymentStatus;
      // If Laravel returned a resumable URL on GET, do not lose it when the
      // user leaves this screen. This never creates a fresh Stripe attempt.
      if (!snapshot.isFunded && snapshot.checkoutUri != null) {
        try {
          await PendingStripeCheckoutStore.save(
            widget.contractId, snapshot.checkoutUri!,
          ).timeout(const Duration(seconds: 3));
        } catch (_) { /* Optional encrypted persistence. */ }
      }

      if (snapshot.isFunded) {
        // Persisted-cache failures must never hide a server-confirmed payment.
        if (mounted) setState(() {
          _checkoutUri = null;
          _quote = null;
          _paymentStarted = false;
          _fundingRequestUnconfirmed = false;
          _preflightUnavailable = false;
          _pendingAttemptId = null;
          _error = null;
        });
        await _clearCompletedPaymentCache();
        _returnWhenFunded();
        return;
      }
      // Some backends report payment=paid before contract=active. Never
      // issue another funding POST or reopen an already-paid Stripe session.
      if (isProviderPaymentConfirmedStatus(snapshot.paymentStatus)) {
        if (mounted) setState(() {
          _paymentStarted = true;
          _checkoutUri = null;
          _quote = null;
          _pendingAttemptId = snapshot.paymentId ?? savedAttempt;
        });
        _beginStatusWatch();
        return;
      }
      // NEW December 1 contract-scoped attempt API replaces paginating all
      // /company/payments (which took 8-20 seconds and triggered 429s).
      // Query the durable key first, then reconcile older attempts if needed.
      final savedKey = await PendingStripeIdempotencyStore.read(widget.contractId);
      final attempts = savedKey == null
          ? await _service.collectionAttempts(widget.contractId)
          : await _service.collectionAttempts(widget.contractId,
              idempotencyKey: savedKey);
      if (!mounted) return;
      ContractFundingSnapshot? existing = attempts.isEmpty ? null : attempts.first;
      if (existing == null && savedKey != null) {
        // A previous build might have opened a session without a key.
        final others = await _service.collectionAttempts(widget.contractId);
        if (!mounted) return;
        if (others.isNotEmpty) {
          for (final attempt in others) {
            if (attempt.isFunded ||
                isProviderPaymentConfirmedStatus(attempt.paymentStatus) ||
                !attempt.finalState && !attempt.retryAllowed) {
              existing = attempt;
              break;
            }
          }
        }
      }
      if (existing != null &&
          !(existing.finalState && existing.retryAllowed)) {
        await _adoptServerAttempt(existing);
        return;
      }
      if (existing != null && existing.finalState && existing.retryAllowed) {
        await _clearCompletedPaymentCache();
      } else if (savedKey == null && attempts.isEmpty) {
        // The server authoritatively reports zero contract attempts.
        // Remove *legacy* local unknown markers that predate idempotency.
        await PendingStripeUncertainStore.clear(widget.contractId);
        await PendingStripeAttemptStore.clear(widget.contractId);
        await PendingStripeCheckoutStore.clear(widget.contractId);
      }
      _pendingAttemptId = null;
      // A still-valid, encrypted per-account quote avoids repeated quote POSTs
      // each time the company reopens the same contract payment screen.
      final storedQuote = await PendingStripeQuoteStore.read(widget.contractId);
      if (!mounted) return;
      final quote = storedQuote ?? await _service.quote(widget.contractId);
      if (storedQuote == null) {
        try {
          await PendingStripeQuoteStore.save(widget.contractId, quote);
        } catch (_) {
          // Optional persistence must never block a valid payment quote.
        }
      }
      if (!mounted) return;
      setState(() {
        _quote = quote;
        _checkoutUri = null;
        _paymentStarted = false;
        _latestAttemptStatus = null;
        _quoteCooldownUntil = null;
      });
      if (kDebugMode) {
        debugPrint('[TOTOTL][STRIPE][QUOTE_OK] '
            'contract=${widget.contractId} cache=${storedQuote != null}');
      }
      // Opening the funding route is the user's intent to reach Stripe.
      // The user sees and approves the final amount on Stripe itself.
      if (!_autoFundStarted) {
        _autoFundStarted = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_paymentStarted && !_funded && _quote != null) {
            unawaited(_startFunding(skipDialog: true));
          }
        });
      }
    } catch (e) {
      if (e is CompanyPaymentApiException && e.statusCode == 429) {
        _pauseQuoteRetries(e.retryAfterSeconds ?? 20);
      } else if (e is DioException && e.response?.statusCode == 429) {
        _pauseQuoteRetries(
          int.tryParse(e.response?.headers.value('retry-after') ?? '') ?? 20,
        );
      }
      if (kDebugMode) {
        final httpCode = e is CompanyPaymentApiException
            ? e.statusCode
            : e is DioException
                ? e.response?.statusCode
                : null;
        debugPrint('[TOTOTL][STRIPE][BOOTSTRAP_FAIL] '
            'contract=${widget.contractId} type=${e.runtimeType} '
            'http=${httpCode ?? '-'}');
      }
      if (e is CompanyPaymentApiException && e.isPendingAttemptConflict) {
        final attemptId = e.pendingAttemptId;
        if (attemptId != null) {
          try {
            await PendingStripeAttemptStore.save(widget.contractId, attemptId);
          } catch (_) { /* Best-effort local record. */ }
        }
        if (mounted) setState(() {
          _paymentStarted = true;
          _pendingAttemptId = attemptId;
          _quote = null;
          _error = null;
        });
      } else {
        final recoveryScheduled = _scheduleBootstrapReadRecovery(e);
        if (mounted) setState(() {
          _error = recoveryScheduled ? null : _temporaryReadFailure(e)
              ? _tr('The server is still busy. No new payment was started. '
                    'You can return to the contract and check again later.',
                    'السيرفر ما زال مشغولًا. لم نبدأ دفعة جديدة. '
                    'يمكن الرجوع للعقد والفحص لاحقًا.',
                    'Der Server ist weiterhin ausgelastet. Keine neue Zahlung.')
              : _safeError(e);
        });
      }
    } finally {
      _bootstrapInFlight = false;
      if (mounted) setState(() => _preparing = false);
    }
  }

  Future<void> _startFunding({bool skipDialog = false}) async {
    final quote = _quote;
    if (quote == null || _creatingPayment || _paymentStarted || _funded) return;
    final reference = quote['quote_reference']?.toString().trim() ?? '';
    if (reference.isEmpty) return;
    final expiry = DateTime.tryParse('${quote['expires_at'] ?? ''}');
    if (expiry != null && !expiry.isAfter(DateTime.now())) {
      await PendingStripeQuoteStore.clear(widget.contractId);
      if (!mounted) return;
      setState(() {
        _quote = null;
        _error = _tr('Quote expired. Request a new quote.',
            'انتهت صلاحية عرض السعر. اطلبي عرضًا جديدًا.',
            'Angebot abgelaufen.');
      });
      return;
    }

    if (!skipDialog) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(_tr('Confirm Stripe checkout', 'تأكيد الدفع عبر Stripe',
              'Stripe-Zahlung bestätigen'), style: const TextStyle(fontSize: 15)),
          content: Text(
            _tr('You will be redirected to Stripe to pay the server-quoted total. '
                    'The contract is not funded until the backend confirms payment.',
                'رح تفتح صفحة Stripe لدفع المبلغ النهائي حسب عرض السيرفر. '
                    'العقد مش ممول إلا بعد تأكيد الدفع من السيرفر.',
                'Weiterleitung zu Stripe. Erst die Serverbestätigung zählt.'),
            style: const TextStyle(fontSize: 12),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(_tr('Cancel', 'إلغاء', 'Abbrechen')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(_tr('Continue', 'متابعة', 'Weiter')),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    setState(() { _creatingPayment = true; _error = null; });
    var fundRequestWasSent = false;
    try {
      // Server-side idempotency replaces the old GET-contract / payments-list
      // race. beginOrResumeFunding checks for another device's active attempt,
      // then uses ONE UUID stored before POST /fund. Never create a new UUID
      // when the outcome of the previous request is unknown.
      // The December API persists the idempotency UUID BEFORE /fund. The
      // legacy "uncertain" marker is not created for new attempts: a stable
      // key + GET /collect is the authoritative crash-safe recovery path.
      fundRequestWasSent = true;
      final result = await _service.beginOrResumeFunding(widget.contractId, reference);
      await _adoptServerAttempt(result);
      if (kDebugMode) debugPrint('[TOTOTL][STRIPE][KEYED_FUND] '
          'contract=${widget.contractId} attempt=${result.paymentId ?? '-'} '
          'hasRedirect=${result.checkoutUri != null}');
    } catch (e) {
      if (!fundRequestWasSent) {
        // Only the read-only preflight failed; no financial POST was sent.
        // One delayed recheck after the shared 429 window is safe, unlike
        // automatically retrying /fund after an ambiguous response.
        if (_temporaryReadFailure(e) && mounted &&
            _automaticPreflightRecoveries < 1) {
          _automaticPreflightRecoveries++;
          _preflightRecoveryTimer?.cancel();
          _preflightRecoveryTimer = Timer(_safeReadDelay(e), () {
            _preflightRecoveryTimer = null;
            if (mounted && !_paymentStarted && !_funded && _quote != null) {
              unawaited(_startFunding(skipDialog: true));
            }
          });
          setState(() => _error = null);
        } else if (mounted) {
          setState(() => _error = _temporaryReadFailure(e)
              ? _tr('The server is still busy; no new payment was sent. '
                    'Please check the contract later.',
                    'السيرفر ما زال مشغولًا؛ لم نرسل أي طلب دفع جديد. '
                    'افحصي العقد لاحقًا.',
                    'Server ausgelastet. Keine Zahlung gesendet.')
              : _safeError(e));
        }
        return;
      }
      // The mutation has been sent with a persisted key. A 503 is not a
      // failure receipt. Recover by the exact key; never mint another UUID.
      if (e is FundingAttemptClosedException) {
        await _clearCompletedPaymentCache();
        if (mounted) setState(() {
          _paymentStarted = false;
          _fundingRequestUnconfirmed = false;
          _quote = null;
          _error = _tr('Previous attempt closed. Request a fresh quote.',
              'المحاولة السابقة انتهت. اطلبي عرض سعر جديدًا.',
              'Vorheriger Versuch abgeschlossen. Neues Angebot anfordern.');
        });
      } else {
        if (mounted) setState(() {
          _paymentStarted = true;
          _fundingRequestUnconfirmed = true;
          _error = null;
        });
        try {
          if (e is CompanyPaymentApiException && e.statusCode == 422 &&
              !e.isPendingAttemptConflict) {
            final key = await PendingStripeIdempotencyStore.read(widget.contractId);
            final existing = key == null ? null :
                await _service.keyedAttempt(widget.contractId, key);
            if (existing != null) {
              await _adoptServerAttempt(existing);
              return;
            }
          }
          if (e is CompanyPaymentApiException && e.statusCode == 422 &&
              !e.isPendingAttemptConflict) {
            // Only after the server verified the key has NO attempt, also
            // check other-device attempts before dropping a rejected quote.
            final others = await _service.latestActionableAttempt(widget.contractId);
            if (others != null && !others.finalState) {
              await _adoptServerAttempt(others);
              return;
            }
            await _clearCompletedPaymentCache();
            if (mounted) setState(() {
              _paymentStarted = false;
              _fundingRequestUnconfirmed = false;
              _quote = null;
              _error = _safeError(e);
            });
            return;
          }
        } catch (_) { /* Preserve the UUID if status cannot be verified. */ }
        if (mounted) setState(() => _error = _safeError(e));
      }
    } finally {
      if (mounted) setState(() => _creatingPayment = false);
    }
  }

  Future<void> _openCheckout() async {
    final uri = _checkoutUri;
    if (uri == null || !mounted || _openedProvider || _funded ||
        isProviderPaymentConfirmedStatus(_latestAttemptStatus)) return;
    if (!isTrustedStripeCheckoutUri(uri)) {
      setState(() => _error = _tr('Invalid Stripe session link.',
          'رابط جلسة Stripe غير صالح.', 'Ungültiger Stripe-Link.'));
      return;
    }
    _openedProvider = true;
    try {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => StripeCheckoutWebViewScreen(checkoutUri: uri),
        ),
      );
    } finally {
      _openedProvider = false;
      if (mounted) {
        unawaited(_checkServerStatus());
        _beginStatusWatch();
      }
    }
  }

  /// Reconcile without continuously scanning the entire payment collection.
  /// The old implementation made four sequential HTTP requests per tick:
  /// contract -> payments -> collect attempt -> payments. With the actual
  /// backend latency, each tick could run ~20 seconds and provoke 429s.
  Future<void> _checkServerStatus() async {
    if (!mounted || _checking || _openedProvider) return;
    setState(() { _checking = true; _error = null; });
    try {
      final key = await PendingStripeIdempotencyStore.read(widget.contractId);
      final remote = key == null
          ? await _service.collectionAttempts(widget.contractId)
          : await _service.collectionAttempts(widget.contractId,
              idempotencyKey: key);
      if (!mounted) return;
      var attempt = remote.isEmpty ? null : remote.first;
      if (attempt == null && key != null) {
        // A previous client version may have started this payment unkeyed.
        final others = await _service.collectionAttempts(widget.contractId);
        if (!mounted) return;
        for (final entry in others) {
          if (!entry.finalState ||
              isProviderPaymentConfirmedStatus(entry.paymentStatus)) {
            attempt = entry;
            break;
          }
        }
      }
      if (attempt != null) await _adoptServerAttempt(attempt, openCheckout: false);
      if (!mounted) return;
      // GET contract is needed only to distinguish provider confirmation from
      // contract activation; it NEVER creates a payment attempt.
      final contract = await _service.contractSnapshot(widget.contractId);
      if (!mounted) return;
      if (contract.isFunded) {
        _statusTimer?.cancel();
        setState(() { _snapshot = contract; _checkoutUri = null; });
        await _clearCompletedPaymentCache();
        _returnWhenFunded();
        return;
      }
      _automaticStatusRecoveries = 0;
      _statusTemporarilyUnavailable = false;
      if (attempt == null && key != null) {
        // The same-key replay button is available; do not poll indefinitely.
        setState(() { _paymentStarted = true; _fundingRequestUnconfirmed = true; });
      }
      if (kDebugMode) debugPrint('[TOTOTL][STRIPE][SERVER_STATUS] '
          'contract=${widget.contractId} contract=${contract.contractStatus} '
          'attempt=${attempt?.paymentId ?? '-'} status=${attempt?.paymentStatus ?? '-'} '
          'hasCheckout=${attempt?.checkoutUri != null}');
    } catch (e) {
      if (_temporaryReadFailure(e)) _schedulePaymentStatusReadRecovery(e);
      if (mounted) setState(() {
        _statusTemporarilyUnavailable = true;
        _error = _temporaryReadFailure(e) ? null : _safeError(e);
      });
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  void _beginStatusWatch() {
    _statusTimer?.cancel();
    if (!mounted || !_paymentStarted || _funded) return;
    // Without a known attempt, repeated polling causes expensive GET loops
    // but cannot establish that POST /fund ever created a Stripe session.
    if (_fundingRequestUnconfirmed || _preflightUnavailable ||
        _statusRecoveryTimer?.isActive == true) return;
    _pollCount = 0;
    // Three slow, bounded reads, not an infinite poll. User can check manually.
    _statusTimer = Timer.periodic(const Duration(seconds: 50), (timer) {
      if (!mounted || _funded || _pollCount >= 3) {
        timer.cancel();
        return;
      }
      if (!_openedProvider && !_checking) {
        _pollCount++;
        unawaited(_checkServerStatus());
      }
    });
  }

  Widget _line(String label, Object? raw, {bool bold = false}) {
    final value = raw is Map ? raw['amount'] : raw;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 11))),
          Text('${value ?? '—'}',
              style: TextStyle(fontSize: 12,
                  fontWeight: bold ? FontWeight.w900 : FontWeight.w600)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rtl = AppLanguage.locale.value.languageCode == 'ar';
    final q = _quote;
    final snapshot = _snapshot;
    final pending = _paymentStarted && !_funded;
    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.bg,
          title: Text(_tr('Contract funding', 'تمويل العقد', 'Vertragszahlung'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.navy, AppColors.blue],
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_tr('Contract #${widget.contractId} · Stripe',
                        'عقد #${widget.contractId} · Stripe',
                        'Vertrag #${widget.contractId} · Stripe'),
                        style: const TextStyle(color: Colors.white70, fontSize: 11)),
                    const SizedBox(height: 10),
                    Text(q == null
                          ? widget.amountLabel
                          : '${q['currency'] ?? ''} ${q['total_payable_amount'] ?? ''}',
                        style: const TextStyle(color: Colors.white,
                            fontSize: 25, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 7),
                    Text(q == null
                        ? _tr('Contract value only. Final fees come from the server quote.',
                            'هذه قيمة العقد فقط، والرسوم النهائية حسب عرض السيرفر.',
                            'Nur Vertragswert. Endbetrag aus Serverangebot.')
                        : _tr('Final payable total calculated by the server.',
                            'الإجمالي النهائي محسوب من السيرفر.',
                            'Gesamtbetrag vom Server berechnet.'),
                        style: const TextStyle(color: Colors.white70, fontSize: 11)),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              if (_preparing || _creatingPayment || _checking ||
                  _bootstrapRecoveryTimer?.isActive == true ||
                  _statusRecoveryTimer?.isActive == true ||
                  _preflightRecoveryTimer?.isActive == true)
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(children: [
                    const NetworkShimmer(height: 16, width: 190, radius: 8),
                    const SizedBox(height: 9),
                    const NetworkShimmer(height: 10, width: 245, radius: 6),
                    const SizedBox(height: 9),
                    Text(_tr('Checking securely with the server…',
                        'جارٍ التحقق بأمان من السيرفر…',
                        'Sichere Serverprüfung läuft…'),
                        style: const TextStyle(fontSize: 11,
                            color: Colors.black54)),
                  ]),
                ),
              if (q != null && !_autoFundStarted) Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_tr('Review payment & fees', 'مراجعة المبلغ والرسوم',
                          'Betrag und Gebühren prüfen'),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 8),
                      _line(_tr('Contract value', 'قيمة العقد', 'Vertragswert'), q['contract_amount']),
                      _line(_tr('Platform fee', 'رسوم المنصة', 'Plattformgebühr'), q['base_company_platform_fee']),
                      _line(_tr('Processing cost', 'تكلفة المعالجة', 'Bearbeitungsgebühr'), q['payment_cost_recovery']),
                      _line(_tr('Fixed fee', 'رسوم ثابتة', 'Festgebühr'), q['fixed_fee_amount']),
                      const Divider(),
                      _line(_tr('Total payable', 'الإجمالي المطلوب', 'Gesamtbetrag'),
                          '${q['currency'] ?? ''} ${q['total_payable_amount'] ?? ''}', bold: true),
                    ],
                  ),
                ),
              ),
              if (pending || _funded) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Icon(_funded ? Icons.verified_rounded :
                            (_fundingRequestUnconfirmed || _preflightUnavailable)
                                ? Icons.info_outline_rounded
                                : Icons.hourglass_top_rounded,
                            color: _funded ? Colors.green : AppColors.blue, size: 29),
                        const SizedBox(height: 7),
                        Text(_funded
                              ? _tr('Funding confirmed by the server',
                                  'تم تأكيد التمويل من السيرفر', 'Zahlung bestätigt')
                              : _preflightUnavailable
                                  ? _tr('Payment availability could not be checked',
                                      'تعذّر فحص محاولات الدفع السابقة',
                                      'Zahlungsstatus konnte nicht geprüft werden')
                              : _fundingRequestUnconfirmed
                                  ? _tr('Funding request outcome is unknown',
                                      'نتيجة طلب التمويل غير مؤكدة',
                                      'Ausgang der Zahlungsanfrage unbekannt')
                              : isProviderPaymentConfirmedStatus(_latestAttemptStatus ?? snapshot?.paymentStatus)
                                  ? _tr('Payment recorded; waiting for contract activation',
                                      'الدفع مسجّل، بانتظار تفعيل العقد من السيرفر',
                                      'Zahlung erfasst. Vertragsaktivierung ausstehend')
                                  : _tr('Awaiting provider confirmation',
                                      'بانتظار تأكيد مزود الدفع', 'Warten auf Zahlungsbestätigung'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 13,
                                fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(_tr('Contract: ${snapshot?.contractStatus ?? '—'} · Payment: ${(_latestAttemptStatus?.isNotEmpty == true ? _latestAttemptStatus : snapshot?.paymentStatus) ?? '—'}',
                                'العقد: ${snapshot?.contractStatus ?? '—'} · الدفع: ${(_latestAttemptStatus?.isNotEmpty == true ? _latestAttemptStatus : snapshot?.paymentStatus) ?? '—'}',
                                'Vertrag: ${snapshot?.contractStatus ?? '—'} · Zahlung: ${(_latestAttemptStatus?.isNotEmpty == true ? _latestAttemptStatus : snapshot?.paymentStatus) ?? '—'}'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(fontSize: 11)),
                        if (snapshot?.isTestSession == true)
                          Text(_tr('Stripe test checkout — no real money is charged.',
                              'Stripe تجريبي — ما في خصم حقيقي.',
                              'Stripe-Testmodus – kein echtes Geld.'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 10,
                                  color: Colors.deepOrange)),
                      ],
                    ),
                  ),
                ),
              ],
              if (pending && _checkoutUri == null &&
                  !isProviderPaymentConfirmedStatus(
                      _latestAttemptStatus ?? snapshot?.paymentStatus)) ...[
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    _preflightUnavailable
                      ? _tr('The server could not check for an existing payment. No new payment was started. Please retry the preflight later.',
                          'فشل فحص محاولات الدفع بسبب السيرفر؛ ما أرسلنا طلب تمويل جديد. بعد تحسن الاتصال افحصي من جديد.',
                          'Zahlungsprüfung nicht verfügbar; keine Zahlung gestartet.')
                      : _fundingRequestUnconfirmed
                      ? _tr('The result is temporarily unavailable. Resume using the SAME saved key; this cannot create a second Stripe attempt.',
                          'نتيجة الطلب مش واضحة بعد. اضغطي استعادة نفس المحاولة؛ التطبيق بيستخدم نفس المفتاح المحفوظ، بدون إنشاء دفعة مكررة.',
                          'Zahlungsstatus unklar. Keine zweite Zahlung senden.')
                      : _tr('An existing payment attempt has no resumable Stripe link. Check server status; contact support if the provider cannot recover the session.',
                          'في محاولة دفع موجودة بدون رابط Stripe قابل للمتابعة. افحصي الحالة وتواصلي مع الدعم إذا ما رجع الرابط.',
                          'Bestehende Zahlung ohne wiederherstellbaren Link.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ),
              ],
              if (_statusTemporarilyUnavailable &&
                  (_paymentStarted || _preflightUnavailable)) ...[
                const SizedBox(height: 8),
                Text(_tr('Server verification is temporarily unavailable. No additional payment was sent.',
                    'فحص السيرفر غير متاح مؤقتًا. ما انرسل أي طلب دفع إضافي.',
                    'Serverprüfung vorübergehend nicht verfügbar.'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black54, fontSize: 11)),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Card(
                  color: const Color(0xFFFFF3F1),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!, style: const TextStyle(fontSize: 11,
                        color: Color(0xFFAE2828))),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              if (!_paymentStarted && !_funded && q != null && !_autoFundStarted)
                FilledButton.icon(
                  onPressed: _creatingPayment || _preparing ? null : _startFunding,
                  icon: const Icon(Icons.lock_outline_rounded),
                  label: Text(_creatingPayment
                      ? _tr('Starting Stripe...', 'جارٍ بدء Stripe...', 'Stripe wird geöffnet...')
                      : _tr('Continue to Stripe checkout', 'المتابعة إلى دفع Stripe',
                          'Weiter zum Stripe-Checkout')),
                ),
              if (_checkoutUri != null && !_funded) ...[
                FilledButton.icon(
                  onPressed: _openedProvider ? null : _openCheckout,
                  icon: const Icon(Icons.open_in_browser_rounded),
                  label: Text(_tr('Continue secure payment', 'متابعة الدفع الآمن',
                      'Sichere Zahlung fortsetzen')),
                ),
                const SizedBox(height: 7),
              ],
              if (_preflightUnavailable && !_checking)
                OutlinedButton.icon(
                  onPressed: () {
                    _statusTimer?.cancel();
                    setState(() {
                      _preflightUnavailable = false;
                      _paymentStarted = false;
                      _error = null;
                    });
                    unawaited(_bootstrap()); // includes a fresh preflight
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_tr('Recheck and prepare Stripe session',
                      'إعادة التحقق وتجهيز جلسة الدفع', 'Zahlung prüfen und vorbereiten')),
                ),
              if ((_error != null || (pending && _checkoutUri == null &&
                  !_preflightUnavailable)) && !_funded)
                OutlinedButton.icon(
                  onPressed: _checking || _statusRecoveryTimer?.isActive == true
                      ? null : _checkServerStatus,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_checking
                      ? _tr('Checking...', 'جارٍ التحقق...', 'Prüfung...')
                      : _tr('Check server payment status', 'فحص حالة الدفع من السيرفر',
                          'Zahlungsstatus prüfen')),
                ),
              if (_fundingRequestUnconfirmed && !_funded)
                OutlinedButton.icon(
                  onPressed: _checking || _creatingPayment ? null : _resumeSameFundingAttempt,
                  icon: const Icon(Icons.replay_rounded),
                  label: Text(_tr('Resume same Stripe attempt',
                      'استعادة نفس محاولة Stripe',
                      'Denselben Stripe-Versuch fortsetzen')),
                ),
              if (!_paymentStarted && !_preparing && q == null && !_funded &&
                  _bootstrapRecoveryTimer?.isActive != true)
                OutlinedButton.icon(
                  onPressed: _quoteRetrySeconds > 0 ? null : _bootstrap,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(_quoteRetrySeconds > 0
                      ? _tr('Retry available in $_quoteRetrySeconds s',
                          'إعادة المحاولة بعد $_quoteRetrySeconds ثانية',
                          'Erneut versuchen in $_quoteRetrySeconds s')
                      : _tr('Retry quote', 'إعادة طلب عرض السعر',
                          'Angebot erneut anfordern')),
                ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () {
                  if (kDebugMode) debugPrint(
                    '[TOTOTL][PAYMENT][ROUTE_CLOSE] reason=return_button '
                    'contract=${widget.contractId}');
                  Navigator.of(context).pop(
                    _funded
                      ? CompanyFundingOutcome.fundingConfirmed
                      : _paymentStarted &&
                          !_fundingRequestUnconfirmed && !_preflightUnavailable
                        ? CompanyFundingOutcome.collectionStarted
                        : CompanyFundingOutcome.collectionUnconfirmed,
                  );
                },
                child: Text(_tr('Return to contract', 'الرجوع للعقد',
                    'Zurück zum Vertrag')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
