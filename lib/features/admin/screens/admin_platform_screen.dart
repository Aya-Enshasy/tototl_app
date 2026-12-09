import 'package:flutter/material.dart';

import '../../../core/localization/app_language.dart';
import '../services/admin_platform_service.dart';
import '../widgets/admin_design.dart';

String _tr(String en, String ar) => AppLanguage.bilingual(en, ar);

/// An on-demand administrative view. Fetches only the selected tab; never
/// blocks the normal admin dashboard or other roles with extra API calls.
class AdminPlatformScreen extends StatefulWidget {
  const AdminPlatformScreen({super.key});
  @override
  State<AdminPlatformScreen> createState() => _AdminPlatformScreenState();
}

class _AdminPlatformScreenState extends State<AdminPlatformScreen> {
  final AdminPlatformService _service = AdminPlatformService();
  int _tab = 0;
  int _page = 1;
  bool _busy = false;
  Object? _data;
  String? _error;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload({int? nextPage}) async {
    if (_busy) return;
    final page = nextPage ?? _page;
    setState(() { _busy = true; _error = null; if (nextPage != null) _data = null; });
    try {
      final Object answer = switch (_tab) {
        0 => await _service.statistics(),
        1 => await _service.jobPostings(page),
        2 => await _service.applications(page),
        3 => await _service.reviews(page),
        _ => await _service.plans(),
      };
      if (!mounted) return;
      setState(() { _data = answer; _page = page; });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _changeTab(int tab) {
    if (tab == _tab) return;
    setState(() { _tab = tab; _page = 1; _data = null; _error = null; });
    _reload();
  }

  Future<bool> _confirm(String title, String description) async =>
      await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: Text(_tr('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(dialog, true),
            child: Text(_tr('Confirm', 'تأكيد'))),
        ],
      )) ?? false;

  Future<void> _moderate(Map<String, dynamic> review, bool hide) async {
    if (_busy) return;
    final id = int.tryParse(review['id']?.toString() ?? '');
    if (id == null || id <= 0) return;
    final action = hide ? _tr('Hide review', 'إخفاء التقييم')
        : _tr('Restore review', 'استعادة التقييم');
    if (!await _confirm(action,
        '${_tr('Review', 'التقييم')} #$id\n${_tr('This changes the public rating.', 'هذا يؤثر على التقييم الظاهر للجمهور.')}')) return;
    if (!mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _service.moderateReview(id, hide: hide);
      if (!mounted) return;
      setState(() { _busy = false; _data = null; });
      await _reload(); // Authoritative status, never assume mutation succeeded.
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _data = null; // status ambiguous after timeout, require refresh
        _error = e.toString();
      });
    }
  }

  Future<void> _editPlan(Map<String, dynamic>? plan) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => AdminPlanEditor(service: _service, original: plan),
    ));
    if (!mounted) return;
    if (done == true) {
      setState(() => _data = null);
      await _reload();
    }
  }

  Future<void> _syncPlan(Map<String, dynamic> plan) async {
    if (_busy) return;
    final id = int.tryParse(plan['id']?.toString() ?? '') ?? 0;
    if (id <= 0) return;
    if (!await _confirm(_tr('Publish plan at provider', 'مزامنة الخطة مع مزود الدفع'),
        '${plan['name'] ?? '#$id'}\n${_tr('This can change the billing provider reference. Existing subscribers keep their previous price.', 'قد تتغير مرجعية السعر لدى مزود الدفع. المشتركون الحاليون يحتفظون بسعرهم السابق.')}')) return;
    if (!mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _service.syncPlan(id);
      if (!mounted) return;
      setState(() { _busy = false; _data = null; });
      await _reload();
    } catch (e) {
      if (mounted) setState(() { _busy = false; _data = null; _error = e.toString(); });
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = [
      _tr('Overview', 'نظرة عامة'),
      _tr('Job postings', 'الوظائف'),
      _tr('Applications', 'الطلبات'),
      _tr('Reviews', 'التقييمات'),
      _tr('Plans', 'الخطط'),
    ];
    return Scaffold(
      backgroundColor: AdminColors.bg,
      appBar: AppBar(
        title: Text(_tr('Platform administration', 'إدارة المنصة')),
        backgroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: _tr('Refresh', 'تحديث'),
            onPressed: _busy ? null : () => _reload(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(children: [
        SizedBox(height: 55, child: ListView(scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8), children: [
            for (var index = 0; index < names.length; index++)
              Padding(padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
                child: ChoiceChip(label: Text(names[index]), selected: index == _tab,
                  onSelected: (_) => _changeTab(index))),
          ])),
        if (_busy) const LinearProgressIndicator(minHeight: 2),
        if (_error != null)
          Padding(padding: const EdgeInsets.all(12), child: Material(
            color: AdminColors.dangerSoft, borderRadius: BorderRadius.circular(12),
            child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [
              Text(_tr('Unable to finish this operation.', 'تعذر إكمال العملية.'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 4), Text(_error!),
              TextButton(onPressed: _busy ? null : () => _reload(),
                child: Text(_tr('Refresh server status', 'تحديث حالة السيرفر'))),
            ])))),
        Expanded(child: _data == null
            ? Center(child: _busy ? const CircularProgressIndicator()
                : Text(_tr('No server data loaded.', 'لم تُحمّل بيانات من السيرفر.')))
            : RefreshIndicator(onRefresh: () => _reload(),
              child: _tab == 0 ? _statistics(_data as Map<String, dynamic>)
                : _tab == 4 ? _plans(_data as List<Map<String, dynamic>>)
                : _records(_data as AdminPlatformPage))),
      ]),
    );
  }

  Widget _statistics(Map<String, dynamic> data) {
    const sections = [
      ('users', 'Users', 'المستخدمون'),
      ('job_postings', 'Job postings', 'الوظائف'),
      ('applications', 'Applications', 'طلبات التقديم'),
      ('contracts', 'Contracts', 'العقود'),
      ('payments', 'Payments', 'المدفوعات'),
      ('subscriptions', 'Subscriptions', 'الاشتراكات'),
      ('reviews', 'Reviews', 'التقييمات'),
    ];
    return ListView(padding: const EdgeInsets.all(14),
      physics: const AlwaysScrollableScrollPhysics(), children: [
        for (final section in sections)
          if (data[section.$1] is Map) _panel(
            title: _tr(section.$2, section.$3),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final field in Map<String, dynamic>.from(data[section.$1] as Map).entries)
                if (field.value is! List && field.value is! Map)
                  _line(_tr(_pretty(field.key), _arabicStat(field.key)), field.value),
              if ((data[section.$1] as Map)['by_status'] is Map)
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final item in ((data[section.$1] as Map)['by_status'] as Map).entries)
                    Chip(label: Text('${AppLanguage.text(_pretty(item.key.toString()))}: ${item.value}')),
                ]),
              if ((data[section.$1] as Map)['by_role'] is List)
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final role in ((data[section.$1] as Map)['by_role'] as List))
                    Chip(label: Text(AppLanguage.text(role.toString()))),
                ]),
            ])),
      ]);
  }

  String _arabicStat(String field) => switch (field) {
    'total' => 'الإجمالي',
    'funded_total' => 'إجمالي الممول',
    'pending_release_total' => 'بانتظار تحرير الرصيد',
    'released_total' => 'إجمالي المحرر',
    'revenue_total' => 'إجمالي الإيرادات',
    'hidden' => 'المخفي',
    'average_rating' => 'متوسط التقييم',
    _ => _pretty(field),
  };

  String _pretty(String value) => value.replaceAll('_', ' ');

  Widget _records(AdminPlatformPage page) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14), children: [
      _line(_tr('Total results', 'إجمالي النتائج'), page.total),
      if (page.items.isEmpty)
        Padding(padding: const EdgeInsets.all(25), child: Center(
          child: Text(_tr('No records returned by the server.', 'لا توجد سجلات من السيرفر.')))),
      for (final record in page.items)
        _panel(title: _recordTitle(record), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            _line(_tr('Status', 'الحالة'), record['status'] ?? (record['is_hidden'] == true ? 'hidden' : '—')),
            if (record['amount'] != null) _line(_tr('Amount', 'المبلغ'), record['amount']),
            if (record['proposed_amount'] != null) _line(_tr('Proposed amount', 'المبلغ المقترح'), record['proposed_amount']),
            if (record['rating'] != null) _line(_tr('Rating', 'التقييم'), record['rating']),
            if (record['created_at'] != null) _line(_tr('Created', 'تاريخ الإنشاء'), record['created_at']),
            if (_tab == 3) Wrap(spacing: 10, children: [
              OutlinedButton.icon(onPressed: _busy ? null : () => _moderate(record, true),
                icon: const Icon(Icons.visibility_off_outlined),
                label: Text(_tr('Hide', 'إخفاء'))),
              OutlinedButton.icon(onPressed: _busy ? null : () => _moderate(record, false),
                icon: const Icon(Icons.visibility_outlined),
                label: Text(_tr('Restore', 'استعادة'))),
            ]),
          ])),
      if (page.lastPage > 1) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton(tooltip: _tr('Previous page', 'الصفحة السابقة'),
          onPressed: _busy || page.page <= 1 ? null : () => _reload(nextPage: page.page - 1),
          icon: const Icon(Icons.chevron_left_rounded)),
        Text('${page.page} / ${page.lastPage}'),
        IconButton(tooltip: _tr('Next page', 'الصفحة التالية'),
          onPressed: _busy || !page.hasNextPage ? null : () => _reload(nextPage: page.page + 1),
          icon: const Icon(Icons.chevron_right_rounded)),
      ]),
    ]);

  String _recordTitle(Map<String, dynamic> record) {
    final id = record['id']?.toString() ?? '—';
    final title = record['title'] ?? record['name'] ?? record['comment'] ??
        record['review'] ?? record['message'];
    final text = title?.toString().trim();
    final category = _tab == 1 ? _tr('Job', 'وظيفة')
        : _tab == 2 ? _tr('Application', 'طلب') : _tr('Review', 'تقييم');
    return text == null || text.isEmpty ? '$category #$id' : '$category #$id · $text';
  }

  Widget _plans(List<Map<String, dynamic>> plans) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.all(14), children: [
      FilledButton.icon(onPressed: _busy ? null : () => _editPlan(null),
        icon: const Icon(Icons.add), label: Text(_tr('Create plan', 'إضافة خطة'))),
      const SizedBox(height: 12),
      for (final plan in plans)
        _panel(title: plan['name']?.toString() ?? _tr('Unnamed plan', 'خطة بلا اسم'),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _line(_tr('Price', 'السعر'), '${plan['price'] ?? '—'} ${plan['currency'] ?? ''}'),
            _line(_tr('Billing period', 'فترة الفوترة'), plan['billing_period']),
            _line(_tr('Status', 'الحالة'), plan['is_active'] == true ? _tr('Active', 'مفعلة') : _tr('Inactive', 'معطلة')),
            Wrap(spacing: 8, children: [
              OutlinedButton.icon(onPressed: _busy ? null : () => _editPlan(plan),
                icon: const Icon(Icons.edit_outlined), label: Text(_tr('Edit', 'تعديل'))),
              OutlinedButton.icon(onPressed: _busy ? null : () => _syncPlan(plan),
                icon: const Icon(Icons.sync), label: Text(_tr('Sync provider', 'مزامنة المزود'))),
            ]),
          ])),
    ]);

  Widget _panel({required String title, required Widget child}) => Card(
    color: Colors.white, elevation: 0, margin: const EdgeInsets.only(bottom: 12),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: AdminColors.border)),
    child: Padding(padding: const EdgeInsets.all(15), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        const SizedBox(height: 10), child,
      ])));

  Widget _line(String label, Object? value) => Padding(
    padding: const EdgeInsets.only(bottom: 8), child: Row(children: [
      Expanded(child: Text(label, style: const TextStyle(color: AdminColors.muted))),
      Flexible(child: Text(value?.toString() ?? '—', textAlign: TextAlign.end,
        style: const TextStyle(fontWeight: FontWeight.w700))),
    ]));
}

/// Price and provider changes are explicit, validated, and confirmed once.
/// A failed/ambiguous response does not auto-retry the mutation.
class AdminPlanEditor extends StatefulWidget {
  const AdminPlanEditor({super.key, required this.service, this.original});
  final AdminPlatformService service;
  final Map<String, dynamic>? original;
  @override
  State<AdminPlanEditor> createState() => _AdminPlanEditorState();
}

class _AdminPlanEditorState extends State<AdminPlanEditor> {
  late final TextEditingController _name;
  late final TextEditingController _price;
  late final TextEditingController _currency;
  late final TextEditingController _features;
  late final TextEditingController _limits;
  late final TextEditingController _provider;
  late final TextEditingController _providerPrice;
  late String _period;
  late bool _active;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final original = widget.original ?? const <String, dynamic>{};
    _name = TextEditingController(text: original['name']?.toString() ?? '');
    _price = TextEditingController(text: original['price']?.toString() ?? '0');
    _currency = TextEditingController(text: original['currency']?.toString() ?? 'USD');
    _features = TextEditingController();
    _limits = TextEditingController();
    _provider = TextEditingController(text: original['provider_key']?.toString() ?? '');
    _providerPrice = TextEditingController(text: original['provider_price_reference']?.toString() ?? '');
    final value = original['billing_period']?.toString() ?? 'monthly';
    _period = ['free', 'monthly', 'annual', 'custom'].contains(value) ? value : 'monthly';
    _active = original['is_active'] != false;
  }

  @override
  void dispose() {
    for (final c in [_name, _price, _currency, _features, _limits, _provider, _providerPrice]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(TextEditingController controller, String label,
      {TextInputType? keyboard, int lines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 14), child: TextField(
      controller: controller, maxLines: lines, keyboardType: keyboard,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
    ));

  Future<void> _save() async {
    if (_saving) return;
    final name = _name.text.trim();
    final priceText = _price.text.trim();
    final price = num.tryParse(priceText);
    final currency = _currency.text.trim().toUpperCase();
    if (name.isEmpty || name.length > 255 || price == null || !price.isFinite || price < 0 ||
        !RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
        (_period == 'free' && price != 0)) {
      setState(() => _error = _tr('Check the name, price, currency and billing period.',
        'تحققي من الاسم والسعر والعملة وفترة الفوترة.'));
      return;
    }
    if (_provider.text.trim().length > 64 || _providerPrice.text.trim().length > 191) {
      setState(() => _error = _tr('Provider reference is too long.', 'مرجع مزود الدفع طويل جدًا.'));
      return;
    }
    final isCreate = widget.original == null;
    final payload = <String, dynamic>{
      'name': name, 'price': price, 'currency': currency,
      'billing_period': _period, 'is_active': _active,
    };
    if (isCreate) {
      payload['features'] = _features.text.split('\n').map((s) => s.trim())
          .where((s) => s.isNotEmpty).toList();
      payload['limits'] = _limits.text.split('\n').map((s) => s.trim())
          .where((s) => s.isNotEmpty).toList();
    }
    // For edits, preserve the existing feature/limit schema exactly.
    // The OpenAPI array can contain provider-specific objects: rewriting it
    // as comma-separated strings would silently corrupt plan entitlements.
    final provider = _provider.text.trim();
    final providerRef = _providerPrice.text.trim();
    payload['provider_key'] = provider.isEmpty ? null : provider;
    payload['provider_price_reference'] = providerRef.isEmpty ? null : providerRef;
    final confirmed = await showDialog<bool>(context: context,
      builder: (dialog) => AlertDialog(
        title: Text(_tr('Confirm billing plan change', 'تأكيد تعديل خطة الاشتراك')),
        content: Text('$name · $priceText $currency / $_period\n\n${_tr('A provider price change can affect future purchases. Existing subscriptions retain their previous price.', 'تغيير السعر لدى مزود الدفع يؤثر على عمليات الشراء الجديدة. الاشتراكات الحالية تحتفظ بالسعر السابق.')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog, false),
            child: Text(_tr('Cancel', 'إلغاء'))),
          FilledButton(onPressed: () => Navigator.pop(dialog, true),
            child: Text(_tr('Confirm', 'تأكيد'))),
        ],
      ));
    if (confirmed != true || !mounted) return;
    setState(() { _saving = true; _error = null; });
    try {
      if (isCreate) {
        await widget.service.createPlan(payload);
      } else {
        final id = int.tryParse(widget.original!['id']?.toString() ?? '') ?? 0;
        await widget.service.updatePlan(id, payload);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.original == null
      ? _tr('Create plan', 'إضافة خطة') : _tr('Edit plan', 'تعديل خطة'))),
    body: ListView(padding: const EdgeInsets.all(17), children: [
      if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 15),
        child: Text(_error!, style: const TextStyle(color: AdminColors.danger))),
      _field(_name, _tr('Name', 'الاسم')),
      _field(_price, _tr('Price', 'السعر'), keyboard: const TextInputType.numberWithOptions(decimal: true)),
      _field(_currency, _tr('Currency (ISO code)', 'العملة (رمز ISO)')),
      DropdownButtonFormField<String>(value: _period,
        decoration: InputDecoration(labelText: _tr('Billing period', 'فترة الفوترة')),
        items: [for (final item in ['free', 'monthly', 'annual', 'custom'])
          DropdownMenuItem(value: item, child: Text(item))],
        onChanged: _saving ? null : (value) { if (value != null) setState(() => _period = value); }),
      const SizedBox(height: 16),
      SwitchListTile(value: _active,
        title: Text(_tr('Plan enabled', 'الخطة مفعّلة')),
        onChanged: _saving ? null : (v) => setState(() => _active = v)),
      if (widget.original == null) ...[
        _field(_features, _tr('Features (one per line)', 'المزايا (ميزة بكل سطر)'), lines: 3),
        _field(_limits, _tr('Limits (one per line)', 'الحدود (حد بكل سطر)'), lines: 3),
      ] else
        Text(_tr('Existing feature and limit definitions are kept unchanged.',
          'سيتم الاحتفاظ بتعريفات المزايا والحدود الحالية دون تغيير.'),
          style: const TextStyle(color: AdminColors.muted)),
      const SizedBox(height: 10),
      _field(_provider, _tr('Billing provider key (optional)', 'رمز مزود الفوترة (اختياري)')),
      _field(_providerPrice, _tr('Provider price reference (optional)', 'مرجع سعر المزود (اختياري)')),
      FilledButton.icon(onPressed: _saving ? null : _save,
        icon: const Icon(Icons.save_outlined),
        label: Text(_saving ? _tr('Saving...', 'جارٍ الحفظ...') : _tr('Review and save', 'مراجعة وحفظ'))),
    ]),
  );
}
