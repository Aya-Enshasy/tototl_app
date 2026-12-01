import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/api_endpoints.dart';
import 'package:tototl_app/features/admin/services/admin_service.dart';
import 'package:tototl_app/features/company/models/company_contract_model.dart';
import 'package:tototl_app/features/subscriptions/services/subscription_service.dart';
import 'package:tototl_app/features/subscriptions/models/subscription_models.dart';

void main() {
  group('Admin transition conflicts', () {
    test('422 status conflict is distinct from ordinary validation error', () {
      const conflict = AdminException('Invalid account status',
        statusCode: 422, isStateConflict: true);
      const validation = AdminException('Reason missing', statusCode: 422);
      expect(conflict.isStateConflict, isTrue);
      expect(validation.isStateConflict, isFalse);
    });
  });

  group('Subscription billing and invoice', () {
    test('refunded payment is a separate ledger entry', () {
      final original = SubscriptionPaymentModel.fromJson({
        'id': 1, 'status': 'funded', 'amount': '25.00', 'currency': 'USD',
      });
      final refund = SubscriptionPaymentModel.fromJson({
        'id': 2, 'status': 'refunded', 'amount': '25.00', 'currency': 'USD',
      });
      expect(original.statusLabel, 'Funded');
      expect(refund.statusLabel, 'Refunded');
      expect(original.id, isNot(refund.id));
    });
    test('invoice rejects insecure URLs and URL userinfo', () {
      final invoice = SubscriptionInvoice.fromJson({
        'invoice_reference': 'inv-1', 'amount': '25.00', 'currency': 'USD',
        'url': 'http://stripe.example/invoice',
        'download_url': 'https://user:pass@example.org/file.pdf',
      });
      expect(invoice.url, isNull);
      expect(invoice.downloadUrl, isNull);
    });
    test('invoice supports https download', () {
      final invoice = SubscriptionInvoice.fromJson({
        'invoice_reference': 'inv-1', 'amount': '25.00', 'currency': 'USD',
        'download_url': 'https://invoice.stripe.com/i/123',
      });
      expect(invoice.url, isNull);
      expect(invoice.downloadUrl!.host, 'invoice.stripe.com');
    });
    test('renewal and portal provider URL must be trusted', () {
      expect(SubscriptionCheckoutStart.isTrustedProviderUri(
        Uri.parse('https://billing.stripe.com/p/session')), isTrue);
      expect(SubscriptionCheckoutStart.isTrustedProviderUri(
        Uri.parse('https://billing.stripe.com.bad.example/p')), isFalse);
    });
  });

  group('Contract cancellation is server-authoritative', () {
    test('confirmed refund uses total including fees', () {
      final contract = CompanyContractModel.fromJson({
        'id': 15, 'status': 'cancelled',
        'payments': [{
          'id': 10, 'contract_id': 15,
          'amount': '1200.00', 'currency': 'USD', 'status': 'refunded',
          'refunded_amount': '1200.00', 'fees_refunded_amount': '74.50',
          'total_refunded_amount': '1274.50',
        }],
      });
      expect(contract.companyCancellationOutcome, contains('1274.50 USD'));
      expect(contract.companyCancellationOutcome, isNot(contains('1200.00 USD')));
    });
    test('does not invent a refund if only escrow amount is known', () {
      final contract = CompanyContractModel.fromJson({
        'status': 'cancelled', 'payments': [{
          'id': 9, 'status': 'refunded', 'refunded_amount': '200.00',
          'total_refunded_amount': null,
        }],
      });
      expect(contract.companyCancellationOutcome, contains('not yet confirmed'));
      expect(contract.companyCancellationOutcome, isNot(contains('200.00')));
    });
    test('termination reports hold, never a promised refund', () {
      final contract = CompanyContractModel.fromJson({
        'status': 'terminated', 'payments': [{
          'id': 9, 'status': 'held', 'escrow_balance': '1200.00',
        }],
      });
      expect(contract.companyCancellationOutcome, contains('held'));
      expect(contract.companyCancellationOutcome, isNot(contains('refund confirmed')));
    });
  });

  group('Finance operation routes match OpenAPI', () {
    test('payment provider management', () {
      expect(ApiEndpoints.adminPaymentProvider(4), '/admin/payment-providers/4');
      expect(ApiEndpoints.adminDeactivatePaymentProvider(4),
        '/admin/payment-providers/4/deactivate');
    });
    test('fee policy versioning and status', () {
      expect(ApiEndpoints.adminFeePolicy(7), '/admin/fee-policies/7');
      expect(ApiEndpoints.adminFeePolicyVersions(7), '/admin/fee-policies/7/versions');
      expect(ApiEndpoints.adminActivateFeePolicy(7), '/admin/fee-policies/7/activate');
      expect(ApiEndpoints.adminDeactivateFeePolicy(7), '/admin/fee-policies/7/deactivate');
    });
  });
}
