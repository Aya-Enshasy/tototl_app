import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/subscriptions/services/subscription_service.dart';

void main() {
  test('paid response is a redirect, never a fabricated active subscription', () {
    final result = SubscriptionCheckoutStart.fromApiBody({
      'success': true,
      'data': {
        'subscription': null,
        'client_action': {
          'type': 'redirect',
          'token': 'https://checkout.stripe.com/c/pay/cs_test_123',
        },
      },
    });
    expect(result.subscription, isNull);
    expect(result.uri?.host, 'checkout.stripe.com');
  });

  test('rejects non-Stripe and non-HTTPS redirects', () {
    for (final token in [
      'http://checkout.stripe.com/c/pay/cs_test_1',
      'https://checkout.stripe.com.evil.example/c/pay/cs_test_1',
      'https://evil.example/pay',
    ]) {
      expect(
        () => SubscriptionCheckoutStart.fromApiBody({
          'data': {'subscription': null, 'client_action': {
            'type': 'redirect', 'token': token,
          }},
        }),
        throwsA(isA<SubscriptionException>()),
      );
    }
  });
}
