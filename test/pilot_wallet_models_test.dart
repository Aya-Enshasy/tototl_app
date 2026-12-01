import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/features/wallet/models/pilot_wallet_models.dart';

void main() {
  test('money has exact cents and rejects unsafe or malformed amounts', () {
    expect(WalletMoney.tryParse('200.05')?.cents, 20005);
    expect(WalletMoney.tryParse('2.5')?.apiAmount, '2.50');
    expect(WalletMoney.tryParse('0', positive: true), isNull);
    expect(WalletMoney.tryParse('2.003'), isNull);
    expect(WalletMoney.tryParse('-3.00'), isNull);
    expect(WalletMoney.tryParse('10000000000000.00'), isNull);
  });

  test('available balance is independent from total and reserved', () {
    final wallet = PilotWalletSummary.fromJson({
      'currency': 'USD',
      'balance': '500.00',
      'reserved_amount': '300.00',
      'available': '200.00',
    });
    expect(wallet.available.cents, 20000);
    expect(wallet.balance.cents, 50000);
    expect(wallet.reserved.cents, 30000);
  });

  test('dynamic payout fields follow method schema, not fixed UI fields', () {
    final method = PilotWithdrawalMethod.fromJson({
      'id': 6,
      'name': 'Bank transfer',
      'fields': {
        'routing_number': {'label': 'ABA', 'rules': ['required', 'size:9']},
        'memo': {'label': 'Memo', 'rules': ['nullable', 'max:10']},
      },
    });
    expect(method.fields.length, 2);
    expect(method.fields.first.validate('12345678'), contains('9'));
    expect(method.fields.first.validate('123456789'), isNull);
    expect(method.fields.last.validate(''), isNull);
    expect(method.fields.last.validate('12345678901'), isNotNull);
  });
}
