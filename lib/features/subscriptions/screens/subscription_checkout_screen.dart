import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../models/subscription_models.dart';
import '../services/pending_subscription_checkout_store.dart';
import '../services/subscription_service.dart';

/// A deliberate one-shot POST, resumable provider URL and server-confirmed
/// activation. Returning from a browser does NOT confirm payment.
class SubscriptionCheckoutScreen extends StatefulWidget {
  const SubscriptionCheckoutScreen({
    super.key, required this.plan, this.currentSubscriptionId,
    this.renewSubscriptionId,
  });
  final SubscriptionPlanModel plan;
  final int? currentSubscriptionId;
  final int? renewSubscriptionId;

  @override
  State<SubscriptionCheckoutScreen> createState() => _SubscriptionCheckoutScreenState();
}

class _SubscriptionCheckoutScreenState extends State<SubscriptionCheckoutScreen> {
  final SubscriptionService _service = SubscriptionService(ApiClient());
  Uri? _uri;
  bool _pending = false;
  bool _working = true;
  String? _error;

  // Renewal and normal purchases cannot reuse the same pending attempt.
  // A negative key is namespaced to this account's old subscription ID.
  int get _attemptKey => widget.renewSubscriptionId == null
      ? widget.plan.id : -widget.renewSubscriptionId!;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    try {
      final pending = await PendingSubscriptionCheckoutStore.read(_attemptKey);
      if (!mounted) return;
      setState(() { _pending = pending != null; _uri = pending?.uri; });
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _start() async {
    if (_working || _pending) return;
    setState(() { _working = true; _error = null; });
    try {
      // Marker BEFORE POST prevents duplicate financial requests after a
      // timeout, app navigation or provider-side delay.
      await PendingSubscriptionCheckoutStore.markStarted(_attemptKey);
      if (!mounted) return;
      setState(() => _pending = true);
      final result = widget.renewSubscriptionId != null
          ? await _service.beginRenewal(widget.renewSubscriptionId!)
          : await _service.beginPaidCheckout(
              planId: widget.plan.id,
              currentSubscriptionId: widget.currentSubscriptionId);
      if (result.subscription?.isActive == true &&
          result.subscription?.subscriptionPlanId == widget.plan.id) {
        await _check();
        return;
      }
      if (result.uri == null) {
        throw const SubscriptionException('The subscription needs verification.');
      }
      await PendingSubscriptionCheckoutStore.saveUri(_attemptKey, result.uri!);
      if (!mounted) return;
      setState(() => _uri = result.uri);
      await _open();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _open() async {
    final uri = _uri;
    if (uri == null || _working && !_pending) return;
    if (!SubscriptionCheckoutStart.isTrustedProviderUri(uri)) {
      if (mounted) setState(() => _error = 'Invalid payment provider URL.');
      return;
    }
    bool opened = false;
    try { opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView); }
    catch (_) { /* Another safe browser mode will be tried below. */ }
    if (!opened) {
      try { opened = await launchUrl(uri, mode: LaunchMode.externalApplication); }
      catch (_) { /* No browser available on this device. */ }
    }
    if (!mounted) return;
    if (!opened) {
      setState(() => _error = AppLanguage.locale.value.languageCode == 'ar'
          ? 'تعذّر فتح صفحة الدفع. جرّبي فتحها من جديد بدون إنشاء طلب جديد.'
          : 'Could not open the browser. You can reopen the same Checkout session.');
    }
  }

  Future<void> _check() async {
    if (_working && _uri != null) return;
    setState(() { _working = true; _error = null; });
    try {
      final current = await _service.getCurrent();
      if (!mounted) return;
      if (current?.subscriptionPlanId == widget.plan.id &&
          (current!.isActive || current.isPastDue)) {
        await PendingSubscriptionCheckoutStore.clear(_attemptKey);
        if (mounted) Navigator.of(context).pop(true);
        return;
      }
      setState(() => _error = AppLanguage.locale.value.languageCode == 'ar'
          ? 'الدفع أو التفعيل لسه غير مؤكّد عند السيرفر. افحصي لاحقًا، ولا تعيدي إنشاء الدفع.'
          : 'Activation is not confirmed by the server yet. Check again without starting a new payment.');
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ar = AppLanguage.locale.value.languageCode == 'ar';
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: Text(ar ? 'الدفع الآمن للاشتراك' : 'Secure subscription checkout')),
      body: ListView(padding: const EdgeInsets.all(22), children: [
        Container(
          padding: const EdgeInsets.all(23),
          decoration: BoxDecoration(color: Colors.white,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Icon(Icons.verified_user_outlined, size: 50, color: AppColors.primary),
            const SizedBox(height: 12),
            Text(widget.plan.displayName, textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 22)),
            Text(widget.plan.priceLabel, textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            const SizedBox(height: 15),
            Text(ar
                ? 'بيتم تأكيد الاشتراك من السيرفر بعد الدفع عند المزوّد، مش من مجرد الرجوع للتطبيق.'
                : 'The subscription activates only after the payment provider confirms it to the server.',
              textAlign: TextAlign.center, style: const TextStyle(fontSize: 13)),
            const SizedBox(height: 19),
            if (_working) const LinearProgressIndicator(),
            if (_error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(_error!, textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red, fontSize: 12))),
            if (!_pending)
              FilledButton.icon(onPressed: _working ? null : _start,
                icon: const Icon(Icons.lock_outline),
                label: Text(ar ? 'المتابعة للدفع الآمن' : 'Continue to secure payment'))
            else ...[
              if (_uri != null) OutlinedButton.icon(
                onPressed: _working ? null : _open,
                icon: const Icon(Icons.open_in_browser),
                label: Text(ar ? 'فتح نفس جلسة الدفع' : 'Resume the same checkout')),
              FilledButton.icon(
                onPressed: _working ? null : _check,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(ar ? 'فحص تأكيد الاشتراك' : 'Check activation status')),
            ],
          ]),
        ),
      ]),
    );
  }
}
