import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/network/api_client.dart';
import '../services/admin_finance_service.dart';
import '../widgets/admin_design.dart';

String _tr(String en, String ar) => AppLanguage.locale.value.languageCode == 'ar' ? ar : en;

class AdminWithdrawalMethodsScreen extends StatefulWidget {
  const AdminWithdrawalMethodsScreen({super.key});
  @override State<AdminWithdrawalMethodsScreen> createState() => _AdminWithdrawalMethodsState();
}

class _AdminWithdrawalMethodsState extends State<AdminWithdrawalMethodsScreen> {
  final _service = AdminFinanceService(ApiClient());
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = false;
  bool _activeOnly = false;
  String? _error;

  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; });
    try {
      final data = await _service.withdrawalMethods();
      if (mounted) setState(() => _rows = data);
    } catch (e) { if (mounted) setState(() => _error = e.toString()); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _open({int? id}) async {
    final changed = await Navigator.push<bool>(context,
      MaterialPageRoute(builder: (_) => _WithdrawalMethodEditor(service: _service, id: id)));
    if (mounted && changed == true) await _load();
  }

  @override Widget build(BuildContext context) {
    final visible = _activeOnly ? _rows.where((r) => r['active'] == true).toList() : _rows;
    return Scaffold(backgroundColor: AdminColors.bg,
      appBar: AppBar(backgroundColor: Colors.white, foregroundColor: AdminColors.ink,
        title: Text(_tr('Withdrawal methods', 'طرق السحب')),
        actions: [IconButton(onPressed: _loading ? null : _load,
          tooltip: _tr('Refresh', 'تحديث'), icon: const Icon(Icons.refresh))]),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _open(),
        backgroundColor: AdminColors.tealDark, foregroundColor: Colors.white,
        icon: const Icon(Icons.add), label: Text(_tr('Add method', 'طريقة جديدة'))),
      body: RefreshIndicator(onRefresh: _load, child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96), children: [
          Card(elevation: 0, color: AdminColors.tealSoft, child: Padding(
            padding: const EdgeInsets.all(14),
            child: Text(_tr('Each method can have different fields per country. Changing the field schema may invalidate saved pilot destinations.',
              'كل طريقة سحب إلها حقول مختلفة حسب البلد. تغيير الحقول قد يجعل حسابات الاستلام المحفوظة غير صالحة.'),
              style: const TextStyle(color: AdminColors.navy, height: 1.5)))),
          SwitchListTile(title: Text(_tr('Active methods only', 'الطرق المفعلة فقط')),
            value: _activeOnly, onChanged: (v) => setState(() => _activeOnly = v)),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) Text(_error!, style: const TextStyle(color: AdminColors.danger)),
          if (!_loading && visible.isEmpty) ListTile(title: Text(_tr('No configured withdrawal methods.', 'لا يوجد طرق سحب بهذا القسم.'))),
          for (final method in visible)
            Card(elevation: 0, color: Colors.white, margin: const EdgeInsets.only(bottom: 10),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15),
                side: const BorderSide(color: AdminColors.border)),
              child: ListTile(contentPadding: const EdgeInsets.all(14),
                leading: CircleAvatar(backgroundColor: AdminColors.tealSoft,
                  child: Icon(method['type'] == 'bank_transfer'
                    ? Icons.account_balance_outlined : Icons.payments_outlined,
                    color: AdminColors.tealDark)),
                title: Text('${method['name'] ?? ''}', style: const TextStyle(
                  fontWeight: FontWeight.w800, color: AdminColors.ink)),
                subtitle: Text('${method['country_name'] ?? _tr('Global', 'عالمي')}  ·  '
                  '${method['currency'] ?? _tr('Any currency', 'جميع العملات')}\n'
                  '${method['type_label'] ?? method['type']}  ·  '
                  '${method['saved_accounts'] ?? 0} ${_tr('saved accounts', 'حساب محفوظ')}'),
                trailing: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(method['active'] == true ? Icons.check_circle : Icons.pause_circle_outline,
                    color: method['active'] == true ? AdminColors.success : AdminColors.warning),
                  const Icon(Icons.chevron_right, color: AdminColors.muted, size: 16),
                ]),
                onTap: () {
                  final id = int.tryParse('${method['id']}');
                  if (id != null && id > 0) _open(id: id);
                },
              )),
        ],
      )),
    );
  }
}

class _FieldDraft {
  _FieldDraft({String key = '', String label = '', String type = 'text',
    String rules = 'required,string', String placeholder = '', String help = ''})
    : key = TextEditingController(text: key),
      label = TextEditingController(text: label),
      rules = TextEditingController(text: rules),
      placeholder = TextEditingController(text: placeholder),
      help = TextEditingController(text: help),
      type = type;

  final TextEditingController key;
  final TextEditingController label;
  final TextEditingController rules;
  final TextEditingController placeholder;
  final TextEditingController help;
  String type;

  void dispose() {
    key.dispose(); label.dispose(); rules.dispose(); placeholder.dispose(); help.dispose();
  }
}

class _WithdrawalMethodEditor extends StatefulWidget {
  const _WithdrawalMethodEditor({required this.service, this.id});
  final AdminFinanceService service;
  final int? id;
  @override State<_WithdrawalMethodEditor> createState() => _WithdrawalMethodEditorState();
}

class _WithdrawalMethodEditorState extends State<_WithdrawalMethodEditor> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  final _country = TextEditingController();
  final _currency = TextEditingController(text: 'USD');
  final _min = TextEditingController();
  final _max = TextEditingController();
  final _feeFixed = TextEditingController();
  final _feePercent = TextEditingController();
  final _days = TextEditingController();
  final _priority = TextEditingController(text: '0');
  final List<_FieldDraft> _fields = [];
  Map<String, dynamic>? _source;
  String _type = 'bank_transfer';
  bool _busy = true;
  bool _active = true;
  bool _writeUnconfirmed = false;
  String? _error;
  List<String> _types = const ['bank_transfer', 'paypal', 'cash', 'mobile_wallet'];
  Map<String, String> _countries = const {};

  @override void initState() { super.initState(); _init(); }
  @override void dispose() {
    for (final c in [_name, _description, _country, _currency, _min, _max,
      _feeFixed, _feePercent, _days, _priority]) { c.dispose(); }
    for (final f in _fields) { f.dispose(); }
    super.dispose();
  }

  Future<void> _init() async {
    try {
      // Sequential discovery avoids an extra burst during navigation.
      final typesRaw = await widget.service.withdrawalTypes();
      final countriesRaw = await widget.service.withdrawalCountries();
      if (!mounted) return;
      if (typesRaw is List) {
        final result = typesRaw.map((v) => v is Map ? '${v['value'] ?? v['type'] ?? ''}' : '$v')
            .where((s) => s.isNotEmpty).toList();
        if (result.isNotEmpty) _types = result;
      } else if (typesRaw is Map) {
        final result = typesRaw.keys.map((v) => '$v').toList();
        if (result.isNotEmpty) _types = result;
      }
      if (countriesRaw is Map) {
        _countries = {for (final e in countriesRaw.entries) e.key.toString(): e.value.toString()};
      } else if (countriesRaw is List) {
        _countries = {for (final item in countriesRaw) if (item is String) item: item};
      }
      _type = _types.first;
      if (widget.id != null) {
        final data = await widget.service.withdrawalMethod(widget.id!);
        if (!mounted) return;
        _source = data;
        _type = '${data['type'] ?? _type}';
        _name.text = '${data['name'] ?? ''}';
        _description.text = '${data['description'] ?? ''}';
        _country.text = '${data['country_code'] ?? ''}';
        _currency.text = '${data['currency'] ?? ''}';
        _min.text = '${data['min_amount'] ?? ''}';
        _max.text = '${data['max_amount'] ?? ''}';
        _feeFixed.text = '${data['estimated_fee_fixed'] ?? ''}';
        _feePercent.text = '${data['estimated_fee_percent'] ?? ''}';
        _days.text = '${data['estimated_days'] ?? ''}';
        _priority.text = '${data['priority'] ?? '0'}';
        _active = data['active'] == true;
        final schema = data['fields'];
        if (schema is Map) {
          for (final item in schema.entries) {
            final def = item.value;
            if (def is! Map) continue;
            _fields.add(_FieldDraft(key: '${item.key}', label: '${def['label'] ?? item.key}',
              type: '${def['type'] ?? 'text'}',
              rules: def['rules'] is List ? (def['rules'] as List).join(',') : '',
              placeholder: '${def['placeholder'] ?? ''}', help: '${def['help'] ?? ''}'));
          }
        }
      }
    } catch (e) { if (mounted) _error = e.toString(); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  double? _decimal(TextEditingController input, String label) {
    final text = input.text.trim();
    if (text.isEmpty) return null;
    final number = double.tryParse(text);
    if (number == null || !number.isFinite || number < 0) {
      throw FormatException('$label: ${_tr('Enter a non-negative number', 'أدخل رقمًا غير سالب')}');
    }
    return number;
  }

  Map<String, dynamic> _payload() {
    if (_name.text.trim().isEmpty || _name.text.trim().length > 160) {
      throw FormatException(_tr('Method name is required (up to 160 characters).', 'اسم الطريقة مطلوب (حتى 160 حرفًا).'));
    }
    final country = _country.text.trim().toUpperCase();
    final currency = _currency.text.trim().toUpperCase();
    if (country.isNotEmpty && !RegExp(r'^[A-Z]{2}$').hasMatch(country)) {
      throw FormatException(_tr('Country code must be 2 letters.', 'رمز البلد يجب أن يكون حرفين.'));
    }
    if (currency.isNotEmpty && !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
      throw FormatException(_tr('Currency must be a 3-letter code.', 'رمز العملة يجب أن يتكون من 3 حروف.'));
    }
    final min = _decimal(_min, 'min_amount');
    final max = _decimal(_max, 'max_amount');
    if (min != null && max != null && min > max) {
      throw FormatException(_tr('Minimum must not exceed maximum.', 'الحد الأدنى لا يجوز أن يتجاوز الأعلى.'));
    }
    final percent = _decimal(_feePercent, 'estimated_fee_percent');
    if (percent != null && percent > 1) {
      throw FormatException(_tr('Percentage is a fraction from 0 to 1.', 'نسبة العمولة تُكتب كرقم من 0 إلى 1.'));
    }
    final days = _days.text.trim().isEmpty ? null : int.tryParse(_days.text.trim());
    if (_days.text.trim().isNotEmpty && (days == null || days < 0 || days > 365)) {
      throw FormatException(_tr('Estimated days must be 0–365.', 'الأيام التقديرية من 0 إلى 365.'));
    }
    final priority = int.tryParse(_priority.text.trim());
    if (priority == null || priority < 0 || priority > 65535) {
      throw FormatException(_tr('Priority must be 0–65535.', 'الأولوية من 0 إلى 65535.'));
    }
    final schema = <String, dynamic>{};
    for (final f in _fields) {
      final key = f.key.text.trim();
      if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(key) || schema.containsKey(key)) {
        throw FormatException(_tr('Each field needs a unique lowercase key, e.g. account_holder.',
          'كل حقل يحتاج مفتاحًا فريدًا مثل account_holder.'));
      }
      if (f.label.text.trim().isEmpty || f.label.text.trim().length > 160) {
        throw FormatException(_tr('A field label is required.', 'اسم الحقل مطلوب.'));
      }
      schema[key] = {
        'label': f.label.text.trim(), 'type': f.type,
        'rules': f.rules.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
        if (f.placeholder.text.trim().isNotEmpty) 'placeholder': f.placeholder.text.trim(),
        if (f.help.text.trim().isNotEmpty) 'help': f.help.text.trim(),
      };
    }
    return {
      if (widget.id == null) 'type': _type,
      'name': _name.text.trim(), 'description': _description.text.trim(),
      'country_code': country.isEmpty ? null : country,
      'currency': currency.isEmpty ? null : currency,
      'fields': schema,
      'min_amount': min, 'max_amount': max,
      'estimated_fee_fixed': _decimal(_feeFixed, 'estimated_fee_fixed'),
      'estimated_fee_percent': percent,
      'estimated_days': days, 'priority': priority, 'active': _active,
    };
  }

  Future<bool> _ask(String title, String content) async =>
    await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      title: Text(title), content: Text(content), actions: [
        TextButton(onPressed: () => Navigator.pop(dialog, false), child: Text(_tr('Back','رجوع'))),
        FilledButton(onPressed: () => Navigator.pop(dialog, true), child: Text(_tr('Confirm','تأكيد'))),
      ],
    )) ?? false;

  Future<void> _save() async {
    if (_busy || _writeUnconfirmed) return;
    Map<String, dynamic> payload;
    try { payload = _payload(); }
    catch (e) { setState(() => _error = e.toString()); return; }

    final existingFields = _source?['fields'];
    final oldSchema = existingFields is Map ? jsonEncode(existingFields) : null;
    final changesSchema = oldSchema != null && oldSchema != jsonEncode(payload['fields']);
    final count = int.tryParse('${_source?['saved_accounts'] ?? 0}') ?? 0;
    final description = changesSchema && count > 0
        ? _tr('Changing the schema can invalidate $count saved payout destinations. Pilots may need to enter them again.',
          'تغيير الحقول قد يلغي صلاحية $count من حسابات الاستلام المحفوظة. قد يحتاج الطيارون لإدخالها مرة ثانية.')
        : _tr('Save this method with these country, currency and validation settings?',
          'هل تريد حفظ هذه الطريقة بإعدادات الدولة والعملة والتحقق الحالية؟');
    if (!await _ask(_tr('Confirm method settings', 'تأكيد إعدادات الطريقة'), description) || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      if (widget.id == null) { await widget.service.createWithdrawalMethod(payload); }
      else { await widget.service.updateWithdrawalMethod(widget.id!, payload); }
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) setState(() {
      _error = '${e.toString()} ${_tr('Re-open this page before another write.', 'أعد فتح الصفحة قبل إعادة أي طلب كتابة.')}';
      _writeUnconfirmed = true;
    }); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _deactivate() async {
    if (_busy || widget.id == null) return;
    if (!await _ask(_tr('Deactivate method', 'تعطيل طريقة السحب'),
      _tr('Existing history is kept. The method cannot be deleted.',
        'سيبقى السجل محفوظًا. لا يمكن حذف الطريقة نهائيًا.')) || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try { await widget.service.deactivateWithdrawalMethod(widget.id!);
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) setState(() {
      _error = '${e.toString()} ${_tr('Re-open this page before retrying.', 'أعد فتح الصفحة قبل المحاولة من جديد.')}';
      _writeUnconfirmed = true;
    }); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Widget _input(TextEditingController controller, String label,
      {TextInputType? keyboard, int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(controller: controller, maxLines: lines, keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, filled: true, fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)))),
  );

  @override Widget build(BuildContext context) => Scaffold(
    backgroundColor: AdminColors.bg,
    appBar: AppBar(backgroundColor: Colors.white, foregroundColor: AdminColors.ink,
      title: Text(widget.id == null ? _tr('New withdrawal method', 'طريقة سحب جديدة')
        : _tr('Edit withdrawal method', 'تعديل طريقة السحب'))),
    body: _busy && _source == null && widget.id != null
        ? const Center(child: CircularProgressIndicator())
        : ListView(padding: const EdgeInsets.all(16), children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 12),
            child: Text(_error!, style: const TextStyle(color: AdminColors.danger))),
          Text(_tr('General settings', 'الإعدادات العامة'),
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: AdminColors.ink)),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(initialValue: _types.contains(_type) ? _type : null,
            items: [for (final type in _types) DropdownMenuItem(value: type, child: Text(type))],
            onChanged: widget.id != null || _busy ? null : (v) => setState(() => _type = v ?? _type),
            decoration: InputDecoration(labelText: _tr('Type', 'النوع'),
              border: const OutlineInputBorder())),
          const SizedBox(height: 12),
          _input(_name, _tr('Method name', 'اسم الطريقة')),
          _input(_description, _tr('Description', 'الوصف'), lines: 2),
          _input(_country, _tr('Country ISO 2 (blank = global)', 'رمز البلد (فارغ = عالمي)')),
          if (_countries.isNotEmpty) Text(_tr('Available examples: ', 'أمثلة دول متاحة: ') +
            _countries.entries.take(5).map((e) => '${e.key} ${e.value}').join(' · '),
            style: const TextStyle(color: AdminColors.muted, fontSize: 11)),
          _input(_currency, _tr('Currency ISO 3 (blank = any)', 'رمز العملة (فارغ = جميع العملات)')),
          Row(children: [
            Expanded(child: _input(_min, _tr('Minimum', 'الحد الأدنى'),
              keyboard: const TextInputType.numberWithOptions(decimal: true))),
            const SizedBox(width: 10),
            Expanded(child: _input(_max, _tr('Maximum', 'الحد الأعلى'),
              keyboard: const TextInputType.numberWithOptions(decimal: true))),
          ]),
          Row(children: [
            Expanded(child: _input(_feeFixed, _tr('Fixed fee', 'رسوم ثابتة'),
              keyboard: const TextInputType.numberWithOptions(decimal: true))),
            const SizedBox(width: 10),
            Expanded(child: _input(_feePercent, _tr('Fee rate (0–1)', 'نسبة الرسوم (0–1)'),
              keyboard: const TextInputType.numberWithOptions(decimal: true))),
          ]),
          Row(children: [
            Expanded(child: _input(_days, _tr('Estimated days', 'الأيام المتوقعة'),
              keyboard: TextInputType.number)),
            const SizedBox(width: 10),
            Expanded(child: _input(_priority, _tr('Priority', 'الأولوية'),
              keyboard: TextInputType.number)),
          ]),
          SwitchListTile(title: Text(_tr('Active', 'مفعلة')), value: _active,
            onChanged: _busy ? null : (v) => setState(() => _active = v)),
          const Divider(height: 28),
          Row(children: [
            Expanded(child: Text(_tr('Destination fields', 'حقول حساب الاستلام'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: AdminColors.ink))),
            TextButton.icon(onPressed: _busy ? null : () => setState(() => _fields.add(_FieldDraft())),
              icon: const Icon(Icons.add), label: Text(_tr('Add field', 'إضافة حقل'))),
          ]),
          const SizedBox(height: 7),
          for (var i = 0; i < _fields.length; i++) Card(
            key: ObjectKey(_fields[i]), elevation: 0, color: Colors.white,
            child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
              Row(children: [
                Expanded(child: Text('${_tr('Field', 'حقل')} ${i + 1}',
                  style: const TextStyle(fontWeight: FontWeight.bold))),
                IconButton(tooltip: _tr('Remove field', 'حذف الحقل'), icon: const Icon(Icons.delete_outline),
                  onPressed: _busy ? null : () {
                    final old = _fields.removeAt(i);
                    setState(() {});
                    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
                  }),
              ]),
              _input(_fields[i].key, _tr('Key, e.g. iban', 'المفتاح مثل iban')),
              _input(_fields[i].label, _tr('Visible label', 'عنوان الحقل الظاهر')),
              DropdownButtonFormField<String>(initialValue: ['text', 'email', 'tel', 'number'].contains(_fields[i].type)
                  ? _fields[i].type : 'text',
                items: [for (final type in ['text', 'email', 'tel', 'number'])
                  DropdownMenuItem(value: type, child: Text(type))],
                onChanged: _busy ? null : (v) => setState(() => _fields[i].type = v ?? 'text'),
                decoration: InputDecoration(labelText: _tr('Input type', 'نوع الإدخال'))),
              const SizedBox(height: 10),
              _input(_fields[i].rules, _tr('Validation rules (comma-separated)', 'قواعد التحقق مفصولة بفاصلة')),
              _input(_fields[i].placeholder, _tr('Placeholder', 'مثال داخل الحقل')),
              _input(_fields[i].help, _tr('Help text', 'النص المساعد')),
            ]))),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _busy || _writeUnconfirmed ? null : _save, icon: const Icon(Icons.save_outlined),
            style: FilledButton.styleFrom(backgroundColor: AdminColors.tealDark,
              padding: const EdgeInsets.symmetric(vertical: 15)),
            label: Text(_tr('Review and save', 'مراجعة وحفظ'))),
          if (widget.id != null && _active) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _busy || _writeUnconfirmed ? null : _deactivate,
              icon: const Icon(Icons.block_outlined),
              label: Text(_tr('Deactivate (not delete)', 'تعطيل الطريقة (ليس حذفًا)'))),
          ],
          const SizedBox(height: 40),
        ]),
  );
}
