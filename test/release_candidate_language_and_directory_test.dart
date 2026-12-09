import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/localization/app_language.dart';
import 'package:tototl_app/features/company/services/company_pilot_directory_service.dart';

void main() {
  tearDown(() => AppLanguage.locale.value = const Locale('en'));

  test('es-MX translates financial and wallet copy, not German', () {
    AppLanguage.locale.value = const Locale('es', 'MX');
    expect(AppLanguage.bilingual('Finance center', 'المركز المالي'),
        'Centro financiero');
    expect(AppLanguage.bilingual('Withdrawal queue', 'طلبات السحب'),
        'Solicitudes de retiro');
    expect(AppLanguage.bilingual('Secure Stripe checkout', 'الدفع الآمن عبر Stripe'),
        'Pago seguro con Stripe');
    expect(AppLanguage.text('Contract #25'), 'Contrato n.º 25');
    expect(AppLanguage.text('Amount in USD'), 'Monto en USD');
    expect(AppLanguage.text('Submitted yesterday'), 'Entregado: yesterday');
    expect(AppLanguage.text('Remove "pilot.pdf" from the company profile?'), '¿Quitar «pilot.pdf» del perfil de la empresa?');
    expect(AppLanguage.text('Your pilot account is still under review. Applying becomes available after verification is completed.'),
        isNot(contains('Bewerbung')));
    // Never modify dynamic server-provided values or invented company names.
    expect(AppLanguage.text('Unlisted customer-provided name'),
        'Unlisted customer-provided name');
  });

  test('Arabic and English accounting labels remain correct', () {
    AppLanguage.locale.value = const Locale('ar');
    expect(AppLanguage.bilingual('Withdrawal queue', 'طلبات السحب'),
        'طلبات السحب');
    expect(AppLanguage.text('Contract #25'), 'عقد رقم 25');
    expect(AppLanguage.text('Pilot directory'), 'دليل الطيارين');
    expect(AppLanguage.text('Subscription limit reached.'), 'تم الوصول إلى حد الاشتراك.');
    AppLanguage.locale.value = const Locale('en');
    expect(AppLanguage.bilingual('Withdrawal queue', 'طلبات السحب'),
        'Withdrawal queue');
  });

  test('directory reads Laravel nested data paginator and quotas', () {
    final page = CompanyPilotDirectoryService.parseDirectoryPage({
      'success': true,
      'data': {
        'current_page': 2,
        'last_page': 4,
        'hidden_by_plan': 3,
        'data': [
          {'id': 9, 'name': 'Piloto público'},
        ],
      },
    });
    expect(page.currentPage, 2);
    expect(page.lastPage, 4);
    expect(page.hiddenByPlan, 3);
    expect(page.pilots.single['id'], 9);
  });

  test('directory retains compatibility with flattened data and meta', () {
    final page = CompanyPilotDirectoryService.parseDirectoryPage({
      'success': true,
      'data': [ {'id': 7, 'name': 'Test'} ],
      'meta': {'current_page': 1, 'last_page': 5, 'hidden_by_plan': 2},
    });
    expect(page.currentPage, 1);
    expect(page.lastPage, 5);
    expect(page.hiddenByPlan, 2);
  });

  test('directory refuses invalid data to avoid inventing pilots', () {
    expect(
      () => CompanyPilotDirectoryService.parseDirectoryPage({
        'success': false,
        'data': [],
      }),
      throwsFormatException,
    );
  });
}
