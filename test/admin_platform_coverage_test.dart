import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/api_endpoints.dart';
import 'package:tototl_app/core/localization/app_language.dart';
import 'package:tototl_app/features/admin/services/admin_platform_service.dart';

void main() {
  test('all nine customer administration operations have API routes', () {
    expect(ApiEndpoints.adminStatistics, '/admin/statistics');
    expect(ApiEndpoints.adminAllJobPostings, '/admin/job-postings');
    expect(ApiEndpoints.adminAllApplications, '/admin/applications');
    expect(ApiEndpoints.adminAllReviews, '/admin/reviews');
    expect(ApiEndpoints.adminHideReview(17), '/admin/reviews/17/hide');
    expect(ApiEndpoints.adminUnhideReview(17), '/admin/reviews/17/unhide');
    expect(ApiEndpoints.adminSubscriptionPlans, '/admin/subscription-plans');
    expect(ApiEndpoints.adminSubscriptionPlan(5), '/admin/subscription-plans/5');
    expect(ApiEndpoints.adminSyncSubscriptionPlan(5), '/admin/subscription-plans/5/sync');
  });

  test('paginator parses Laravel data wrapper without inventing pages', () {
    final rows = AdminPlatformPage.parse({
      'current_page': 2, 'last_page': 3, 'total': 51,
      'data': [{'id': 7, 'title': 'Survey'}],
    });
    expect(rows.page, 2);
    expect(rows.lastPage, 3);
    expect(rows.hasNextPage, true);
    expect(rows.total, 51);
    expect(rows.items.single['id'], 7);
    final unpaged = AdminPlatformPage.parse([{'id': 3}]);
    expect(unpaged.hasNextPage, false);
  });

  test('server errors and malformed API responses are not treated as success', () {
    expect(() => AdminPlatformService.unwrap({'success': false,
      'message': 'Forbidden', 'data': []}), throwsA(isA<AdminPlatformException>()));
    expect(() => AdminPlatformService.unwrap({'success': true}), throwsFormatException);
    expect(() => AdminPlatformPage.parse({'data': 'unexpected'}), throwsFormatException);
  });

  test('Spanish Mexican interface copy is available for admin screens', () {
    final previous = AppLanguage.locale.value;
    addTearDown(() => AppLanguage.locale.value = previous);
    AppLanguage.locale.value = const Locale('es', 'MX');
    expect(AppLanguage.text('Platform administration'), 'Administración de la plataforma');
    expect(AppLanguage.text('Hide review'), 'Ocultar reseña');
    expect(AppLanguage.text('Create plan'), 'Crear plan');
    AppLanguage.locale.value = const Locale('ar');
    expect(AppLanguage.bilingual('Platform administration', 'إدارة المنصة'), 'إدارة المنصة');
  });
}
