import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/network/api_client.dart';
import '../../../core/theme/app_colors.dart';
import '../models/pilot_wallet_models.dart';
import '../services/pilot_wallet_service.dart';

const _ink = Color(0xFF09253A);
const _teal = Color(0xFF0D9BA6);
const _pale = Color(0xFFE7F9F8);
const _line = Color(0xFFE2EAF0);

String _walletText(String english, String arabic) =>
    AppLanguage.locale.value.languageCode == 'ar' ? arabic : english;

class PilotWalletScreen extends StatefulWidget {
  const PilotWalletScreen({super.key});

  @override
  State<PilotWalletScreen> createState() => _PilotWalletScreenState();
}

class _PilotWalletScreenState extends State<PilotWalletScreen>
    with WidgetsBindingObserver {
  final PilotWalletService _service = PilotWalletService(ApiClient());
  PilotWalletSummary? _wallet;
  List<PilotWithdrawal>? _withdrawals;
  List<WalletTransaction>? _transactions;
  bool _loading = true;
  DateTime? _lastWalletRefresh;
  bool _walletInFlight = false;
  static const _resumeRefreshCooldown = Duration(seconds: 30);
  Timer? _pollTimer;
  bool _foreground = true;
  bool _loadingList = false;
  bool _mutating = false;
  final Set<int> _cancelAttempted = <int>{};
  int _tab = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshWallet();
    // The server credits the pilot only after its review/release schedule.
    // Check the balance at low frequency while this page is alive; do not
    // fetch withdrawal lists or trigger background bursts.
    _pollTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      if (mounted && _foreground && !_mutating && !_walletInFlight) {
        _refreshWallet();
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (!_foreground || !mounted || _mutating) return;
    final last = _lastWalletRefresh;
    if (last != null && DateTime.now().difference(last) < _resumeRefreshCooldown) return;
    _refreshWallet();
  }

  Future<void> _refreshWallet() async {
    if (_mutating || _walletInFlight) return;
    _walletInFlight = true;
    setState(() { _loading = true; _error = null; });
    try {
      final wallet = await _service.wallet();
      _lastWalletRefresh = DateTime.now();
      if (!mounted) return;
      setState(() { _wallet = wallet; _loading = false; });
    } catch (error) {
      if (mounted) setState(() { _loading = false; _error = error.toString(); });
    } finally {
      _walletInFlight = false;
    }
  }

  Future<void> _showTab(int value, {bool force = false}) async {
    if (_loadingList || _mutating) return;
    setState(() { _tab = value; _error = null; });
    if (!force && ((value == 0 && _withdrawals != null) ||
        (value == 1 && _transactions != null))) return;
    setState(() => _loadingList = true);
    try {
      // Lazy loading: only the selected tab's list generates an API request.
      if (value == 0) {
        final items = await _service.withdrawals();
        if (mounted) setState(() => _withdrawals = items);
      } else {
        final items = await _service.transactions();
        if (mounted) setState(() => _transactions = items);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loadingList = false);
    }
  }

  Future<void> _openWithdrawal() async {
    final wallet = _wallet;
    if (wallet == null || wallet.available.cents <= 0) return;
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _RequestWithdrawalScreen(
        service: _service, available: wallet.available,
        currency: wallet.currency,
      )),
    );
    if (!mounted || created != true) return;
    // The server already reserved the money. Refresh the summary first and
    // request the selected list only once, never a burst of background GETs.
    await _refreshWallet();
    if (mounted) await _showTab(0, force: true);
  }

  Future<void> _cancel(PilotWithdrawal item) async {
    if (_mutating || !item.canCancel || _cancelAttempted.contains(item.id)) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
      AlertDialog(
        title: Text(_walletText('Cancel withdrawal?', 'إلغاء طلب السحب؟')),
        content: Text(_walletText('The reserved amount will become available again after confirmation.',
            'المبلغ المحجوز برجع للمتاح بعد تأكيد السيرفر.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
            child: Text(_walletText('Keep', 'الاحتفاظ بالطلب'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
            child: Text(_walletText('Cancel request', 'إلغاء الطلب'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // A lost response must not invite a second mutation against the same
    // request until a server refresh has established its new status.
    setState(() {
      _mutating = true;
      _error = null;
      _cancelAttempted.add(item.id);
    });
    try {
      await _service.cancelWithdrawal(item.id);
      if (!mounted) return;
      setState(() => _mutating = false);
      await _refreshWallet();
      if (mounted) await _showTab(0, force: true);
    } catch (error) {
      if (mounted) setState(() { _mutating = false; _error = error.toString(); });
    }
  }

  String _status(String status) => switch (status) {
    'requested' => _walletText('Requested', 'قيد المراجعة'),
    'approved' => _walletText('Approved', 'تمت الموافقة'),
    'paid' => _walletText('Paid', 'تم الصرف'),
    'rejected' => _walletText('Rejected', 'مرفوض'),
    'cancelled' => _walletText('Cancelled', 'ملغي'),
    _ => status,
  };

  @override
  Widget build(BuildContext context) {
    final wallet = _wallet;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        backgroundColor: AppColors.bg,
        elevation: 0,
        title: Text(_walletText('My Wallet', 'محفظتي'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _ink)),
        actions: [
          IconButton(tooltip: _walletText('Refresh balance', 'تحديث الرصيد'),
            onPressed: _loading || _mutating ? null : _refreshWallet,
            icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await _refreshWallet();
          if (mounted) await _showTab(_tab, force: true);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(colors: [_ink, Color(0xFF0E5B70)],
                    begin: Alignment.topLeft, end: Alignment.bottomRight),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.account_balance_wallet_outlined, color: Color(0xFF91E6DF)),
                  const SizedBox(width: 9),
                  Text(_walletText('Available to withdraw', 'المتاح للسحب'),
                    style: const TextStyle(color: Colors.white70, fontSize: 13)),
                ]),
                const SizedBox(height: 15),
                Text(wallet == null ? (_loading ? '…' : '—') :
                    '${wallet.available.apiAmount} ${wallet.currency}',
                  style: const TextStyle(color: Colors.white, fontSize: 30,
                      fontWeight: FontWeight.w900, letterSpacing: -.4)),
                const SizedBox(height: 17),
                const Divider(color: Colors.white24),
                Row(children: [
                  Expanded(child: _balanceStat(_walletText('Total balance', 'الرصيد الكلي'),
                      wallet?.balance.apiAmount)),
                  Expanded(child: _balanceStat(_walletText('Reserved', 'محجوز للسحب'),
                      wallet?.reserved.apiAmount)),
                ]),
                const SizedBox(height: 18),
                SizedBox(width: double.infinity, child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white,
                      foregroundColor: _ink,
                      padding: const EdgeInsets.symmetric(vertical: 13)),
                  onPressed: _loading || _mutating || wallet == null ||
                      wallet.available.cents == 0 ? null : _openWithdrawal,
                  icon: const Icon(Icons.arrow_outward_rounded, size: 19),
                  label: Text(_walletText('Request withdrawal', 'طلب سحب الرصيد'),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                )),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(_walletText(
                'Completed contracts are credited only after the review period and server release. Refresh to see confirmed funds.',
                'مستحقات العقود المكتملة بتنزل للمحفظة فقط بعد انتهاء مدة المراجعة وتحريرها من السيرفر. حدّث الرصيد للتحقق.'),
                style: const TextStyle(color: _ink, fontSize: 12, height: 1.5)),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            if (_error != null) Padding(
              padding: const EdgeInsets.only(top: 14),
              child: _walletError(_error!),
            ),
            const SizedBox(height: 23),
            Text(_walletText('Wallet activity', 'حركة المحفظة'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: _ink)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(child: _tabButton(0, _walletText('Withdrawals', 'طلبات السحب'))),
              const SizedBox(width: 8),
              Expanded(child: _tabButton(1, _walletText('Transactions', 'سجل الرصيد'))),
            ]),
            const SizedBox(height: 14),
            if (_loadingList || _mutating)
              const Center(child: Padding(padding: EdgeInsets.all(24),
                child: CircularProgressIndicator()))
            else if (_tab == 0 && _withdrawals == null || _tab == 1 && _transactions == null)
              _emptySection(_walletText('Open the selected tab to load its records.',
                  'اضغطي على القسم لعرض السجل بدون طلبات إضافية.'),
                action: () => _showTab(_tab, force: true))
            else if (_tab == 0)
              ..._withdrawalTiles()
            else
              ..._transactionTiles(),
          ],
        ),
      ),
    );
  }

  Widget _balanceStat(String title, String? amount) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
        const SizedBox(height: 4),
        Text(amount ?? '—', style: const TextStyle(fontSize: 19,
          fontWeight: FontWeight.w800, color: Colors.white)),
      ]);

  Widget _tabButton(int tab, String label) => OutlinedButton(
    onPressed: _loadingList ? null : () => _showTab(tab),
    style: OutlinedButton.styleFrom(
      foregroundColor: _tab == tab ? Colors.white : _ink,
      backgroundColor: _tab == tab ? _teal : Colors.white,
      side: BorderSide(color: _tab == tab ? _teal : _line),
      padding: const EdgeInsets.symmetric(vertical: 13),
    ),
    child: Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
  );

  List<Widget> _withdrawalTiles() {
    final entries = _withdrawals ?? [];
    if (entries.isEmpty) return [_emptySection(
      _walletText('No withdrawal requests yet.', 'ما في طلبات سحب لحد الآن.'))];
    return entries.map((item) => _WalletListCard(
      icon: Icons.payments_outlined,
      title: '${item.amount} ${item.currency}',
      subtitle: _status(item.status),
      trailing: item.canCancel ? TextButton(
        onPressed: _mutating || _cancelAttempted.contains(item.id)
            ? null : () => _cancel(item),
        child: Text(_walletText('Cancel', 'إلغاء')),
      ) : null,
    )).toList();
  }

  List<Widget> _transactionTiles() {
    final entries = _transactions ?? [];
    if (entries.isEmpty) return [_emptySection(
      _walletText('No wallet transactions yet.', 'ما في حركات رصيد حتى الآن.'))];
    return entries.map((item) => _WalletListCard(
      icon: item.type == 'escrow_release'
          ? Icons.south_west_rounded : Icons.north_east_rounded,
      title: '${item.amount} ${_wallet?.currency ?? 'USD'}',
      subtitle: '${item.type.replaceAll('_', ' ')}  •  '
          '${_walletText('After:', 'الرصيد بعدها:')} ${item.balanceAfter}',
    )).toList();
  }

  Widget _emptySection(String message, {VoidCallback? action}) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(color: Colors.white,
      borderRadius: BorderRadius.circular(18), border: Border.all(color: _line)),
    child: Column(children: [
      const Icon(Icons.receipt_long_outlined, color: _teal, size: 28),
      const SizedBox(height: 8),
      Text(message, textAlign: TextAlign.center,
          style: const TextStyle(color: _ink, fontSize: 12.5)),
      if (action != null) TextButton(onPressed: action,
          child: Text(_walletText('Load records', 'عرض السجل'))),
    ]),
  );
}

class _RequestWithdrawalScreen extends StatefulWidget {
  const _RequestWithdrawalScreen({
    required this.service, required this.available, required this.currency,
  });
  final PilotWalletService service;
  final WalletMoney available;
  final String currency;

  @override
  State<_RequestWithdrawalScreen> createState() => _RequestWithdrawalScreenState();
}

class _RequestWithdrawalScreenState extends State<_RequestWithdrawalScreen> {
  final TextEditingController _amount = TextEditingController();
  final TextEditingController _label = TextEditingController();
  final Map<String, TextEditingController> _destination = {};
  List<PilotWithdrawalMethod> _methods = const [];
  List<PilotPayoutAccount> _accounts = const [];
  PilotWithdrawalMethod? _method;
  int? _accountId;
  bool _saveAccount = false;
  bool _loading = false;
  bool _requesting = false;
  bool _attemptSent = false;
  bool _methodsLoaded = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _label.dispose();
    for (final item in _destination.values) { item.dispose(); }
    super.dispose();
  }

  WalletMoney? get _parsedAmount => WalletMoney.tryParse(_amount.text, positive: true);

  Future<void> _findMethods() async {
    if (_loading || _requesting) return;
    final amount = _parsedAmount;
    if (amount == null || amount.cents > widget.available.cents) {
      setState(() => _error = _walletText(
        'Enter an amount greater than zero and not above your available balance.',
        'أدخلي مبلغًا أكبر من صفر وما يتجاوز الرصيد المتاح.'));
      return;
    }
    setState(() { _loading = true; _error = null; _method = null; _methodsLoaded = false; });
    try {
      // Step 1: ask the backend which methods fit this exact amount.
      final methods = await widget.service.methods(amount: amount.apiAmount);
      if (!mounted) return;
      // Step 2: only after the method list, load saved destinations once.
      final accounts = methods.isEmpty ? <PilotPayoutAccount>[] : await widget.service.accounts();
      if (!mounted) return;
      setState(() {
        _methods = methods;
        _accounts = accounts;
        _methodsLoaded = true;
        _method = methods.isEmpty ? null : methods.first;
        _accountId = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _removeSelectedAccount() async {
    final id = _accountId;
    if (id == null || _loading || _requesting) return;
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) =>
      AlertDialog(
        title: Text(_walletText('Remove saved destination?', 'حذف وجهة السحب المحفوظة؟')),
        content: Text(_walletText('This will not cancel an existing withdrawal.',
            'هذا لا يلغي أي طلب سحب موجود.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
            child: Text(_walletText('Back', 'رجوع'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true),
            child: Text(_walletText('Remove', 'حذف'))),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() { _loading = true; _error = null; });
    try {
      await widget.service.removeAccount(id);
      if (mounted) setState(() {
        _accounts = _accounts.where((a) => a.id != id).toList();
        _accountId = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _selectMethod(PilotWithdrawalMethod? method) {
    for (final controller in _destination.values) { controller.dispose(); }
    _destination.clear();
    setState(() { _method = method; _accountId = null; _saveAccount = false; _error = null; });
  }

  Map<String, String>? _validatedDestination() {
    final method = _method;
    if (method == null) return null;
    final result = <String, String>{};
    for (final field in method.fields) {
      final value = _destination[field.key]?.text.trim() ?? '';
      final error = field.validate(value);
      if (error != null) { setState(() => _error = error); return null; }
      if (value.isNotEmpty) result[field.key] = value;
    }
    return result;
  }

  Future<void> _submit() async {
    if (_requesting || _attemptSent || _loading ||
        _method == null || !_methodsLoaded) return;
    final amount = _parsedAmount;
    if (amount == null || amount.cents > widget.available.cents) {
      setState(() => _error = _walletText('Invalid withdrawal amount.', 'مبلغ السحب غير صالح.'));
      return;
    }
    final method = _method!;
    final selected = _accounts.where((a) => a.id == _accountId &&
        a.withdrawalMethodId == method.id && a.isComplete).toList();
    int? accountId = selected.isEmpty ? null : selected.first.id;
    final destination = accountId == null ? _validatedDestination() : null;
    if (accountId == null && destination == null) return;
    if (_saveAccount && accountId == null && _label.text.trim().isEmpty) {
      setState(() => _error = _walletText('Name your saved payout account.',
          'أدخلي اسمًا لوسيلة السحب المحفوظة.'));
      return;
    }
    setState(() { _requesting = true; _error = null; });
    try {
      if (_saveAccount && accountId == null) {
        final saved = await widget.service.saveAccount(
          methodId: method.id, label: _label.text.trim(), destination: destination!);
        if (!saved.isComplete || saved.id <= 0) {
          throw const WalletServiceException('The saved account is not complete.');
        }
        accountId = saved.id;
        // Do not recreate this account if the withdrawal itself fails.
        if (mounted) setState(() {
          _accounts = [..._accounts, saved];
          _accountId = saved.id;
          _saveAccount = false;
        });
      }
      // Step 3: exactly one POST per deliberate confirmation. The backend
      // atomically reserves the money and rejects over-limit requests.
      if (mounted) setState(() => _attemptSent = true);
      final created = await widget.service.requestWithdrawal(
        amount: amount.apiAmount,
        methodId: method.id,
        accountId: accountId,
        destination: accountId == null ? destination : null,
      );
      if (!mounted) return;
      if (created.id <= 0 || created.status != 'requested') {
        setState(() => _error = _walletText(
          'Request sent, but its status needs verification. Check withdrawal history before retrying.',
          'انرسل الطلب لكن حالته غير مؤكدة. افحصي طلبات السحب قبل الإعادة.'));
        return;
      }
      Navigator.of(context).pop(true);
    } catch (error) {
      // A known 422 means the server rejected the amount/form. A timeout or
      // unknown failure could mean the POST reached Laravel: do not resend.
      final definitelyRejected = error is WalletServiceException &&
          error.statusCode == 422;
      if (mounted) setState(() {
        if (definitelyRejected) _attemptSent = false;
        _error = _attemptSent && !definitelyRejected
            ? _walletText('Payment request status is uncertain. Open withdrawal history and verify before trying again.',
                'نتيجة طلب السحب غير مؤكدة. افحصي سجل السحب قبل أي إعادة.')
            : error.toString();
      });
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final method = _method;
    final matchingAccounts = _accounts.where((a) =>
        a.withdrawalMethodId == method?.id && a.isComplete).toList();
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(backgroundColor: AppColors.bg,
        title: Text(_walletText('Request withdrawal', 'طلب سحب الرصيد'),
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
      body: ListView(padding: const EdgeInsets.all(17), children: [
        _WalletListCard(icon: Icons.account_balance_wallet_outlined,
          title: '${widget.available.apiAmount} ${widget.currency}',
          subtitle: _walletText('Available balance', 'المتاح للسحب')),
        const SizedBox(height: 16),
        _sectionLabel(_walletText('1. Amount to withdraw', '١. مبلغ السحب')),
        TextField(
          controller: _amount,
          enabled: !_requesting,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: _input(_walletText('Amount in ${widget.currency}', 'المبلغ بعملة ${widget.currency}')),
          onChanged: (_) { if (_methodsLoaded) setState(() {
            _methodsLoaded = false;
            _method = null;
            _accountId = null;
          }); },
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _loading || _requesting ? null : _findMethods,
          icon: const Icon(Icons.search_rounded),
          label: Text(_walletText('Find available withdrawal methods', 'عرض طرق السحب المناسبة')),
        ),
        if (_loading) const Padding(padding: EdgeInsets.all(12),
          child: LinearProgressIndicator()),
        if (_methodsLoaded && _methods.isEmpty) _walletError(
          _walletText('No method is available for this amount or country.',
              'ما في طريقة سحب متاحة لهالمبلغ أو البلد.')),
        if (_methodsLoaded && _methods.isNotEmpty) ...[
          const SizedBox(height: 22),
          _sectionLabel(_walletText('2. Withdrawal method', '٢. طريقة السحب')),
          DropdownButtonFormField<int>(
            value: method?.id,
            isExpanded: true,
            decoration: _input(_walletText('Choose a method', 'اختاري الطريقة')),
            items: _methods.map((m) => DropdownMenuItem<int>(
              value: m.id, child: Text(m.name, overflow: TextOverflow.ellipsis))).toList(),
            onChanged: _requesting ? null : (id) {
              final chosen = _methods.where((m) => m.id == id).toList();
              if (chosen.isNotEmpty) _selectMethod(chosen.first);
            },
          ),
          if (method != null) ...[
            const SizedBox(height: 8),
            Text('${method.description}  •  ${_walletText('Fee', 'رسوم')}: '
                '${method.estimatedFee} ${widget.currency}',
              style: const TextStyle(fontSize: 11.5, color: Colors.blueGrey)),
            const SizedBox(height: 20),
            _sectionLabel(_walletText('3. Destination details', '٣. تفاصيل الاستلام')),
            if (matchingAccounts.isNotEmpty) ...[
              DropdownButtonFormField<int>(
                value: matchingAccounts.any((a) => a.id == _accountId) ? _accountId : null,
                decoration: _input(_walletText('Saved account (optional)', 'حساب محفوظ (اختياري)')),
                items: [
                  DropdownMenuItem<int>(value: -1, child: Text(_walletText(
                      'Use new destination', 'إدخال وجهة جديدة'))),
                  ...matchingAccounts.map((a) => DropdownMenuItem<int>(
                    value: a.id, child: Text(a.label.isEmpty ? '#${a.id}' : a.label))),
                ],
                onChanged: _requesting ? null : (id) => setState(() {
                  _accountId = id == -1 ? null : id;
                  _saveAccount = false;
                }),
              ),
              if (_accountId != null) Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: _loading || _requesting ? null : _removeSelectedAccount,
                  icon: const Icon(Icons.delete_outline_rounded, size: 17),
                  label: Text(_walletText('Remove saved destination',
                      'حذف وجهة السحب المحفوظة')),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_accountId == null) ...[
              ...method.fields.map((field) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _destination.putIfAbsent(field.key,
                    () => TextEditingController()),
                  enabled: !_requesting,
                  autocorrect: false,
                  decoration: _input(field.label + (field.isRequired ? ' *' : ''),
                    hint: field.placeholder ?? field.help),
                ),
              )),
              CheckboxListTile(
                value: _saveAccount,
                activeColor: _teal,
                contentPadding: EdgeInsets.zero,
                title: Text(_walletText('Save this destination for next time',
                    'حفظ وجهة الاستلام للمرات القادمة'),
                  style: const TextStyle(fontSize: 12.5)),
                onChanged: _requesting ? null : (value) =>
                    setState(() => _saveAccount = value ?? false),
              ),
              if (_saveAccount) TextField(
                controller: _label,
                decoration: _input(_walletText('Account nickname', 'اسم الحساب المحفوظ')),
              ),
            ] else const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Icon(Icons.verified_rounded, color: _teal),
            ),
          ],
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14),
          child: _walletError(_error!)),
        const SizedBox(height: 24),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: _teal,
            padding: const EdgeInsets.symmetric(vertical: 16)),
          onPressed: _requesting || _attemptSent || !_methodsLoaded ||
              method == null ? null : _submit,
          icon: const Icon(Icons.lock_outline_rounded),
          label: Text(_requesting ? _walletText('Submitting…', 'جاري الإرسال…') :
              _walletText('Confirm withdrawal request', 'تأكيد طلب السحب')),
        ),
        const SizedBox(height: 10),
        Text(_walletText('The amount is reserved after server confirmation. Actual payout is processed by an administrator.',
            'بينحجز المبلغ بعد تأكيد السيرفر، والأدمن هو اللي بيصرفه فعليًا.'),
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11, color: Colors.blueGrey)),
      ]),
    );
  }

  Widget _sectionLabel(String label) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(label, style: const TextStyle(color: _ink,
      fontSize: 14, fontWeight: FontWeight.w900)),
  );

  InputDecoration _input(String label, {String? hint}) => InputDecoration(
    labelText: label, hintText: hint,
    filled: true, fillColor: Colors.white,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _line)),
    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _line)),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
  );
}

class _WalletListCard extends StatelessWidget {
  const _WalletListCard({required this.icon, required this.title,
    required this.subtitle, this.trailing});
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 9),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
    decoration: BoxDecoration(color: Colors.white,
      borderRadius: BorderRadius.circular(16), border: Border.all(color: _line)),
    child: Row(children: [
      Container(width: 42, height: 42,
        decoration: BoxDecoration(color: _pale, borderRadius: BorderRadius.circular(13)),
        child: Icon(icon, color: _teal, size: 20)),
      const SizedBox(width: 12),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(color: _ink, fontSize: 14,
          fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: Colors.blueGrey, fontSize: 11)),
      ])),
      if (trailing != null) trailing!,
    ]),
  );
}

Widget _walletError(String message) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(13),
  decoration: BoxDecoration(color: const Color(0xFFFFEEEE),
    borderRadius: BorderRadius.circular(13)),
  child: Row(children: [
    const Icon(Icons.error_outline, color: Color(0xFFB63E3E), size: 20),
    const SizedBox(width: 9),
    Expanded(child: Text(message, style: const TextStyle(
      fontSize: 12, color: Color(0xFF8E3131)))),
  ]),
);
