import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/network/api_client.dart';
import '../services/admin_finance_service.dart';
import '../widgets/admin_design.dart';

String _label(String en, String ar) =>
    AppLanguage.locale.value.languageCode == 'ar' ? ar : en;

Widget _input(TextEditingController controller, String label,
    {bool secret = false, TextInputType? keyboard, int lines = 1}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: TextField(controller: controller, obscureText: secret,
    maxLines: secret ? 1 : lines, keyboardType: keyboard,
    decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(),
      isDense: true)),
);

Future<bool> _confirmFinancialChange(BuildContext context,
    String title, String description) async => await showDialog<bool>(
  context: context,
  builder: (ctx) => AlertDialog(title: Text(title), content: Text(description), actions: [
    TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm')),
  ]),
) ?? false;

class AdminFinanceConfigurationScreen extends StatefulWidget {
  const AdminFinanceConfigurationScreen({super.key});

  @override
  State<AdminFinanceConfigurationScreen> createState() =>
      _AdminFinanceConfigurationScreenState();
}

class _AdminFinanceConfigurationScreenState extends State<AdminFinanceConfigurationScreen> {
  final _service = AdminFinanceService(ApiClient());
  List<Map<String, dynamic>>? _providers;
  List<Map<String, dynamic>>? _policies;
  bool _busy = false;
  String? _error;

  Future<void> _load(bool providers) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      if (providers) {
        final value = await _service.paymentProviders();
        if (mounted) setState(() => _providers = value);
      } else {
        final value = await _service.feePolicies();
        if (mounted) setState(() => _policies = value);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _newProvider() async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => _ProviderEditor(service: _service)));
    if (mounted && changed == true) await _load(true);
  }

  Future<void> _newPolicy() async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => _FeePolicyEditor(service: _service)));
    if (mounted && changed == true) await _load(false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AdminColors.bg,
    appBar: AppBar(backgroundColor: Colors.white, foregroundColor: AdminColors.ink,
      title: Text(_label('Providers & fees', 'مزوّدو الدفع والرسوم'))),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      Card(color: AdminColors.tealSoft, elevation: 0, child: Padding(
        padding: const EdgeInsets.all(15), child: Text(_label(
          'Provider credentials are write-only. New fee policies start inactive. '
          'Any uncertain POST result requires a server refresh before another action.',
          'بيانات دخول المزوّد للكتابة فقط ولا تُعرض مجددًا. السياسات الجديدة غير مفعّلة. '
          'إذا انقطع رد طلب حفظ، حدّث البيانات من السيرفر قبل محاولة جديدة.'),
          style: const TextStyle(height: 1.5, color: AdminColors.navy)))),
      if (_busy) const LinearProgressIndicator(),
      if (_error != null) Text(_error!,
        style: const TextStyle(color: AdminColors.danger)),
      const SizedBox(height: 16),
      Row(children: [
        Expanded(child: Text(_label('Payment providers', 'مزوّدو الدفع'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        IconButton(tooltip: _label('Refresh providers','تحديث المزوّدين'),
          onPressed: _busy ? null : () => _load(true),
          icon: const Icon(Icons.refresh)),
        IconButton(tooltip: _label('Add provider','مزوّد جديد'),
          onPressed: _busy ? null : _newProvider, icon: const Icon(Icons.add_circle_outline)),
      ]),
      if (_providers == null)
        ListTile(title: Text(_label('Load providers on demand', 'اعرض المزوّدين عند الحاجة')),
          trailing: const Icon(Icons.arrow_forward_ios, size: 16),
          onTap: _busy ? null : () => _load(true)),
      if (_providers != null && _providers!.isEmpty)
        ListTile(title: Text(_label('No providers configured', 'لا يوجد مزوّد مهيأ'))),
      for (final row in _providers ?? const <Map<String, dynamic>>[])
        Card(color: Colors.white, elevation: 0, child: ListTile(
          title: Text('${row['provider_key'] ?? '—'} · ${row['capability'] ?? '—'}'),
          subtitle: Text('${row['environment'] ?? '—'} · ${row['active'] == true ? 'active' : 'inactive'}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final id = int.tryParse('${row['id']}');
            if (id == null || id <= 0) return;
            await Navigator.push<void>(context, MaterialPageRoute(
              builder: (_) => _ProviderDetails(service: _service, id: id)));
            if (mounted) await _load(true);
          },
        )),
      const SizedBox(height: 23),
      Row(children: [
        Expanded(child: Text(_label('Fee policies', 'سياسات الرسوم'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800))),
        IconButton(tooltip: _label('Refresh policies','تحديث السياسات'),
          onPressed: _busy ? null : () => _load(false), icon: const Icon(Icons.refresh)),
        IconButton(tooltip: _label('Create policy','سياسة جديدة'),
          onPressed: _busy ? null : _newPolicy, icon: const Icon(Icons.add_circle_outline)),
      ]),
      if (_policies == null)
        ListTile(title: Text(_label('Load fee policies on demand', 'اعرض السياسات عند الحاجة')),
          trailing: const Icon(Icons.arrow_forward_ios, size: 16),
          onTap: _busy ? null : () => _load(false)),
      if (_policies != null && _policies!.isEmpty)
        ListTile(title: Text(_label('No fee policies configured', 'لا توجد سياسات رسوم'))),
      for (final row in _policies ?? const <Map<String, dynamic>>[])
        Card(color: Colors.white, elevation: 0, child: ListTile(
          title: Text('${row['name'] ?? '—'}'),
          subtitle: Text('${row['scope_key'] ?? '—'} · '
            '${row['active'] == true ? 'active' : 'inactive'}'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () async {
            final id = int.tryParse('${row['id']}');
            if (id == null || id <= 0) return;
            await Navigator.push<void>(context, MaterialPageRoute(
              builder: (_) => _FeePolicyDetails(service: _service, id: id)));
            if (mounted) await _load(false);
          },
        )),
    ]),
  );
}

class _ProviderEditor extends StatefulWidget {
  const _ProviderEditor({required this.service});
  final AdminFinanceService service;
  @override State<_ProviderEditor> createState() => _ProviderEditorState();
}

class _ProviderEditorState extends State<_ProviderEditor> {
  final _key = TextEditingController();
  final _priority = TextEditingController(text: '0');
  final _settingsJson = TextEditingController();
  final _credentialsJson = TextEditingController();
  final _country = TextEditingController();
  final _currency = TextEditingController();
  final _min = TextEditingController();
  final _max = TextEditingController();
  String _capability = 'checkout';
  String _environment = 'sandbox';
  bool _active = false;
  bool _saving = false;
  String? _error;
  static const _capabilities = ['collect','authorize_capture','refund','bill',
    'checkout','payout','webhook','reconcile'];

  @override void dispose() {
    for (final c in [_key,_priority,_settingsJson,_credentialsJson,
      _country,_currency,_min,_max]) { c.dispose(); }
    super.dispose();
  }

  Object? _parseJson(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    final parsed = jsonDecode(text);
    if (parsed is! Map && parsed is! List) {
      throw const FormatException('Settings and credentials must be JSON objects or arrays.');
    }
    return parsed;
  }

  Future<void> _save() async {
    if (_saving) return;
    try {
      final key = _key.text.trim();
      if (!RegExp(r'^[a-z0-9_]{1,64}$').hasMatch(key)) {
        throw const FormatException('Provider key: lowercase letters, numbers, underscore (max 64).');
      }
      final priority = int.tryParse(_priority.text.trim());
      if (priority == null || priority < 0 || priority > 65535) {
        throw const FormatException('Priority must be between 0 and 65535.');
      }
      final payload = <String, dynamic>{
        'provider_key': key, 'capability': _capability,
        'environment': _environment, 'priority': priority,
        'active': _active,
      };
      final settings = _parseJson(_settingsJson);
      final credentials = _parseJson(_credentialsJson);
      if (settings != null) payload['settings'] = settings;
      if (credentials != null) payload['credentials'] = credentials;
      if (_currency.text.trim().isNotEmpty) {
        final currency = _currency.text.trim().toUpperCase();
        if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
          throw const FormatException('Market currency must be 3 letters.');
        }
        final country = _country.text.trim().toUpperCase();
        if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
          throw const FormatException('Market country must be 2 letters.');
        }
        final market = <String, dynamic>{'currency': currency,
          'active': _active, 'priority': priority};
        if (country.isNotEmpty) market['country_code'] = country;
        for (final entry in {'min_amount': _min.text, 'max_amount': _max.text}.entries) {
          if (entry.value.trim().isEmpty) continue;
          final number = double.tryParse(entry.value.trim());
          if (number == null || !number.isFinite || number < 0) {
            throw FormatException('${entry.key} must be a positive amount.');
          }
          market[entry.key] = number;
        }
        if (market['min_amount'] != null && market['max_amount'] != null &&
            (market['min_amount'] as double) > (market['max_amount'] as double)) {
          throw const FormatException('Minimum amount exceeds maximum.');
        }
        payload['market'] = market;
      }
      if (!mounted) return;
      if (!await _confirmFinancialChange(context, 'Create provider configuration?',
        'This creates a server-side configuration. Secrets will not be displayed again.')) return;
      if (!mounted) return;
      setState(() { _saving = true; _error = null; });
      await widget.service.createPaymentProvider(payload);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      // Never interpolate the user's entered secret JSON in visible errors.
      if (mounted) setState(() => _error = e is FormatException
        ? e.message : 'Provider operation could not be confirmed. Refresh the list before retrying.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_label('New provider', 'مزوّد دفع جديد'))),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Credentials are write-only. Use a trusted admin device. '
        'Create a sandbox configuration first.', style: TextStyle(color: AdminColors.muted)),
      const SizedBox(height: 16),
      _input(_key, 'Provider key (e.g. stripe)'),
      DropdownButtonFormField<String>(initialValue: _capability,
        decoration: const InputDecoration(labelText: 'Capability', border: OutlineInputBorder()),
        items: [for (final c in _capabilities) DropdownMenuItem(value: c, child: Text(c))],
        onChanged: _saving ? null : (v) => setState(() => _capability = v ?? _capability)),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(initialValue: _environment,
        decoration: const InputDecoration(labelText: 'Environment', border: OutlineInputBorder()),
        items: const [DropdownMenuItem(value: 'sandbox', child: Text('Sandbox')),
          DropdownMenuItem(value: 'production', child: Text('Production'))],
        onChanged: _saving ? null : (v) => setState(() => _environment = v ?? _environment)),
      const SizedBox(height: 12), _input(_priority, 'Priority', keyboard: TextInputType.number),
      SwitchListTile(value: _active, title: const Text('Active'),
        subtitle: const Text('Leave off until configuration is verified'),
        onChanged: _saving ? null : (v) => setState(() => _active = v)),
      _input(_settingsJson, 'Settings JSON (optional)', lines: 3),
      _input(_credentialsJson, 'Credentials JSON (write-only)', secret: true),
      const Divider(), const Text('Optional market',
        style: TextStyle(fontWeight: FontWeight.w800)),
      _input(_country, 'Country code (e.g. US)'),
      _input(_currency, 'Currency (e.g. USD)'),
      _input(_min, 'Minimum amount', keyboard: TextInputType.number),
      _input(_max, 'Maximum amount', keyboard: TextInputType.number),
      if (_error != null) Text(_error!, style: const TextStyle(color: AdminColors.danger)),
      FilledButton(onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Create configuration')),
    ]),
  );
}

class _ProviderDetails extends StatefulWidget {
  const _ProviderDetails({required this.service, required this.id});
  final AdminFinanceService service;
  final int id;
  @override State<_ProviderDetails> createState() => _ProviderDetailsState();
}

class _ProviderDetailsState extends State<_ProviderDetails> {
  Map<String, dynamic>? _value;
  bool _busy = false;
  String? _error;
  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final value = await widget.service.paymentProvider(widget.id);
      if (mounted) setState(() => _value = value);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _deactivate() async {
    if (_busy || _value?['active'] != true) return;
    if (!await _confirmFinancialChange(context, 'Deactivate provider?',
      'This can stop new payments. Confirm only after checking dependent services.')) return;
    if (!mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.service.deactivatePaymentProvider(widget.id);
      if (!mounted) return;
      // No second financial POST, only read the authoritative current state.
      final fresh = await widget.service.paymentProvider(widget.id);
      if (mounted) setState(() => _value = fresh);
    } catch (_) {
      if (mounted) setState(() { _value = null;
        _error = 'Result not confirmed. Reload server state before any other change.'; });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override Widget build(BuildContext context) {
    final value = _value;
    return Scaffold(appBar: AppBar(title: const Text('Provider details'),
      actions: [IconButton(onPressed: _busy ? null : _load,
        icon: const Icon(Icons.refresh))]),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: const TextStyle(color: AdminColors.danger)),
        if (value != null) ...[
          ListTile(title: Text('${value['provider_key']} · ${value['capability']}'),
            subtitle: Text('${value['environment']} · ${value['active'] == true ? 'active' : 'inactive'}')),
          ListTile(title: const Text('Credential keys (never values)'),
            subtitle: Text('${value['credential_keys'] ?? []}')),
          ListTile(title: const Text('Supported capabilities'),
            subtitle: Text('${value['supported_capabilities'] ?? []}')),
          ListTile(title: const Text('Market routing'), subtitle: Text('${value['markets'] ?? []}')),
          if (value['active'] == true)
            FilledButton(onPressed: _busy ? null : _deactivate,
              child: const Text('Deactivate configuration')),
        ],
      ]));
  }
}

class _FeePolicyEditor extends StatefulWidget {
  const _FeePolicyEditor({required this.service, this.policyId, this.initialVersion});
  final AdminFinanceService service;
  final int? policyId;
  final Map<String, dynamic>? initialVersion;
  @override State<_FeePolicyEditor> createState() => _FeePolicyEditorState();
}

class _FeePolicyEditorState extends State<_FeePolicyEditor> {
  late final Map<String, TextEditingController> _fields;
  bool _busy = false;
  String? _error;
  bool get _version => widget.policyId != null;
  static const _metadata = ['name','description','provider_key','payment_method',
    'country_code','currency','subscription_plan_id'];
  static const _financial = ['base_rate','recovery_rate','fixed_amount',
    'min_fee','max_fee','amount_currency','effective_from','effective_until','change_reason'];

  @override void initState() {
    super.initState();
    final source = widget.initialVersion ?? const <String, dynamic>{};
    _fields = {for (final name in [..._metadata, ..._financial])
      name: TextEditingController(text: source[name]?.toString() ?? '')};
  }

  @override void dispose() {
    for (final c in _fields.values) { c.dispose(); }
    super.dispose();
  }

  Map<String, dynamic> _payload() {
    final payload = <String, dynamic>{};
    for (final name in _version ? _financial : [..._metadata, ..._financial]) {
      final value = _fields[name]!.text.trim();
      if (value.isEmpty) continue;
      if (const ['base_rate','recovery_rate','fixed_amount','min_fee','max_fee'].contains(name)) {
        final number = double.tryParse(value);
        if (number == null || !number.isFinite || number < 0 ||
            ((name == 'base_rate' || name == 'recovery_rate') && number > 1)) {
          throw FormatException('$name is invalid (rates must be between 0 and 1).');
        }
        payload[name] = number;
      } else if (name == 'subscription_plan_id') {
        final id = int.tryParse(value);
        if (id == null || id <= 0) throw const FormatException('Invalid subscription plan ID.');
        payload[name] = id;
      } else if (name == 'effective_from' || name == 'effective_until') {
        final date = DateTime.tryParse(value);
        if (date == null) throw FormatException('$name must be an ISO date-time.');
        payload[name] = date.toUtc().toIso8601String();
      } else {
        payload[name] = value;
      }
    }
    if (!_version && (payload['name']?.toString().trim().isEmpty != false ||
        (payload['name'] as String).length > 160)) {
      throw const FormatException('A policy name of at most 160 characters is required.');
    }
    final minFee = payload['min_fee'];
    final maxFee = payload['max_fee'];
    if (minFee is num && maxFee is num && minFee > maxFee) {
      throw const FormatException('Minimum fee exceeds maximum fee.');
    }
    for (final key in ['currency', 'amount_currency']) {
      final code = payload[key]?.toString();
      if (code != null && !RegExp(r'^[A-Za-z]{3}$').hasMatch(code)) {
        throw FormatException('$key must be a 3-letter currency.');
      }
      if (code != null) payload[key] = code.toUpperCase();
    }
    final cc = payload['country_code']?.toString();
    if (cc != null && !RegExp(r'^[A-Za-z]{2}$').hasMatch(cc)) {
      throw const FormatException('Country code must be 2 letters.');
    }
    if (cc != null) payload['country_code'] = cc.toUpperCase();
    final reason = payload['change_reason']?.toString();
    if (reason != null && reason.length > 2000) {
      throw const FormatException('Change reason exceeds 2000 characters.');
    }
    return payload;
  }

  Future<void> _save() async {
    if (_busy) return;
    try {
      final payload = _payload();
      if (!await _confirmFinancialChange(context,
        _version ? 'Record new policy version?' : 'Create inactive policy?',
        'A new version affects future pricing only when the policy is active. '
        'Confirm the rates as decimal fractions (0.02 = 2%).')) return;
      if (!mounted) return;
      setState(() { _busy = true; _error = null; });
      if (_version) {
        await widget.service.createFeePolicyVersion(widget.policyId!, payload);
      } else {
        await widget.service.createFeePolicy(payload);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e is FormatException ? e.message
        : 'Result is not confirmed. Refresh policy details before trying again.');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(_version ? 'New fee policy version' : 'Create fee policy')),
    body: ListView(padding: const EdgeInsets.all(18), children: [
      const Text('Rate format: 0.05 means 5%. Policies start inactive. '
        'Amounts and effective dates are validated by the backend.',
        style: TextStyle(color: AdminColors.muted)),
      const SizedBox(height: 16),
      for (final name in _version ? _financial : [..._metadata, ..._financial])
        _input(_fields[name]!, name.replaceAll('_', ' '),
          keyboard: const ['base_rate','recovery_rate','fixed_amount','min_fee',
            'max_fee','subscription_plan_id'].contains(name)
              ? const TextInputType.numberWithOptions(decimal: true) : null,
          lines: name == 'description' || name == 'change_reason' ? 3 : 1),
      if (_error != null) Text(_error!, style: const TextStyle(color: AdminColors.danger)),
      FilledButton(onPressed: _busy ? null : _save,
        child: Text(_busy ? 'Saving…' : (_version ? 'Record new version' : 'Create inactive policy'))),
    ]),
  );
}

class _FeePolicyDetails extends StatefulWidget {
  const _FeePolicyDetails({required this.service, required this.id});
  final AdminFinanceService service;
  final int id;
  @override State<_FeePolicyDetails> createState() => _FeePolicyDetailsState();
}

class _FeePolicyDetailsState extends State<_FeePolicyDetails> {
  Map<String, dynamic>? _policy;
  bool _busy = false;
  String? _error;
  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      final value = await widget.service.feePolicy(widget.id);
      if (mounted) setState(() => _policy = value);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _newVersion() async {
    final row = _policy;
    if (row == null || _busy) return;
    final initial = row['current_version'] is Map
        ? Map<String, dynamic>.from(row['current_version'] as Map) : null;
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(
      builder: (_) => _FeePolicyEditor(service: widget.service,
        policyId: widget.id, initialVersion: initial)));
    if (mounted && changed == true) await _load();
  }

  Future<void> _toggle() async {
    final row = _policy;
    if (_busy || row == null) return;
    final desired = row['active'] != true;
    final reason = TextEditingController();
    String? text;
    try {
      text = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(
        title: Text(desired ? 'Activate fee policy' : 'Deactivate fee policy'),
        content: TextField(controller: reason, maxLength: 2000,
          decoration: const InputDecoration(labelText: 'Reason (required)')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(ctx, reason.text.trim()),
            child: const Text('Confirm')),
        ],
      ));
    } finally { reason.dispose(); }
    if (text == null || text.isEmpty || !mounted) return;
    if (!await _confirmFinancialChange(context, 'Apply policy status?',
      'This may change the amounts shown in future quotes.')) return;
    if (!mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.service.setFeePolicyActive(widget.id, active: desired, reason: text);
      final fresh = await widget.service.feePolicy(widget.id);
      if (mounted) setState(() => _policy = fresh);
    } catch (_) {
      if (mounted) setState(() { _policy = null;
        _error = 'Unconfirmed operation. Reload the policy before any other action.'; });
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override Widget build(BuildContext context) {
    final row = _policy;
    final versions = row?['versions'];
    return Scaffold(appBar: AppBar(title: const Text('Fee policy details'),
      actions: [IconButton(onPressed: _busy ? null : _load,
        icon: const Icon(Icons.refresh))]),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: const TextStyle(color: AdminColors.danger)),
        if (row != null) ...[
          ListTile(title: Text('${row['name']}'),
            subtitle: Text('${row['scope_key']} · '
              '${row['active'] == true ? 'active' : 'inactive'}')),
          const Divider(),
          FilledButton.icon(onPressed: _busy ? null : _newVersion,
            icon: const Icon(Icons.history), label: const Text('Record new version')),
          OutlinedButton.icon(onPressed: _busy ? null : _toggle,
            icon: Icon(row['active'] == true ? Icons.pause_circle : Icons.check_circle),
            label: Text(row['active'] == true ? 'Deactivate policy' : 'Activate policy')),
          const SizedBox(height: 14),
          const Text('Version history', style: TextStyle(fontWeight: FontWeight.w800)),
          if (versions is List)
            for (final item in versions.whereType<Map>())
              ListTile(title: Text('Version ${item['version'] ?? '—'}'),
                subtitle: Text('Base: ${item['base_rate'] ?? '—'} · '
                  'Recovery: ${item['recovery_rate'] ?? '—'}\n'
                  'Fixed: ${item['fixed_amount'] ?? '—'} · '
                  '${item['change_reason'] ?? ''}')),
        ],
      ]));
  }
}
