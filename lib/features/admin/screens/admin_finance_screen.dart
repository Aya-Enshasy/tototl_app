import 'package:flutter/material.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/network/api_client.dart';
import '../services/admin_finance_service.dart';
import '../widgets/admin_design.dart';
import 'admin_withdrawal_methods_screen.dart';
import 'admin_finance_configuration_screen.dart';

String _t(String en, String ar) =>
    AppLanguage.locale.value.languageCode == 'ar' ? ar : en;

final AdminFinanceService _finances = AdminFinanceService(ApiClient());

/// The finance tools are intentionally opened by the administrator. Nothing
/// here runs as a background dashboard poll; each record has explicit load.
class AdminFinanceScreen extends StatelessWidget {
  const AdminFinanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AdminColors.bg,
      appBar: AppBar(backgroundColor: Colors.white, foregroundColor: AdminColors.ink,
        title: Text(_t('Finance center', 'المركز المالي'),
          style: const TextStyle(fontWeight: FontWeight.w800))),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        const Icon(Icons.account_balance_rounded, size: 40, color: AdminColors.tealDark),
        const SizedBox(height: 12),
        Text(_t('Financial control desk', 'لوحة إدارة العمليات المالية'),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900,
            color: AdminColors.ink), textAlign: TextAlign.center),
        const SizedBox(height: 9),
        Text(_t('Review the authoritative server state before each action. '
            'Recording a decision never moves funds; execution does.',
            'افحص حالة السيرفر قبل أي إجراء. تسجيل قرار التسوية لا ينقل أموالًا، التنفيذ فقط هو الذي ينقلها.'),
          style: const TextStyle(color: AdminColors.muted, height: 1.55),
          textAlign: TextAlign.center),
        const SizedBox(height: 23),
        _entry(context, Icons.gavel_rounded, _t('Contracts & disputes', 'العقود والنزاعات'),
          _t('Escrow, ledger, decisions and execution', 'الأموال المحجوزة والدفتر والقرارات والتنفيذ'),
          const _ContractFinanceCaseScreen()),
        _entry(context, Icons.receipt_long_outlined, _t('Payment audit', 'تدقيق الدفعات'),
          _t('Reconciliation, refunds and clawbacks', 'مطابقة الرصيد والاسترجاع والتحصيل العكسي'),
          const _PaymentFinanceCaseScreen()),
        _entry(context, Icons.account_balance_wallet_outlined,
          _t('Withdrawal method settings', 'إعدادات طرق السحب'),
          _t('Country, currency and dynamic destination fields', 'الدول والعملات وحقول حساب الاستلام'),
          const AdminWithdrawalMethodsScreen()),
        _entry(context, Icons.currency_exchange_rounded,
          _t('Subscription refunds', 'استرجاع الاشتراكات'),
          _t('Support-approved cancellation and refund', 'استرجاع الاشتراك بموافقة الدعم'),
          const _AdminSubscriptionRefundScreen()),
        _entry(context, Icons.tune_rounded,
          _t('Providers & fee policies', 'مزودو الدفع وسياسات الرسوم'),
          _t('Read operational settings without exposing secrets', 'مراجعة الإعدادات دون إظهار الأسرار'),
          const AdminFinanceConfigurationScreen()),
      ]),
    );
  }

  Widget _entry(BuildContext context, IconData icon, String title,
      String subtitle, Widget destination) => Card(
    elevation: 0, color: Colors.white, margin: const EdgeInsets.only(bottom: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17),
      side: const BorderSide(color: AdminColors.border)),
    child: ListTile(contentPadding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
      leading: CircleAvatar(backgroundColor: AdminColors.tealSoft,
        child: Icon(icon, color: AdminColors.tealDark)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800,
        color: AdminColors.ink)),
      subtitle: Text(subtitle, style: const TextStyle(color: AdminColors.muted)),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => destination)),
    ),
  );
}

Widget _value(String label, Object? value) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 5),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Expanded(flex: 2, child: Text(label, style: const TextStyle(fontSize: 12,
      color: AdminColors.muted))),
    Expanded(flex: 3, child: Text(value?.toString() ?? '—',
      style: const TextStyle(fontSize: 13, color: AdminColors.ink,
        fontWeight: FontWeight.w700))),
  ]),
);

Widget _panel({required String title, required Widget child}) => Card(
  color: Colors.white, elevation: 0, margin: const EdgeInsets.only(bottom: 13),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
    side: const BorderSide(color: AdminColors.border)),
  child: Padding(padding: const EdgeInsets.all(16), child: Column(
    crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w900,
        fontSize: 16, color: AdminColors.ink)),
      const SizedBox(height: 12), child,
    ],
  )),
);

Widget _notice(String text, {bool isError = false}) => Container(
  padding: const EdgeInsets.all(12), margin: const EdgeInsets.only(bottom: 12),
  decoration: BoxDecoration(color: isError ? AdminColors.dangerSoft : AdminColors.tealSoft,
    borderRadius: BorderRadius.circular(12)),
  child: Text(text, style: TextStyle(color: isError ? AdminColors.danger : AdminColors.navy,
    fontSize: 12.5)),
);

Future<bool> _confirm(BuildContext context, String action, String contextLine,
    {bool critical = false}) async {
  return await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
    title: Text(action),
    content: Text('$contextLine\n\n${critical ? _t('This action can move real money. It cannot be automatically undone.',
      'هذا الإجراء قد ينقل أموالًا فعلية، ولا يمكن التراجع عنه تلقائيًا.') : _t('Continue?', 'هل تريد المتابعة؟')}'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(_t('Back', 'رجوع'))),
      FilledButton(style: FilledButton.styleFrom(
        backgroundColor: critical ? AdminColors.danger : AdminColors.tealDark),
        onPressed: () => Navigator.pop(dialog, true), child: Text(_t('Confirm', 'تأكيد'))),
    ],
  )) ?? false;
}

Future<Map<String, String>?> _fieldsDialog(BuildContext context, String title,
    Map<String, String> labels) async {
  final entries = labels.entries.toList();
  final controllers = [for (final item in entries) TextEditingController()];
  try {
    return await showDialog<Map<String, String>>(context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min,
          children: [for (var i = 0; i < entries.length; i++) Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(controller: controllers[i], maxLines: i == entries.length - 1 ? 3 : 1,
              decoration: InputDecoration(labelText: entries[i].value,
                border: const OutlineInputBorder())),
          )],
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_t('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () {
            Navigator.pop(dialog, {for (var i = 0; i < entries.length; i++)
              entries[i].key: controllers[i].text.trim()});
          }, child: Text(_t('Review', 'مراجعة'))),
        ],
      ));
  } finally {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final controller in controllers) { controller.dispose(); }
    });
  }
}

const _decisionReasons = <String>[
  'contract_completed', 'company_cancelled_before_work',
  'pilot_cancelled_before_work', 'company_cancelled_after_work',
  'pilot_breach_after_work', 'mutual_after_work', 'partial_refund',
  'dispute_unresolved',
];

class _ContractFinanceCaseScreen extends StatefulWidget {
  const _ContractFinanceCaseScreen();
  @override State<_ContractFinanceCaseScreen> createState() => _ContractFinanceCaseState();
}

class _ContractFinanceCaseState extends State<_ContractFinanceCaseScreen> {
  final _idInput = TextEditingController();
  Map<String, dynamic>? _contract;
  List<Map<String, dynamic>>? _ledger;
  List<Map<String, dynamic>>? _decisions;
  bool _busy = false;
  String? _message;
  bool _error = false;
  int? _id;

  @override void dispose() { _idInput.dispose(); super.dispose(); }

  Future<void> _load() async {
    if (_busy) return;
    final id = int.tryParse(_idInput.text.trim());
    if (id == null || id < 1) {
      setState(() { _message = _t('Enter a valid contract ID.', 'أدخل رقم عقد صحيح.'); _error = true; });
      return;
    }
    setState(() { _busy = true; _message = null; _contract = null; _ledger = null;
      _decisions = null; _id = null; });
    try {
      final value = await _finances.contract(id);
      if (mounted) setState(() { _id = id; _contract = value; });
    } catch (e) {
      if (mounted) setState(() { _error = true; _message = e.toString(); });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _loadExtra({required bool decisions}) async {
    final id = _id;
    if (_busy || id == null) return;
    setState(() { _busy = true; _message = null; });
    try {
      if (decisions) {
        final rows = await _finances.decisions(id);
        if (mounted) setState(() => _decisions = rows);
      } else {
        final rows = await _finances.ledger(id);
        if (mounted) setState(() => _ledger = rows);
      }
    } catch (e) {
      if (mounted) setState(() { _error = true; _message = e.toString(); });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _mutate(String action, Future<void> Function() job) async {
    if (_busy || _id == null) return;
    if (!await _confirm(context, action, '${_t('Contract', 'العقد')} #$_id', critical: true)) return;
    if (!mounted) return;
    setState(() { _busy = true; _message = null; });
    try {
      await job();
      if (!mounted) return;
      // Read once after the mutation; never repeat the POST in a refresh.
      final contract = await _finances.contract(_id!);
      if (!mounted) return;
      setState(() { _contract = contract; _ledger = null; _decisions = null;
        _error = false; _message = _t('Saved. Reload decisions or ledger to see the latest entry.',
            'تم تنفيذ الإجراء. اعرض القرارات أو الدفتر لمراجعة آخر حركة.'); });
    } catch (e) {
      if (mounted) setState(() { _message = e.toString(); _error = true;
        // An interrupted financial POST may have succeeded. Require a fresh
        // server read rather than allowing an immediate duplicate tap.
        _contract = null; _id = null; _ledger = null; _decisions = null; });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _openDispute() async {
    final data = await _fieldsDialog(context, _t('Open dispute', 'فتح نزاع'),
      {'reason': _t('Required reason', 'سبب النزاع (إجباري)')});
    if (data == null || data['reason']!.isEmpty || !mounted) return;
    await _mutate(_t('Open dispute', 'فتح نزاع'),
      () => _finances.openDispute(_id!, data['reason']!));
  }

  Future<void> _recordDecision({int? supersedes}) async {
    if (_busy || _id == null) return;
    String reason = _decisionReasons.first;
    final overrides = <String, String?>{
      'company_fee': null,
      'pilot_commission': null,
      'processing_fee': null,
      'pilot_earnings': null,
    };
    final decision = TextEditingController();
    final amount = TextEditingController();
    final saved = await showDialog<Map<String, dynamic>>(context: context,
      builder: (dialog) => StatefulBuilder(builder: (ctx, setLocal) => AlertDialog(
        title: Text(_t('Record settlement decision', 'تسجيل قرار تسوية')),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          DropdownButtonFormField<String>(initialValue: reason, isExpanded: true,
            items: [for (final r in _decisionReasons) DropdownMenuItem(value: r,
              child: Text(r, style: const TextStyle(fontSize: 12)))],
            onChanged: (v) => setLocal(() => reason = v ?? reason),
            decoration: InputDecoration(labelText: _t('Settlement cause', 'سبب التسوية'))),
          const SizedBox(height: 12),
          TextField(controller: decision, maxLength: 5000, maxLines: 3,
            decoration: InputDecoration(labelText: _t('Documented grounds (required)', 'مبررات القرار (إجباري)'))),
          TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: _t('Pilot award (optional)', 'استحقاق الطيار (اختياري)'))),
          Text(_t('Optional overrides (only components left undecided by policy)',
            'خيارات الحسم (فقط البنود التي تركتها المصفوفة معلقة)'),
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
          for (final key in overrides.keys)
            DropdownButtonFormField<String>(
              initialValue: overrides[key], isExpanded: true,
              decoration: InputDecoration(labelText: key),
              items: [
                DropdownMenuItem<String>(value: null, child: Text(_t('No override', 'دون تعديل'))),
                for (final disposition in const ['pending_adjudication', 'retained', 'refunded', 'credited'])
                  DropdownMenuItem(value: disposition, child: Text(disposition)),
              ],
              onChanged: (value) => setLocal(() => overrides[key] = value),
            ),
          const SizedBox(height: 8),
          Text(_t('The server rejects overrides to already-decided cells. Recording does not move money.',
            'السيرفر يرفض تغيير البنود المحسومة. تسجيل القرار لا يحرك الأموال.'),
            style: const TextStyle(fontSize: 11, color: AdminColors.muted)),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: Text(_t('Cancel','إلغاء'))),
          FilledButton(onPressed: () { if (decision.text.trim().isEmpty) return;
            Navigator.pop(dialog, <String, dynamic>{'reason': reason,
              'decision': decision.text.trim(), 'amount': amount.text.trim(),
              'dispositions': {for (final entry in overrides.entries)
                if (entry.value != null) entry.key: entry.value!}});
          }, child: Text(_t('Review decision','مراجعة القرار'))),
        ],
      )));
    // A closed dialog can still have a dismiss animation; release next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) { decision.dispose(); amount.dispose(); });
    if (saved == null || !mounted) return;
    await _mutate(_t('Record decision without transferring funds', 'تسجيل قرار دون نقل أموال'),
      () async { await _finances.recordDecision(_id!, reason: saved['reason']!,
        decision: saved['decision'] as String,
        pilotEntitlement: saved['amount'] as String?,
        dispositions: Map<String, String>.from(saved['dispositions'] as Map),
        supersedes: supersedes); });
  }

  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: AdminColors.bg,
    appBar: AppBar(backgroundColor: Colors.white,
      title: Text(_t('Contract settlement', 'تسوية العقد'))),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      _notice(_t('Enter a contract ID. Details load only when requested. Financial steps need confirmation.',
        'أدخل رقم العقد. لا يتم تحميل البيانات إلا بطلب منك. الإجراءات المالية تحتاج تأكيدًا.')),
      Row(children: [
        Expanded(child: TextField(controller: _idInput,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: _t('Contract ID', 'رقم العقد'),
            border: const OutlineInputBorder()))),
        const SizedBox(width: 10),
        FilledButton(onPressed: _busy ? null : _load, child: Text(_t('Load', 'عرض'))),
      ]),
      if (_busy) const Padding(padding: EdgeInsets.only(top: 12),
        child: LinearProgressIndicator()),
      if (_message != null) Padding(padding: const EdgeInsets.only(top: 14),
        child: _notice(_message!, isError: _error)),
      if (_contract != null) ...[
        const SizedBox(height: 16),
        _panel(title: '${_t('Contract', 'عقد')} #$_id', child: Column(children: [
          _value(_t('Status', 'الحالة'), _contract!['status']),
          _value(_t('Amount', 'المبلغ'), _contract!['amount']),
          _value(_t('Currency', 'العملة'), _contract!['currency']),
          _value(_t('Dispute', 'النزاع'), _contract!['dispute_reason'] ?? _contract!['disputed_at']),
        ])),
        _panel(title: _t('Review and action', 'المراجعة والإجراءات'), child: Column(children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: _busy ? null : () => _loadExtra(decisions: false),
              icon: const Icon(Icons.list_alt_rounded), label: Text(_t('Ledger', 'دفتر الحركات'))),
            OutlinedButton.icon(onPressed: _busy ? null : () => _loadExtra(decisions: true),
              icon: const Icon(Icons.fact_check_outlined), label: Text(_t('Decisions', 'القرارات'))),
            OutlinedButton.icon(onPressed: _busy ? null : _openDispute,
              icon: const Icon(Icons.report_problem_outlined), label: Text(_t('Open dispute', 'فتح نزاع'))),
            OutlinedButton(onPressed: _busy ? null : () => _mutate(
              _t('Resolve dispute', 'إغلاق النزاع'), () => _finances.resolveDispute(_id!)),
              child: Text(_t('Resolve dispute', 'إغلاق النزاع'))),
            FilledButton.tonal(onPressed: _busy ? null : () => _recordDecision(),
              child: Text(_t('Record decision', 'تسجيل قرار'))),
          ]),
        ])),
        if (_ledger != null) _panel(title: _t('Contract ledger — oldest first', 'دفتر العقد — الأقدم أولًا'),
          child: _ledger!.isEmpty ? Text(_t('No entries', 'لا يوجد قيود')) : Column(children: [
            for (final row in _ledger!) ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${row['type'] ?? 'Entry'} · ${row['amount'] ?? '—'}'),
              subtitle: Text('${row['created_at'] ?? ''}\n${row['component'] ?? ''} ${row['disposition'] ?? ''}'),
              trailing: Text('${row['escrow_balance_after'] ?? ''}', style: const TextStyle(fontSize: 12)),
            ),
          ])),
        if (_decisions != null) _panel(title: _t('Settlement audit trail', 'سجل قرارات التسوية'),
          child: _decisions!.isEmpty ? Text(_t('No decisions', 'لا يوجد قرارات')) : Column(children: [
            for (final row in _decisions!) Padding(padding: const EdgeInsets.only(bottom: 16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _value(_t('Decision', 'القرار'), '#${row['id']} · ${row['reason']}'),
                _value(_t('Source', 'مصدر القرار'), row['source'] == 'policy'
                    ? _t('Approved policy (automatic)', 'المصفوفة المعتمدة (تلقائي)')
                    : _t('Administrator', 'الأدمن')),
                _value(_t('Executed', 'تم التنفيذ'), row['is_executed']),
                _value(_t('Pilot entitlement', 'استحقاق الطيار'), row['pilot_entitlement_amount']),
                _value(_t('Company refund', 'مردود الشركة'), row['company_refund_amount']),
                Text('${row['decision'] ?? ''}', style: const TextStyle(fontSize: 12)),
                const SizedBox(height: 8),
                if (row['is_executed'] != true &&
                    (row['unresolved_components'] is! List ||
                     (row['unresolved_components'] as List).isEmpty) &&
                    int.tryParse('${row['id']}') != null)
                  Wrap(spacing: 8, children: [
                    FilledButton(onPressed: _busy ? null : () => _mutate(
                      _t('Execute settlement (moves money)', 'تنفيذ التسوية (تحريك أموال)'),
                      () => _finances.executeDecision(int.parse('${row['id']}'))),
                      child: Text(_t('Execute decision', 'تنفيذ القرار'))),
                    OutlinedButton(onPressed: _busy ? null : () => _mutate(
                      _t('Release under decision', 'تحرير مبلغ بموجب القرار'),
                      () => _finances.releaseDecision(int.parse('${row['id']}'))),
                      child: Text(_t('Release', 'تحرير'))),
                    OutlinedButton(onPressed: _busy ? null : () => _recordDecision(
                      supersedes: int.parse('${row['id']}')),
                      child: Text(_t('Supersede', 'قرار بديل'))),
                  ]),
                const Divider(),
              ])),
          ])),
      ],
    ]),
  );
}

class _PaymentFinanceCaseScreen extends StatefulWidget {
  const _PaymentFinanceCaseScreen();
  @override State<_PaymentFinanceCaseScreen> createState() => _PaymentFinanceCaseState();
}

class _PaymentFinanceCaseState extends State<_PaymentFinanceCaseScreen> {
  final _idInput = TextEditingController();
  Map<String, dynamic>? _payment;
  bool _busy = false;
  String? _message;
  bool _error = false;
  int? _id;
  @override void dispose() { _idInput.dispose(); super.dispose(); }

  Future<void> _load() async {
    if (_busy) return;
    final id = int.tryParse(_idInput.text.trim());
    if (id == null || id <= 0) { setState(() { _message = _t('Enter a valid payment ID.', 'أدخل رقم دفعة صحيح.'); _error = true; }); return; }
    setState(() { _busy = true; _message = null; _payment = null; _id = null; });
    try {
      final row = await _finances.payment(id);
      if (mounted) setState(() { _id = id; _payment = row; });
    } catch (e) { if (mounted) setState(() { _message = e.toString(); _error = true; }); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _apply(String title, Future<void> Function() fn) async {
    if (_busy || _id == null) return;
    if (!await _confirm(context, title, '${_t('Payment', 'الدفعة')} #$_id', critical: true)) return;
    if (!mounted) return;
    setState(() { _busy = true; _message = null; });
    try {
      await fn();
      if (!mounted) return;
      final fresh = await _finances.payment(_id!);
      if (mounted) setState(() { _payment = fresh; _error = false;
        _message = _t('Server record refreshed after the action.', 'تم تحديث السجل من السيرفر بعد الإجراء.'); });
    } catch (e) { if (mounted) setState(() { _error = true; _message = e.toString(); _payment = null; }); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _clawback() async {
    final values = await _fieldsDialog(context, _t('Clawback from pilot', 'تحصيل عكسي من الطيار'), {
      'amount': _t('Positive amount', 'المبلغ'),
      'reason': _t('Reason (required)', 'سبب الاسترداد (إجباري)'),
    });
    if (values == null || values['reason']!.isEmpty || !mounted) return;
    await _apply(_t('Clawback paid funds', 'استرداد مبلغ مصروف'),
      () => _finances.clawback(_id!, amount: values['amount']!, reason: values['reason']!));
  }

  Future<void> _refund() async {
    final values = await _fieldsDialog(context, _t('Refund from escrow', 'استرجاع من المبلغ المحجوز'), {
      'amount': _t('Amount (blank = server-defined)', 'المبلغ (فارغ حسب السيرفر)'),
      'reason': _t('Reason', 'السبب'),
    });
    if (values == null || !mounted) return;
    await _apply(_t('Refund escrow', 'استرجاع المبلغ المحجوز'),
      () => _finances.refundPayment(_id!, amount: values['amount'], reason: values['reason']));
  }

  @override Widget build(BuildContext context) {
    final p = _payment;
    // Money-moving actions require an explicit affirmative reconciliation.
    // A missing field must never be interpreted as "balanced".
    final mismatch = p != null && p['balances_agree'] != true;
    return Scaffold(backgroundColor: AdminColors.bg,
      appBar: AppBar(backgroundColor: Colors.white, title: Text(_t('Payment audit', 'تدقيق الدفعات'))),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        _notice(_t('Financial figures are read from the server. A ledger mismatch must be investigated before moving funds.',
          'الأرقام من السيرفر مباشرة. أي اختلاف بين الدفتر والرصيد يحتاج مراجعة قبل نقل أموال.')),
        Row(children: [
          Expanded(child: TextField(controller: _idInput, keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: _t('Payment ID', 'رقم الدفعة'),
              border: const OutlineInputBorder()))),
          const SizedBox(width: 10), FilledButton(onPressed: _busy ? null : _load,
            child: Text(_t('Load', 'عرض'))),
        ]),
        if (_busy) const LinearProgressIndicator(),
        if (_message != null) Padding(padding: const EdgeInsets.only(top: 12),
          child: _notice(_message!, isError: _error)),
        if (p != null) ...[
          const SizedBox(height: 15),
          if (mismatch) _notice(_t('WARNING: ledger reconciliation is missing or failed. Operations are disabled here.',
            'تحذير: مطابقة الدفتر غير متاحة أو فشلت. تم تعطيل الإجراءات المالية من هذه الشاشة.'), isError: true),
          _panel(title: '${_t('Payment', 'دفعة')} #$_id', child: Column(children: [
            _value(_t('Status', 'الحالة'), p['status']),
            _value(_t('Contract', 'العقد'), p['contract_id']),
            _value(_t('Original amount', 'المبلغ الأصلي'), p['amount']),
            _value(_t('Currency', 'العملة'), p['currency']),
            _value(_t('Escrow balance', 'رصيد الحجز'), p['escrow_balance']),
            _value(_t('Ledger balance', 'رصيد الدفتر'), p['ledger_escrow_balance']),
            _value(_t('Balance reconciliation', 'مطابقة الرصيد'), p['balances_agree']),
            _value(_t('Released to pilot', 'المحرر للطيار'), p['released_amount']),
            _value(_t('Escrow refunded', 'مردود الحجز'), p['refunded_amount']),
            _value(_t('Fees refunded', 'الرسوم المسترجعة'), p['fees_refunded_amount']),
            _value(_t('Total company refund', 'إجمالي المردود للشركة'), p['total_refunded_amount']),
            _value(_t('Clawed back', 'المسترد من الطيار'), p['clawed_back_amount']),
            _value(_t('Provider', 'المزوّد'), p['provider']),
          ])),
          _panel(title: _t('Ledger entries', 'قيود الدفتر'),
            child: p['ledger'] is List ? Column(children: [
              for (final entry in (p['ledger'] as List).whereType<Map>())
                ListTile(contentPadding: EdgeInsets.zero,
                  title: Text('${entry['type']} · ${entry['amount']}'),
                  subtitle: Text('${entry['created_at'] ?? ''}\n${entry['component'] ?? ''}'),
                  trailing: Text('${entry['escrow_balance_after'] ?? ''}',
                    style: const TextStyle(fontSize: 11))),
            ]) : Text(_t('No ledger entries returned.', 'لا يوجد قيود ظاهرة.'))),
          _panel(title: _t('Administrative actions', 'الإجراءات الإدارية'),
            child: Wrap(spacing: 10, runSpacing: 8, children: [
              FilledButton.tonal(onPressed: _busy || mismatch ? null : _refund,
                child: Text(_t('Refund escrow', 'استرجاع من الحجز'))),
              OutlinedButton(onPressed: _busy || mismatch ? null : _clawback,
                child: Text(_t('Clawback from pilot', 'استرداد من الطيار'))),
            ])),
        ],
      ]),
    );
  }
}

/// This endpoint has no administrative preview endpoint in the supplied API.
/// Therefore it requires the support agent to enter an explicit ID and
/// acknowledge the lack of a preview before sending one POST.
class _AdminSubscriptionRefundScreen extends StatefulWidget {
  const _AdminSubscriptionRefundScreen();
  @override State<_AdminSubscriptionRefundScreen> createState() => _AdminSubscriptionRefundState();
}

class _AdminSubscriptionRefundState extends State<_AdminSubscriptionRefundScreen> {
  final _id = TextEditingController();
  final _reason = TextEditingController();
  bool _busy = false;
  bool _sent = false;
  Map<String, dynamic>? _result;
  String? _error;

  @override void dispose() { _id.dispose(); _reason.dispose(); super.dispose(); }

  Future<void> _refund() async {
    if (_busy || _sent) return;
    final id = int.tryParse(_id.text.trim());
    if (id == null || id < 1) { setState(() => _error = _t('Enter a valid subscription ID.', 'أدخل رقم اشتراك صحيح.')); return; }
    if (_reason.text.trim().isEmpty) { setState(() => _error = _t('Enter a documented refund reason.', 'اكتب سبب الاسترجاع للتوثيق.')); return; }
    final shouldProceed = await _confirm(context,
      _t('Refund paid subscription #$id?', 'استرجاع الاشتراك المدفوع #$id؟'),
      _t('There is no preview endpoint. Verify the customer and subscription in support records first. A successful refund ends the paid subscription.',
        'لا يوجد مسار لمعاينة الاشتراك. تحقق من هوية العميل ورقم الاشتراك بسجلات الدعم أولًا. الاسترجاع الناجح ينهي الاشتراك المدفوع.'),
      critical: true);
    if (!shouldProceed || !mounted) return;
    // A network error can hide a successful write. Never allow immediate retry.
    setState(() { _busy = true; _sent = true; _error = null; });
    try {
      final result = await _finances.refundSubscription(id, reason: _reason.text.trim());
      if (mounted) setState(() => _result = result);
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override Widget build(BuildContext context) => Scaffold(backgroundColor: AdminColors.bg,
    appBar: AppBar(backgroundColor: Colors.white, title: Text(_t('Subscription refund', 'استرجاع اشتراك'))),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      _notice(_t('Admin-only operation. A refund can immediately cancel a paid subscription. Confirm the subscription through your support process first.',
        'هذا الإجراء للأدمن فقط. استرجاع المبلغ قد ينهي الاشتراك المدفوع فورًا. تحقق من الاشتراك عبر سجلات الدعم أولًا.')),
      TextField(controller: _id, enabled: !_sent, keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: _t('Subscription ID', 'رقم الاشتراك'),
          border: const OutlineInputBorder())),
      const SizedBox(height: 12),
      TextField(controller: _reason, enabled: !_sent, maxLines: 3, maxLength: 2000,
        decoration: InputDecoration(labelText: _t('Refund reason (required)', 'سبب الاسترجاع (إجباري)'),
          border: const OutlineInputBorder())),
      const SizedBox(height: 14),
      FilledButton.icon(onPressed: _busy || _sent ? null : _refund,
        icon: const Icon(Icons.currency_exchange),
        label: Text(_t('Review and issue refund', 'مراجعة وتنفيذ الاسترجاع'))),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) _notice(_error!, isError: true),
      if (_result != null) _panel(title: _t('Confirmed server outcome', 'النتيجة المؤكدة من السيرفر'),
        child: Column(children: [
          _value(_t('Refunded amount', 'المبلغ المسترجع'), _result!['refunded_amount']),
          _value(_t('Currency', 'العملة'), _result!['currency']),
          _value(_t('Subscription status', 'حالة الاشتراك'),
            _result!['subscription'] is Map ? (_result!['subscription'] as Map)['status'] : null),
        ])),
      if (_sent && _result == null) _notice(_t('A request may already have been processed. Leave this page and verify status with support before any further action.',
        'قد يكون السيرفر نفّذ الطلب. غادر الصفحة وتحقق من النتيجة عبر الدعم قبل أي محاولة أخرى.'),
        isError: true),
    ]),
  );
}
