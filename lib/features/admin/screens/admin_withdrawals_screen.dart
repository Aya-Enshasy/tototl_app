import 'package:flutter/material.dart';

import '../../../core/localization/app_language.dart';
import '../../../core/network/api_client.dart';
import '../services/admin_wallet_service.dart';

const _navy = Color(0xFF132A3C);
const _mint = Color(0xFF168B85);
const _border = Color(0xFFE3EAF0);

String _w(String en, String ar) =>
  AppLanguage.locale.value.languageCode == 'ar' ? ar : en;

/// Deliberately not loaded at admin dashboard startup. One GET on entry, one
/// GET for an opened record, one POST per confirmed action.
class AdminWithdrawalsScreen extends StatefulWidget {
  const AdminWithdrawalsScreen({super.key});
  @override
  State<AdminWithdrawalsScreen> createState() => _AdminWithdrawalsScreenState();
}

class _AdminWithdrawalsScreenState extends State<AdminWithdrawalsScreen> {
  final AdminWalletService _service = AdminWalletService(ApiClient());
  List<Map<String, dynamic>> _rows = const [];
  bool _loading = false;
  String? _error;
  String _filter = 'all';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() { _loading = true; _error = null; });
    try {
      final rows = await _service.queue();
      if (mounted) setState(() => _rows = rows);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _open(int id) async {
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _WithdrawalDetailScreen(id: id, service: _service)));
    if (changed == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final visible = _rows.where((r) => _filter == 'all' ||
        r['status']?.toString() == _filter).toList();
    return Scaffold(
      backgroundColor: const Color(0xFFF6F9FC),
      appBar: AppBar(backgroundColor: Colors.white,
        title: Text(_w('Withdrawal queue', 'طلبات السحب'),
          style: const TextStyle(fontWeight: FontWeight.w800, color: _navy)),
        actions: [IconButton(onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh_rounded))]),
      body: RefreshIndicator(onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text(_w('Review, approve and record actual payments. '
              'A paid request must have a transaction reference.',
              'راجعي طلبات السحب، ووافقي عليها، وسجّلي الصرف الفعلي برقم مرجعي.'),
            style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final status in const ['all', 'requested', 'approved', 'paid', 'rejected'])
              ChoiceChip(
                label: Text(status == 'all' ? _w('All', 'الكل') : status),
                selected: _filter == status,
                onSelected: (_) => setState(() => _filter = status),
              ),
          ]),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) Padding(padding: const EdgeInsets.all(12),
            child: Text(_error!, style: const TextStyle(color: Colors.red))),
          const SizedBox(height: 14),
          if (!_loading && visible.isEmpty)
            ListTile(title: Text(_w('No requests in this view.', 'لا يوجد طلبات بهذا القسم.'))),
          for (final row in visible)
            Card(color: Colors.white, elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: _border)),
              child: ListTile(
                contentPadding: const EdgeInsets.all(10),
                leading: const CircleAvatar(backgroundColor: Color(0xFFE1F4F0),
                  child: Icon(Icons.account_balance_wallet_outlined, color: _mint)),
                title: Text('${row['amount'] ?? '—'} ${row['currency'] ?? 'USD'}',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: _navy)),
                subtitle: Text('${row['pilot'] is Map ? (row['pilot'] as Map)['name'] ?? '' : ''}'
                    '  •  ${row['status'] ?? ''}', style: const TextStyle(fontSize: 11.5)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  final id = int.tryParse('${row['id']}');
                  if (id != null && id > 0) _open(id);
                },
              ),
            ),
        ]),
      ),
    );
  }
}

class _WithdrawalDetailScreen extends StatefulWidget {
  const _WithdrawalDetailScreen({required this.id, required this.service});
  final int id;
  final AdminWalletService service;

  @override
  State<_WithdrawalDetailScreen> createState() => _WithdrawalDetailScreenState();
}

class _WithdrawalDetailScreenState extends State<_WithdrawalDetailScreen> {
  Map<String, dynamic>? _record;
  bool _loading = true;
  bool _actionSent = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final record = await widget.service.details(widget.id);
      if (mounted) setState(() { _record = record; _actionSent = false; });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmAction(String action) async {
    if (_actionSent || _loading) return;
    final note = TextEditingController();
    final reference = TextEditingController();
    try {
      final confirmed = await showDialog<bool>(context: context,
        builder: (ctx) => AlertDialog(
          title: Text(switch (action) {
            'approve' => _w('Approve withdrawal?', 'الموافقة على السحب؟'),
            'reject' => _w('Reject request?', 'رفض الطلب؟'),
            'paid' => _w('Record payment?', 'تسجيل الصرف؟'),
            _ => _w('Reverse payment?', 'تسجيل رجوع الحوالة؟'),
          }),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (action == 'paid') TextField(
              controller: reference,
              maxLength: 191,
              decoration: InputDecoration(labelText: _w('Transaction reference *', 'رقم العملية *'))),
            if (action != 'approve') TextField(
              controller: note,
              maxLength: 2000,
              minLines: 1, maxLines: 3,
              decoration: InputDecoration(labelText: action == 'reverse'
                ? _w('Reason *', 'سبب الرجوع *') : _w('Notes', 'ملاحظات'))),
            Text(_w('This is a server-side financial action. Check the details carefully.',
              'هذه عملية مالية على السيرفر. تحققي من التفاصيل قبل التأكيد.'),
              style: const TextStyle(fontSize: 11)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: Text(_w('Back', 'رجوع'))),
            FilledButton(onPressed: () {
              if (action == 'paid' && reference.text.trim().isEmpty) return;
              if (action == 'reverse' && note.text.trim().isEmpty) return;
              Navigator.pop(ctx, true);
            }, child: Text(_w('Confirm', 'تأكيد'))),
          ],
        ));
      if (confirmed != true || !mounted) return;
      setState(() { _actionSent = true; _error = null; });
      await widget.service.act(widget.id, action,
        reference: reference.text, note: note.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      // Do not enable a blind second mutation after network uncertainty.
      if (mounted) setState(() => _error = error.toString());
    } finally {
      note.dispose();
      reference.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = _record;
    final status = row?['status']?.toString() ?? '';
    final destination = row?['destination'];
    final method = row?['withdrawal_method'];
    final specs = method is Map && method['fields'] is Map
        ? method['fields'] as Map : const {};
    final fields = <MapEntry<String, Object?>>[];
    if (destination is Map) {
      for (final item in destination.entries) {
        fields.add(MapEntry(item.key.toString(), item.value));
      }
    } else if (destination is List) {
      for (var i = 0; i < destination.length; i++) {
        final item = destination[i];
        if (item is Map) {
          for (final part in item.entries) {
            fields.add(MapEntry(part.key.toString(), part.value));
          }
        } else {
          fields.add(MapEntry('${i + 1}', item));
        }
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(_w('Withdrawal details', 'تفاصيل طلب السحب')),
        actions: [IconButton(onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh))]),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Text(_error!,
          style: const TextStyle(color: Colors.red, fontSize: 12)),
        if (row != null) ...[
          Text('${row['amount'] ?? ''} ${row['currency'] ?? ''}',
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900,
              color: _navy)),
          const SizedBox(height: 9),
          Text('${_w('Status', 'الحالة')}: $status',
            style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          if (row['pilot'] is Map) ...[
            Text('${(row['pilot'] as Map)['name'] ?? ''}',
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
            Text('${(row['pilot'] as Map)['email'] ?? ''}',
              style: const TextStyle(fontSize: 12, color: Colors.blueGrey)),
          ],
          const Divider(height: 28),
          Text(_w('Payout destination — keep confidential', 'وجهة السحب — معلومات سرية'),
            style: const TextStyle(color: _navy, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          // Only the administrator may see the destination. Never log it.
          for (final entry in fields) ListTile(
            dense: true,
            title: Text(specs[entry.key] is Map ?
              '${(specs[entry.key] as Map)['label'] ?? entry.key}' : '${entry.key}'),
            subtitle: SelectableText('${entry.value}'),
          ),
          if (fields.isEmpty) Text(_w('No destination details available.',
            'تفاصيل وجهة الصرف غير متاحة.')),
          const SizedBox(height: 14),
          if (!_actionSent) ...[
            if (status == 'requested') ...[
              FilledButton.icon(onPressed: () => _confirmAction('approve'),
                icon: const Icon(Icons.check_circle_outline),
                label: Text(_w('Approve', 'موافقة'))),
              OutlinedButton.icon(onPressed: () => _confirmAction('reject'),
                icon: const Icon(Icons.cancel_outlined),
                label: Text(_w('Reject', 'رفض'))),
            ],
            if (status == 'approved') FilledButton.icon(
              onPressed: () => _confirmAction('paid'),
              icon: const Icon(Icons.payments_outlined),
              label: Text(_w('Mark paid (reference required)',
                'تم الصرف (رقم العملية إلزامي)'))),
            if (status == 'paid') OutlinedButton.icon(
              onPressed: () => _confirmAction('reverse'),
              icon: const Icon(Icons.undo_rounded),
              label: Text(_w('Reverse paid withdrawal', 'تسجيل رجوع الصرف'))),
          ] else Text(_w('Action submitted. Refresh the server record before taking another action.',
              'تم إرسال الإجراء. حدّثي حالة الطلب من السيرفر قبل أي إجراء إضافي.'),
            style: const TextStyle(color: _mint)),
        ],
      ]),
    );
  }
}
