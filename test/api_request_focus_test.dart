import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tototl_app/core/network/api_request_focus.dart';

void main() {
  test('foreground payment pauses only non-essential background paths', () async {
    final focus = ApiRequestFocus.startPayment();
    var released = false;
    final delayed = ApiRequestFocus.waitForBackgroundIfPaying(
        '/api/v1/company/applicants').then((_) => released = true);
    await Future<void>.delayed(Duration.zero);
    expect(released, isFalse);
    await ApiRequestFocus.waitForBackgroundIfPaying(
        '/api/v1/company/contracts/25');
    await ApiRequestFocus.waitForBackgroundIfPaying(
        '/api/v1/company/payments');
    expect(released, isFalse);
    focus.release();
    await delayed;
    expect(released, isTrue);
  });

  test('overlapping payment leases wait until BOTH are released', () async {
    final a = ApiRequestFocus.startPayment();
    final b = ApiRequestFocus.startPayment();
    var done = false;
    final delayed = ApiRequestFocus.waitForBackgroundIfPaying(
        '/messages/conversations').then((_) => done = true);
    a.release();
    await Future<void>.delayed(Duration.zero);
    expect(done, isFalse);
    b.release();
    await delayed;
    expect(done, isTrue);
    b.release(); // releasing twice is safe
  });

  test('payment mutations are never treated as background traffic', () {
    expect(ApiRequestFocus.isBackgroundRead('/company/contracts/25/fund'), isFalse);
    expect(ApiRequestFocus.isBackgroundRead('/company/contracts/25'), isFalse);
    expect(ApiRequestFocus.isBackgroundRead('/company/contracts'), isTrue);
    expect(ApiRequestFocus.isBackgroundRead('/messages/conversations'), isTrue);
  });
}
