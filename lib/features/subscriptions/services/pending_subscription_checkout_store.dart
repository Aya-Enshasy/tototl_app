import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/storage/user_session_storage.dart';

/// Per-account encrypted marker: a timed-out payment POST must not silently
/// create another subscription Checkout session. A Stripe URL is a bearer
/// capability, so it must never appear in logs or analytics.
class PendingSubscriptionCheckoutStore {
  PendingSubscriptionCheckoutStore._();
  static const _secure = FlutterSecureStorage();
  static const _maxAge = Duration(hours: 24);

  static Future<String?> _key(int planId) async {
    final userId = await UserSessionStorage.getUserId();
    return userId == null || userId <= 0 ? null :
        'tototl_subscription_checkout_v1_${userId}_$planId';
  }

  static Future<void> markStarted(int planId) => _write(planId, null);
  static Future<void> saveUri(int planId, Uri uri) => _write(planId, uri);

  static Future<void> _write(int planId, Uri? uri) async {
    final key = await _key(planId);
    if (key == null) throw StateError('Account session unavailable.');
    await _secure.write(key: key, value: jsonEncode({
      'uri': uri?.toString(),
      'saved_at': DateTime.now().toUtc().toIso8601String(),
    }));
  }

  static Future<PendingSubscriptionCheckout?> read(int planId) async {
    final key = await _key(planId);
    if (key == null) return null;
    try {
      final raw = await _secure.read(key: key);
      if (raw == null) return null;
      final json = jsonDecode(raw);
      if (json is! Map) return null;
      final at = DateTime.tryParse('${json['saved_at']}');
      if (at == null || at.isAfter(DateTime.now().toUtc()) ||
          DateTime.now().toUtc().difference(at.toUtc()) > _maxAge) {
        await _secure.delete(key: key);
        return null;
      }
      final url = json['uri'];
      final uri = url is String ? Uri.tryParse(url) : null;
      return PendingSubscriptionCheckout(uri);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear(int planId) async {
    final key = await _key(planId);
    if (key != null) await _secure.delete(key: key);
  }
}

class PendingSubscriptionCheckout {
  const PendingSubscriptionCheckout(this.uri);
  final Uri? uri;
}
