/// The backend sends monetary amounts as decimal strings. Do not use binary
/// floating point for balances, withdrawal amounts or their comparisons.
class WalletMoney {
  WalletMoney._(this.cents);
  final int cents;

  static WalletMoney? tryParse(Object? input, {bool positive = false}) {
    final raw = (input ?? '').toString().trim();
    // Keep all amounts within an explicitly safe range for 64-bit Dart ints.
    if (!RegExp(r'^\d{1,12}(?:\.\d{1,2})?$').hasMatch(raw)) return null;
    final pieces = raw.split('.');
    final major = int.tryParse(pieces[0]);
    final fraction = int.tryParse(
      pieces.length == 1 ? '00' : pieces[1].padRight(2, '0'),
    );
    if (major == null || fraction == null) return null;
    final result = WalletMoney._(major * 100 + fraction);
    return positive && result.cents == 0 ? null : result;
  }

  String get apiAmount =>
      '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
}

class PilotWalletSummary {
  const PilotWalletSummary({
    required this.currency,
    required this.balance,
    required this.reserved,
    required this.available,
  });
  final String currency;
  final WalletMoney balance;
  final WalletMoney reserved;
  final WalletMoney available;

  factory PilotWalletSummary.fromJson(Map<String, dynamic> json) {
    final balance = WalletMoney.tryParse(json['balance']);
    final reserved = WalletMoney.tryParse(json['reserved_amount']);
    final available = WalletMoney.tryParse(json['available']);
    if (balance == null || reserved == null || available == null) {
      throw const FormatException('Invalid wallet amount from server.');
    }
    return PilotWalletSummary(
      currency: json['currency']?.toString() ?? 'USD',
      balance: balance,
      reserved: reserved,
      available: available,
    );
  }
}

class PayoutFieldSpec {
  const PayoutFieldSpec({
    required this.key,
    required this.label,
    required this.rules,
    this.placeholder,
    this.help,
  });

  final String key;
  final String label;
  final List<String> rules;
  final String? placeholder;
  final String? help;

  bool get isRequired => rules.contains('required');

  String? validate(String input) {
    final value = input.trim();
    if (isRequired && value.isEmpty) return '$label is required.';
    if (value.isEmpty) return null;
    for (final rule in rules) {
      if (rule.startsWith('size:')) {
        final length = int.tryParse(rule.substring(5));
        if (length != null && value.length != length) {
          return '$label must contain $length characters.';
        }
      }
      if (rule.startsWith('max:')) {
        final length = int.tryParse(rule.substring(4));
        if (length != null && value.length > length) {
          return '$label cannot exceed $length characters.';
        }
      }
    }
    return null;
  }

  static PayoutFieldSpec fromEntry(String key, Object? raw) {
    final entry = raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
    final rules = entry['rules'];
    return PayoutFieldSpec(
      key: key,
      label: entry['label']?.toString() ?? key.replaceAll('_', ' '),
      rules: rules is List ? rules.map((item) => item.toString()).toList() : const [],
      placeholder: entry['placeholder']?.toString(),
      help: entry['help']?.toString(),
    );
  }
}

class PilotWithdrawalMethod {
  const PilotWithdrawalMethod({
    required this.id,
    required this.name,
    required this.fields,
    this.description = '',
    this.estimatedFee = '0.00',
    this.estimatedDays,
  });
  final int id;
  final String name;
  final String description;
  final List<PayoutFieldSpec> fields;
  final String estimatedFee;
  final int? estimatedDays;

  factory PilotWithdrawalMethod.fromJson(Map<String, dynamic> json) {
    final rawFields = json['fields'];
    return PilotWithdrawalMethod(
      id: int.tryParse('${json['id']}') ?? 0,
      name: json['name']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      estimatedFee: json['estimated_fee']?.toString() ?? '0.00',
      estimatedDays: int.tryParse('${json['estimated_days']}'),
      fields: rawFields is Map
          ? rawFields.entries.map((entry) => PayoutFieldSpec.fromEntry(
              entry.key.toString(), entry.value)).toList()
          : const [],
    );
  }
}

class PilotPayoutAccount {
  const PilotPayoutAccount({
    required this.id,
    required this.withdrawalMethodId,
    required this.label,
    required this.isComplete,
    required this.missingFields,
  });

  final int id;
  final int withdrawalMethodId;
  final String label;
  final bool isComplete;
  final List<String> missingFields;

  factory PilotPayoutAccount.fromJson(Map<String, dynamic> json) {
    final method = json['withdrawal_method'];
    final methodId = method is Map ? method['id'] : json['withdrawal_method_id'];
    return PilotPayoutAccount(
      id: int.tryParse('${json['id']}') ?? 0,
      withdrawalMethodId: int.tryParse('$methodId') ?? 0,
      label: json['label']?.toString() ?? '',
      isComplete: json['is_complete'] == true,
      missingFields: (json['missing_fields'] is List)
          ? (json['missing_fields'] as List).map((e) => e.toString()).toList()
          : const [],
    );
  }
}

class PilotWithdrawal {
  const PilotWithdrawal({
    required this.id,
    required this.amount,
    required this.status,
    required this.currency,
    this.createdAt,
  });
  final int id;
  final String amount;
  final String status;
  final String currency;
  final DateTime? createdAt;

  bool get canCancel => status == 'requested';

  factory PilotWithdrawal.fromJson(Map<String, dynamic> json) => PilotWithdrawal(
    id: int.tryParse('${json['id']}') ?? 0,
    amount: json['amount']?.toString() ?? '0.00',
    status: json['status']?.toString() ?? '',
    currency: json['currency']?.toString() ?? 'USD',
    createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
  );
}

class WalletTransaction {
  const WalletTransaction({
    required this.type, required this.amount,
    required this.balanceAfter, this.contractId, this.createdAt,
  });
  final String type;
  final String amount;
  final String balanceAfter;
  final int? contractId;
  final DateTime? createdAt;

  factory WalletTransaction.fromJson(Map<String, dynamic> json) => WalletTransaction(
    type: json['type']?.toString() ?? '',
    amount: json['amount']?.toString() ?? '0.00',
    balanceAfter: json['balance_after']?.toString() ?? '0.00',
    contractId: int.tryParse('${json['contract_id']}'),
    createdAt: DateTime.tryParse(json['created_at']?.toString() ?? ''),
  );
}
