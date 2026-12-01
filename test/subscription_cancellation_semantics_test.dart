import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/subscriptions/models/subscription_models.dart';

void main() {
  test('scheduled cancellation keeps current paid benefits active', () {
    final subscription = UserSubscriptionModel.fromJson({
      'id': 42,
      'user_id': 1,
      'subscription_plan_id': 2,
      'status': 'active',
      'cancel_at_period_end': true,
      'current_period_end': '2026-12-31T23:59:59Z',
    });
    expect(subscription.isActive, isTrue);
    expect(subscription.cancelAtPeriodEnd, isTrue);
    expect(subscription.isCancelled, isFalse);
    expect(subscription.currentPeriodEnd, isNotNull);
  });
}
