import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/api_endpoints.dart';
import 'package:tototl_app/features/company/models/company_contract_model.dart';
import 'package:tototl_app/features/payments/models/payment_model.dart';

void main() {
  group('Admin finance route contracts', () {
    test('administrative mutations target the documented API version', () {
      expect(ApiEndpoints.adminContractDispute(8), '/admin/contracts/8/dispute');
      expect(ApiEndpoints.adminResolveDispute(8), '/admin/contracts/8/dispute/resolve');
      expect(ApiEndpoints.adminContractAdjudications(8), '/admin/contracts/8/adjudications');
      expect(ApiEndpoints.adminExecuteAdjudication(3), '/admin/adjudications/3/execute');
      expect(ApiEndpoints.adminPaymentClawback(4), '/admin/payments/4/clawback');
      expect(ApiEndpoints.adminPaymentRefund(4), '/admin/payments/4/refund');
      expect(ApiEndpoints.adminWithdrawalMethods, '/admin/withdrawal-methods');
      expect(ApiEndpoints.adminDeactivateWithdrawalMethod(6),
          '/admin/withdrawal-methods/6/deactivate');
    });
  });

  group('Company refund display uses server totals', () {
    const response = {
      'id': 10,
      'contract_id': 15,
      'amount': '1200.00',
      'currency': 'USD',
      'status': 'refunded',
      'refunded_amount': '1200.00',
      'fees_refunded_amount': '74.50',
      'total_refunded_amount': '1274.50',
      'escrow_balance': '0.00',
      'released_amount': '0.00',
    };

    test('the account-facing total includes refunded fees', () {
      final payment = PaymentModel.fromJson(response);
      expect(payment.companyRefundLabel, 'USD 1274.50');
      expect(payment.refundedAmount, '1200.00');
      expect(payment.feesRefundedAmount, '74.50');
    });

    test('contract detail conversion preserves the original amounts', () {
      final serialized = CompanyContractPaymentModel.fromJson(response).toJson();
      expect(serialized['total_refunded_amount'], '1274.50');
      expect(serialized['fees_refunded_amount'], '74.50');
      expect(serialized['refunded_amount'], '1200.00');
    });

    test('no invented total when the backend omitted it', () {
      final payment = PaymentModel.fromJson({
        ...response,
        'total_refunded_amount': null,
        'refunded_amount': '1200.00',
      });
      expect(payment.companyRefundLabel, isEmpty);
    });
  });
}
