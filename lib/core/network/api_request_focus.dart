import 'dart:async';

/// While the company is entering the funding flow, defer unrelated GETs.
/// Existing requests aren't aborted; payment reads and mutations are NEVER
/// deferred by this coordination. No network permits are held while waiting.
class ApiRequestFocus {
  ApiRequestFocus._();

  static int _paymentUsers = 0;
  static Completer<void>? _backgroundResume;

  static bool get paymentActive => _paymentUsers > 0;

  static PaymentFocusLease startPayment() {
    _paymentUsers++;
    _backgroundResume ??= Completer<void>();
    return PaymentFocusLease._();
  }

  static void _endPayment() {
    if (_paymentUsers == 0) return;
    _paymentUsers--;
    if (_paymentUsers == 0) {
      final resume = _backgroundResume;
      _backgroundResume = null;
      if (resume != null && !resume.isCompleted) resume.complete();
    }
  }

  static bool isBackgroundRead(String path) {
    final p = Uri.parse(path).path.replaceFirst(RegExp(r'^/api/v1/'), '/')
        .replaceFirst(RegExp(r'^/v1/'), '/');
    return p == '/company/applicants' ||
        p == '/company/contracts' ||
        p == '/company/dashboard' ||
        p == '/pilot/dashboard' ||
        p == '/notifications' ||
        p == '/company/profile';
  }

  static Future<void> waitForBackgroundIfPaying(String path) async {
    if (!isBackgroundRead(path)) return;
    // The lease may be released and reacquired between event-loop ticks.
    while (_paymentUsers > 0) {
      final resume = _backgroundResume;
      if (resume == null) return;
      await resume.future;
    }
  }
}

class PaymentFocusLease {
  PaymentFocusLease._();
  bool _released = false;

  void release() {
    if (_released) return;
    _released = true;
    ApiRequestFocus._endPayment();
  }
}
