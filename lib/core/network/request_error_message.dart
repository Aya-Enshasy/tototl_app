import 'package:dio/dio.dart';
import 'transient_request_policy.dart';
import '../localization/app_language.dart';

/// Human-readable error without implementation details, HTML, tokens or URLs.
/// The full request diagnostics are printed by ApiClient in debug builds.
class RequestErrorMessage {
  const RequestErrorMessage._();

  static String from(Object error, {String fallback = 'Please try again.'}) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 401) return 'Your session has expired. Please sign in again.';
      if (status == 403 &&
          TransientRequestPolicy.isCloudflareChallenge(error.response?.data)) {
        return 'The server is still checking the connection. '
            'Please check your internet connection.';
      }
      // Use stable server error_code values when available instead of relying
      // on changing / untranslated backend message wording. This also keeps
      // the same behavior across all screens that use RequestErrorMessage.
      final body = error.response?.data;
      final rawErrors = body is Map ? body['errors'] : null;
      final errorCode = rawErrors is Map
          ? rawErrors['error_code']?.toString()
          : null;
      const domainErrors = <String, String>{
        'SUBSCRIPTION_LIMIT_REACHED': 'Subscription limit reached.',
        'SUBSCRIPTION_FEATURE_UNAVAILABLE': 'This feature is not included in your plan.',
        'ACCOUNT_NOT_VERIFIED': 'Your account is awaiting verification.',
        'INVALID_STATUS_TRANSITION': 'This action is not available in the current status.',
        'LEGAL_IDENTITY_NOT_VERIFIED': 'Legal identity verification is required.',
        'PAYMENT_PROVIDER_UNAVAILABLE': 'The payment provider is currently unavailable.',
        'COMPANY_PROFILE_REQUIRES_COMPLETED_CONTRACT':
            'Company details are available after completing a contract.',
      };
      if (errorCode != null && domainErrors.containsKey(errorCode)) {
        return AppLanguage.text(domainErrors[errorCode]!);
      }
      if (status == 403) return AppLanguage.text('You do not have access to this action.');
      if (status == 404) return 'The requested item could not be found.';
      if (status == 429) return 'Too many requests. Please try again shortly.';
      if (status == 500 || status == 502 || status == 503 || status == 504) {
        return 'The server is temporarily unavailable. Please try again.';
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.receiveTimeout ||
          error.type == DioExceptionType.sendTimeout) {
        return 'The server took too long to respond. Please try again.';
      }
      if (error.type == DioExceptionType.connectionError) {
        return 'Could not reach the server. Check your connection and try again.';
      }
      if (body is Map) {
        final raw = body['message'];
        if (raw is String && raw.trim().isNotEmpty &&
            raw.length < 180 && !raw.toLowerCase().contains('<html')) {
          return raw.trim();
        }
      }
      return fallback;
    }
    final raw = error.toString().replaceFirst('Bad state: ', '').trim();
    if (raw.startsWith('DioException') || raw.startsWith('Instance of ') ||
        raw.startsWith('<!') || raw.length > 200) return fallback;
    return raw.isEmpty ? fallback : raw;
  }
}
