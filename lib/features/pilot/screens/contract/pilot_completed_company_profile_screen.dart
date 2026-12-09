import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:tototl_app/core/localization/app_language.dart';
import 'package:tototl_app/core/network/api_client.dart';
import 'package:tototl_app/core/storage/token_storage.dart';
import 'package:tototl_app/features/reviews/controllers/review_controller.dart';
import 'package:tototl_app/features/reviews/screens/reviews_screen.dart';

/// A company's extended public professional profile is accessible to a pilot
/// only after a completed, non-fully-refunded contract with that company.
/// Access restrictions are enforced by Laravel; never fetch this on a job card.
class PilotCompletedCompanyProfileScreen extends StatefulWidget {
  const PilotCompletedCompanyProfileScreen({super.key, required this.companyId});
  final int companyId;

  @override
  State<PilotCompletedCompanyProfileScreen> createState() =>
      _PilotCompletedCompanyProfileScreenState();
}

class _PilotCompletedCompanyProfileScreenState
    extends State<PilotCompletedCompanyProfileScreen> {
  Map<String, dynamic>? company;
  bool loading = true;
  bool restricted = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.companyId <= 0) return;
    setState(() { loading = true; error = null; });
    try {
      final token = await TokenStorage.getAccessToken();
      if (token == null || token.isEmpty) throw StateError('Sign in required');
      final response = await ApiClient().get(
        '/pilot/companies/${widget.companyId}',
        options: Options(headers: {'Authorization': 'Bearer $token'}),
      );
      final body = response.data;
      if (body is! Map || body['success'] != true || body['data'] is! Map) {
        throw const FormatException('Invalid company profile response');
      }
      if (mounted) setState(() => company = Map<String, dynamic>.from(body['data'] as Map));
    } on DioException catch (e) {
      if (mounted) setState(() {
        restricted = e.response?.statusCode == 403;
        if (!restricted) error = AppLanguage.text('Unable to load company profile');
      });
    } catch (_) {
      if (mounted) setState(() => error = AppLanguage.text('Unable to load company profile'));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = company;
    final t = AppLanguage.text;
    return Scaffold(
      appBar: AppBar(title: Text(t('Company profile'))),
      body: loading && data == null
          ? const Center(child: CircularProgressIndicator())
          : restricted
              ? Center(child: Padding(padding: const EdgeInsets.all(24),
                  child: Text(t('Company profile is only available after a completed contract.'),
                    textAlign: TextAlign.center)))
              : error != null
                  ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(error!), TextButton(onPressed: _load,
                        child: Text(t('Try again')))]))
                  : data == null
                      ? Center(child: Text(t('Company profile unavailable')))
                      : ListView(padding: const EdgeInsets.all(20), children: [
                          const CircleAvatar(radius: 28, child: Icon(Icons.business_outlined)),
                          const SizedBox(height: 12),
                          Text(data['company_name']?.toString() ?? '—',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.headlineSmall),
                          const SizedBox(height: 22),
                          _field(t('Industry'), data['industry_type']),
                          _field(t('Description'), data['description']),
                          _field(t('Country'), data['country']),
                          _field(t('State'), data['state']),
                          _field(t('City'), data['city']),
                          _field(t('Verified'), data['verified'] == true ? t('Yes') : t('No')),
                          if (data['rating'] is Map)
                            _field(t('Rating'), (data['rating'] as Map)['average']),
                          const SizedBox(height: 18),
                          FilledButton.tonalIcon(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(builder: (_) => ReviewsScreen(
                                profileId: widget.companyId,
                                targetType: ReviewTargetType.company,
                                targetName: data['company_name']?.toString() ?? '',
                              )),
                            ),
                            icon: const Icon(Icons.reviews_outlined),
                            label: Text(t('Company reviews')),
                          ),
                          // Address, website, email and phone are never displayed:
                          // this route does not authorize them.
                        ]),
    );
  }

  Widget _field(String title, dynamic value) {
    final str = value?.toString().trim() ?? '';
    if (str.isEmpty || str == 'null') return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.symmetric(vertical: 6), child:
      ListTile(contentPadding: EdgeInsets.zero,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(str)));
  }
}
