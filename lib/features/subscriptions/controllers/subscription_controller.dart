import '../models/subscription_models.dart';
import '../services/subscription_service.dart';

class SubscriptionController {
  final SubscriptionService service;
  SubscriptionController(this.service);

  bool isLoading = false;
  bool isActing = false;
  bool currentLoaded = false;
  String? errorMessage;
  String? actionErrorMessage;

  List<SubscriptionPlanModel> plans = const [];
  UserSubscriptionModel? current;
  List<UserSubscriptionModel> history = const [];
  List<SubscriptionPaymentModel> payments = const [];

  Future<bool> loadAll() async {
    if (isLoading) return plans.isNotEmpty && currentLoaded;
    isLoading = true;
    // A failed refresh must never leave an old authorization state marked as fresh.
    currentLoaded = false;
    errorMessage = null;
    try {
      // Start independent requests together. History and payments must never
      // block the plan picker from opening (especially after a quota hit).
      final currentRequest = _loadCurrentSafe();
      plans = List.unmodifiable(await service.getPlans());
      await currentRequest;
      // Fetch history/payments only when Manage is opened, to avoid
      // unnecessary API bursts and Cloudflare rate limiting.
      return plans.isNotEmpty && currentLoaded;
    } catch (e) {
      errorMessage = e.toString();
      return false;
    } finally {
      isLoading = false;
    }
  }

  Future<void> _loadCurrentSafe() async {
    try {
      current = await service.getCurrent();
      currentLoaded = true;
    } catch (e) {
      errorMessage = 'Could not verify current subscription: $e';
    }
  }

  Future<void> loadOptionalDetails() async {
    await Future.wait<void>([_loadHistorySafe(), _loadPaymentsSafe()]);
  }

  Future<bool> choosePlan(SubscriptionPlanModel plan) async {
    if (isActing || !currentLoaded) return false;
    isActing = true;
    actionErrorMessage = null;
    try {
      if (!plan.isActive || !plans.any((available) => available.id == plan.id)) {
        throw const SubscriptionException('This plan is no longer available. Please refresh.');
      }
      final active = current;
      if (active != null && active.isActive && active.subscriptionPlanId == plan.id) {
        return true;
      }
      // The backend does not yet expose Stripe checkout/verification.
      // Never create a paid subscription through the simulated gateway.
      if (!plan.isFree) {
        throw const SubscriptionException(
          'Secure Stripe checkout is not available yet. No payment was made.',
        );
      }
      if (active != null && active.isActive) {
        current = await service.changePlan(subscriptionId: active.id, planId: plan.id);
      } else {
        current = await service.subscribe(plan.id);
      }
      await refreshAfterAction();
      if (currentLoaded && current?.isActive == true && current?.subscriptionPlanId == plan.id) {
        return true;
      }
      actionErrorMessage = 'Subscription submitted, but activation is not confirmed. Refresh to check its status.';
      return false;
    } catch (e) {
      actionErrorMessage = e.toString();
      return false;
    } finally {
      isActing = false;
    }
  }

  Future<bool> setPaused(bool paused) async {
    final previous = current;
    if (previous == null || isActing || !currentLoaded) return false;
    if (paused && !previous.isActive) return false;
    if (!paused && previous.status != 'paused') return false;
    isActing = true;
    actionErrorMessage = null;
    try {
      final updated = paused
          ? await service.pause(previous.id)
          : await service.resume(previous.id);
      current = updated;
      await refreshAfterAction();
      // The response can be valid even if a separate GET refresh is delayed.
      if (!currentLoaded) {
        actionErrorMessage = 'Operation submitted; status not confirmed. Refresh before another action.';
        return false;
      }
      return paused ? current?.status == 'paused' : current?.isActive == true;
    } catch (e) {
      actionErrorMessage = e.toString();
      return false;
    } finally {
      isActing = false;
    }
  }

  Future<bool> cancelCurrent() async {
    final active = current;
    if (active == null || !active.isActive || isActing) return false;
    isActing = true;
    actionErrorMessage = null;
    try {
      current = await service.cancel(active.id);
      await refreshAfterAction();
      // New API contract: cancellation is non-renewal at the paid period's
      // end. A still-active subscription with this flag is SUCCESS, not an
      // error. Entitlements must remain effective until that date.
      if (currentLoaded &&
          (current?.cancelAtPeriodEnd == true || current?.isCancelled == true)) {
        return true;
      }
      actionErrorMessage ??= 'Could not verify the non-renewal request. Refresh your subscription.';
      return false;
    } catch (e) {
      actionErrorMessage = e.toString();
      return false;
    } finally {
      isActing = false;
    }
  }

  Future<void> refreshAfterAction() async {
    currentLoaded = false;
    try {
      current = await service.getCurrent();
      currentLoaded = true;
    } catch (e) {
      actionErrorMessage = 'Could not confirm the latest subscription state: $e';
    }
    await Future.wait<void>([_loadHistorySafe(), _loadPaymentsSafe()]);
  }

  Future<void> _loadHistorySafe() async {
    try {
      history = List.unmodifiable(await service.getHistory());
    } catch (_) {
      // History must not hide available plans or prevent free activation.
    }
  }

  Future<void> _loadPaymentsSafe() async {
    try {
      payments = List.unmodifiable(await service.getPayments());
    } catch (_) {
      // Payment history can be retried separately.
    }
  }

  SubscriptionPlanModel? planById(int id) {
    for (final plan in plans) {
      if (plan.id == id) return plan;
    }
    return null;
  }
}
