import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tototl_app/core/localization/app_language.dart';
import 'package:tototl_app/features/company/services/company_pilot_directory_service.dart';
import 'package:tototl_app/features/pilot/models/pilot_profile_model.dart';
import 'package:tototl_app/features/pilot/models/pilot_profile_update_model.dart';
import 'package:tototl_app/features/pilot/models/pilot_job_model.dart';
import 'package:tototl_app/features/pilot/screens/jobs/pilot_company_profile_screen.dart';

void main() {
  test('Directory supports list response and plan visibility meta', () {
    final page = CompanyPilotDirectoryService.parseDirectoryPage({
      'success': true,
      'data': <Map<String, dynamic>>[{'id': 12, 'name': 'Public pilot'}],
      'meta': {'current_page': 1, 'last_page': 2, 'hidden_by_plan': 7},
    });
    expect(page.pilots.single['id'], 12);
    expect(page.lastPage, 2);
    expect(page.hiddenByPlan, 7);
  });

  test('Directory supports nested paginator and no hidden field', () {
    final page = CompanyPilotDirectoryService.parseDirectoryPage({
      'success': true,
      'data': {
        'current_page': 2,
        'last_page': 4,
        'data': <Map<String, dynamic>>[{'id': 13, 'name': 'Another pilot'}],
      },
    });
    expect(page.currentPage, 2);
    expect(page.lastPage, 4);
    expect(page.hiddenByPlan, 0);
  });

  test('Directory rejects bad API envelopes rather than inventing data', () {
    expect(() => CompanyPilotDirectoryService.parseDirectoryPage({
      'success': false, 'data': [],
    }), throwsFormatException);
  });

  test('Pilot opts out of listing via PATCH model', () {
    const update = PilotProfileUpdateRequest(
      experienceYears: 5,
      directoryVisible: false,
    );
    expect(update.toJson()['directory_visible'], false);
    expect(PilotProfileModel.fromJson({'directory_visible': false}).directoryVisible, false);
    expect(PilotProfileModel.fromJson({}).directoryVisible, true);
  });

  test('Job public company card strips sensitive fields already cached locally', () {
    const full = PilotJobCompanySummary(id: 8,
      name: 'Example co', description: 'Private detailed description',
      website: 'https://example.org', address: 'Private address',
      country: 'Jordan', ratingAverage: '4.50', ratingCount: 6);
    const widget = PilotCompanyProfileScreen(company: full);
    expect(widget.publicCompany.description, isEmpty);
    expect(widget.publicCompany.address, isEmpty);
    expect(widget.publicCompany.website, isEmpty);
    expect(widget.publicCompany.ratingAverage, '4.50');
  });

  test('Mexican Spanish replaces the old German locale', () async {
    SharedPreferences.setMockInitialValues({'app_language': 'de'});
    await AppLanguage.load();
    expect(AppLanguage.locale.value, const Locale('es', 'MX'));
    await AppLanguage.set('es');
    expect(AppLanguage.locale.value, const Locale('es', 'MX'));
    expect(AppLanguage.supportedCodes, containsAll(['ar', 'en', 'es']));
    expect(AppLanguage.supportedCodes, isNot(contains('de')));
    expect(AppLanguage.text('Pilot directory'), 'Directorio de pilotos');
    expect(AppLanguage.text('Show in pilot directory'), 'Mostrarme en el directorio de pilotos');
  });
}
