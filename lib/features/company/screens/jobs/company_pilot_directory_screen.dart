import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:tototl_app/core/localization/app_language.dart';
import 'package:tototl_app/core/network/api_client.dart';
import 'package:tototl_app/features/company/services/company_pilot_directory_service.dart';
import 'package:tototl_app/features/subscriptions/screens/subscription_center_screen.dart';

/// Company-only public directory. The backend enforces visibility, quotas and
/// entitlements; client-side filters are cosmetic and cannot bypass them.
class CompanyPilotDirectoryScreen extends StatefulWidget {
  const CompanyPilotDirectoryScreen({super.key});
  @override
  State<CompanyPilotDirectoryScreen> createState() =>
      _CompanyPilotDirectoryScreenState();
}

class _CompanyPilotDirectoryScreenState extends State<CompanyPilotDirectoryScreen> {
  final CompanyPilotDirectoryService service = CompanyPilotDirectoryService(ApiClient());
  final TextEditingController search = TextEditingController();
  final TextEditingController country = TextEditingController();
  final TextEditingController state = TextEditingController();
  final TextEditingController city = TextEditingController();
  int? minExperienceYears;
  double? minRating;
  Timer? debounce;
  DirectoryPage? result;
  Map<String, dynamic> facets = {};
  bool loading = true;
  bool loadingMore = false;
  String sort = 'top_rated';
  String? error;
  bool upgradeRequired = false;
  int sequence = 0;
  final Set<String> selectedCapabilities = {};
  final Set<String> selectedLicenses = {};

  String t(String s) => AppLanguage.text(s);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadFacets());
  }

  @override
  void dispose() {
    debounce?.cancel(); search.dispose(); country.dispose(); state.dispose(); city.dispose();
    super.dispose();
  }

  Future<void> _loadFacets() async {
    try {
      final fetched = await service.facets();
      if (mounted) setState(() => facets = fetched);
    } catch (_) { /* Filters remain optional; directory still works. */ }
  }

  void _filterChanged() {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 400), () => unawaited(_load()));
  }

  Future<void> _load({bool more = false}) async {
    if (more && (result == null || loadingMore || result!.currentPage >= result!.lastPage)) return;
    final serial = ++sequence;
    setState(() { if (more) { loadingMore = true; } else { loading = true; } error = null; upgradeRequired = false; });
    try {
      final page = await service.list(
        search: search.text, country: country.text, state: state.text,
        city: city.text, sort: sort,
        page: more ? (result!.currentPage + 1) : 1,
        minExperienceYears: minExperienceYears, minRating: minRating,
        capabilities: selectedCapabilities.toList(),
        licenseTypes: selectedLicenses.toList(),
      );
      if (!mounted || serial != sequence) return;
      setState(() {
        result = more ? DirectoryPage(
          pilots: [...result!.pilots, ...page.pilots],
          currentPage: page.currentPage, lastPage: page.lastPage,
          hiddenByPlan: page.hiddenByPlan,
        ) : page;
      });
    } catch (e) {
      if (!mounted || serial != sequence) return;
      setState(() {
        error = _friendlyError(e);
        upgradeRequired = _isSubscriptionRestriction(e);
      });
    } finally {
      if (mounted && serial == sequence) {
        setState(() { loading = false; loadingMore = false; });
      }
    }
  }

  bool _isSubscriptionRestriction(Object error) {
    if (error is! DioException) return false;
    final body = error.response?.data;
    final errors = body is Map ? body['errors'] : null;
    final code = errors is Map ? errors['error_code']?.toString() ?? '' : '';
    return code.contains('SUBSCRIPTION_FEATURE_UNAVAILABLE') ||
        code.contains('SUBSCRIPTION_LIMIT_REACHED');
  }

  String _friendlyError(Object error) {
    if (error is DioException) {
      final body = error.response?.data;
      final errs = body is Map ? body['errors'] : null;
      final code = errs is Map ? errs['error_code']?.toString() ?? '' : '';
      if (code.contains('SUBSCRIPTION_FEATURE_UNAVAILABLE')) {
        return t('Advanced filters require a higher subscription plan.');
      }
      if (code.contains('SUBSCRIPTION_LIMIT_REACHED')) {
        final reset = errs is Map ? errs['resets_at']?.toString() ?? '' : '';
        return '${t('Monthly quota reached.')}${reset.isNotEmpty ? ' $reset' : ''}';
      }
      if (error.response?.statusCode == 429) return t('Server is busy.');
      return (body is Map ? body['message']?.toString() : null) ?? t('Try again');
    }
    return t('Could not load pilots.');
  }

  List<String> _facetValues(String key) {
    final raw = facets[key];
    if (raw is! List) return [];
    return [for (final e in raw) if (e is String) e
      else if (e is Map && e['value'] != null) e['value'].toString()];
  }

  Future<void> _showFilters() async {
    await showModalBottomSheet<void>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, redraw) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 8, 16, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t('Filter pilots'), style: Theme.of(ctx).textTheme.titleLarge),
              TextField(controller: country, decoration: InputDecoration(labelText: t('Country'))),
              TextField(controller: state, decoration: InputDecoration(labelText: t('State'))),
              TextField(controller: city, decoration: InputDecoration(labelText: t('City'))),
              const SizedBox(height: 12),
              Text(t('Minimum years of experience'), style: Theme.of(ctx).textTheme.titleSmall),
              DropdownButtonFormField<int?>(
                value: minExperienceYears,
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(t('Any experience'))),
                  for (final n in [0, 1, 3, 5, 10, 20])
                    DropdownMenuItem<int?>(value: n, child: Text('$n ${t('Years')}')),
                ],
                onChanged: (value) => redraw(() => minExperienceYears = value),
              ),
              const SizedBox(height: 14),
              Text(t('Advanced filters'), style: Theme.of(ctx).textTheme.titleMedium),
              // Advanced filters can be forbidden by subscription; API 422
              // is handled without mutating existing directory results.
              Text('${t('Minimum rating')}: ${minRating?.toStringAsFixed(1) ?? t('Any')}'),
              Slider(value: minRating ?? 0, min: 0, max: 5, divisions: 10,
                onChanged: (v) => redraw(() => minRating = v == 0 ? null : v)),
              for (final cap in _facetValues('capabilities'))
                CheckboxListTile(dense: true, title: Text(t(cap)), value: selectedCapabilities.contains(cap),
                  onChanged: (v) => redraw(() { if (v == true) { selectedCapabilities.add(cap); }
                    else { selectedCapabilities.remove(cap); } })),
              for (final lic in _facetValues('license_types'))
                CheckboxListTile(dense: true, title: Text(lic), value: selectedLicenses.contains(lic),
                  onChanged: (v) => redraw(() { if (v == true) { selectedLicenses.add(lic); }
                    else { selectedLicenses.remove(lic); } })),
              SizedBox(width: double.infinity, child: FilledButton(
                onPressed: () { Navigator.pop(ctx); unawaited(_load()); },
                child: Text(t('Apply')))),
            ],
          )),
        ),
      )),
    );
  }

  Future<void> _openPilot(Map<String, dynamic> pilot) async {
    final id = int.tryParse(pilot['id']?.toString() ?? '');
    if (id == null) return;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => _DirectoryPilotDetail(pilotId: id, preview: pilot, service: service)));
  }

  @override
  Widget build(BuildContext context) {
    final pilots = result?.pilots ?? const <Map<String, dynamic>>[];
    return Scaffold(
      appBar: AppBar(title: Text(t('Pilot directory'))),
      body: SafeArea(child: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Expanded(child: TextField(controller: search,
            onChanged: (_) => _filterChanged(),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search),
              hintText: t('Search pilots'), border: const OutlineInputBorder()))),
          IconButton(onPressed: _showFilters, tooltip: t('Filter'),
            icon: const Icon(Icons.tune)),
        ])),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Row(children: [
          Expanded(child: DropdownButton<String>(value: sort, isExpanded: true,
            items: [
              DropdownMenuItem(value: 'top_rated', child: Text(t('Top rated'))),
              DropdownMenuItem(value: 'most_missions', child: Text(t('Most missions'))),
              DropdownMenuItem(value: 'newest', child: Text(t('Newest'))),
            ], onChanged: (v) { if (v == null) return; setState(() => sort = v); unawaited(_load()); })),
        ])),
        if (error != null) Padding(padding: const EdgeInsets.all(12),
          child: Column(children: [Text(error!, textAlign: TextAlign.center),
            TextButton(onPressed: () => unawaited(_load()), child: Text(t('Try again'))),
            if (upgradeRequired)
              TextButton(onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const SubscriptionCenterScreen())),
                child: Text(t('Upgrade plan'))),
          ])),
        if (result != null && result!.hiddenByPlan > 0)
          ListTile(leading: const Icon(Icons.lock_outline),
            title: Text('${result!.hiddenByPlan} ${t('more pilots hidden by plan')}'),
            trailing: TextButton(onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SubscriptionCenterScreen())),
              child: Text(t('Upgrade plan')))),
        Expanded(child: loading && result == null
          ? const Center(child: CircularProgressIndicator())
          : pilots.isEmpty
            ? Center(child: Text(t(error != null ? 'Try again' : 'No pilots found')))
            : RefreshIndicator(onRefresh: _load, child: ListView.builder(
              itemCount: pilots.length + (result!.currentPage < result!.lastPage ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (i == pilots.length) return Center(child: TextButton(
                  onPressed: loadingMore ? null : () => unawaited(_load(more: true)),
                  child: Text(t(loadingMore ? 'Loading...' : 'Load more'))));
                final pilot = pilots[i];
                final location = pilot['location'];
                final loc = location is Map ? [location['city'], location['country']]
                  .where((v) => v != null && v.toString().trim().isNotEmpty).join(', ') : '';
                final rating = pilot['rating'];
                final score = rating is Map ? rating['average']?.toString() : null;
                final photo = pilot['profile_photo']?.toString() ?? '';
                final uri = Uri.tryParse(photo);
                final secureImage = uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
                return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: ListTile(
                    leading: CircleAvatar(foregroundImage: secureImage ? NetworkImage(photo) : null,
                      child: const Icon(Icons.flight)),
                    title: Text(pilot['name']?.toString() ?? t('Pilot')),
                    subtitle: Text('$loc\n${t('Completed missions')}: ${pilot['completed_contracts'] ?? 0}'
                      '${score != null ? ' · ⭐ $score' : ''}'),
                    isThreeLine: true,
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => unawaited(_openPilot(pilot)),
                  ));
              }))),
      ])),
    );
  }
}

class _DirectoryPilotDetail extends StatefulWidget {
  const _DirectoryPilotDetail({required this.pilotId, required this.preview,
    required this.service});
  final int pilotId;
  final Map<String, dynamic> preview;
  final CompanyPilotDirectoryService service;
  @override
  State<_DirectoryPilotDetail> createState() => _DirectoryPilotDetailState();
}

class _DirectoryPilotDetailState extends State<_DirectoryPilotDetail> {
  Map<String, dynamic>? profile;
  String? error;
  bool loading = true;
  bool submitting = false;
  bool quotaLimited = false;
  String t(String s) => AppLanguage.text(s);
  @override
  void initState() { super.initState(); unawaited(_load()); }

  Future<void> _load() async {
    try {
      final p = await widget.service.profile(widget.pilotId);
      if (mounted) setState(() => profile = p);
    } catch (e) {
      if (mounted) setState(() {
        final body = e is DioException ? e.response?.data : null;
        final errors = body is Map ? body['errors'] : null;
        quotaLimited = errors is Map &&
            (errors['error_code']?.toString().contains('SUBSCRIPTION_LIMIT_REACHED') ?? false);
        error = quotaLimited ? t('Monthly quota reached.') :
          (body is Map ? body['message']?.toString() : null) ?? t('Could not load profile');
      });
    } finally { if (mounted) setState(() => loading = false); }
  }

  Future<void> _invite() async {
    if (submitting) return;
    setState(() => submitting = true);
    try {
      final jobs = await widget.service.publishedJobs();
      if (!mounted) return;
      if (jobs.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t('No published jobs available'))));
        return;
      }
      final message = TextEditingController();
      int? selected;
      final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(title: Text(t('Invite pilot')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(value: selected, isExpanded: true,
              decoration: InputDecoration(labelText: t('Select a job')),
              items: [for (final job in jobs) if (job['id'] != null)
                DropdownMenuItem(value: int.tryParse(job['id'].toString()),
                  child: Text(job['title']?.toString() ?? '#${job['id']}', overflow: TextOverflow.ellipsis))],
              onChanged: (v) => update(() => selected = v)),
            TextField(controller: message, maxLength: 500, maxLines: 2,
              decoration: InputDecoration(labelText: t('Invitation message (optional)'))),
          ]),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t('Cancel'))),
            FilledButton(onPressed: selected == null ? null : () => Navigator.pop(ctx, true),
              child: Text(t('Send invitation')))])));
      final selectedJob = selected;
      final note = message.text;
      message.dispose();
      if (ok != true || selectedJob == null || !mounted) return;
      await widget.service.invite(pilotId: widget.pilotId,
        jobPostingId: selectedJob, message: note);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t('Invitation sent.'))));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e is DioException && e.response?.data is Map
          ? ((e.response!.data as Map)['message']?.toString() ?? t('Try again'))
          : t('Invitation status is unknown. Verify before trying again.'))));
    } finally { if (mounted) setState(() => submitting = false); }
  }

  @override
  Widget build(BuildContext context) {
    final p = profile ?? widget.preview;
    return Scaffold(
      appBar: AppBar(title: Text(p['name']?.toString() ?? t('Pilot'))),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(18), children: [
        ListTile(leading: const Icon(Icons.person_outline),
          title: Text(p['name']?.toString() ?? t('Pilot')),
          subtitle: Text('${t('Experience')}: ${p['experience_years'] ?? '—'} ${t('Years')}')),
        if (loading) const LinearProgressIndicator(),
        if (error != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: [
            Text(error!, style: const TextStyle(color: Colors.red)),
            if (quotaLimited) TextButton(onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SubscriptionCenterScreen())),
              child: Text(t('Upgrade plan'))),
          ])),
        if (p['rating'] is Map) ListTile(
          leading: const Icon(Icons.star_outline),
          title: Text(t('Rating')),
          subtitle: Text((p['rating'] as Map)['average']?.toString() ?? t('Not rated yet')),
        ),
        if (p['completed_contracts'] != null) ListTile(
          leading: const Icon(Icons.check_circle_outline),
          title: Text(t('Completed missions')),
          subtitle: Text('${p['completed_contracts']}'),
        ),
        if (p['bio'] != null) Padding(padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(p['bio'].toString())),
        if (p['capabilities'] is List) ListTile(title: Text(t('Capabilities')),
          subtitle: Text((p['capabilities'] as List).map((v) => t(v.toString())).join(', '))),
        if (p['languages'] is List) ListTile(title: Text(t('Languages')),
          subtitle: Text((p['languages'] as List).join(', '))),
        if (p['license_types'] is List) ListTile(title: Text(t('License types')),
          subtitle: Text((p['license_types'] as List).join(', '))),
        const SizedBox(height: 20),
        FilledButton.icon(onPressed: submitting ? null : _invite,
          icon: const Icon(Icons.mail_outline), label: Text(t('Invite to apply'))),
      ])),
    );
  }
}
