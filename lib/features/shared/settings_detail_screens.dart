import 'package:tototl_app/core/localization/localized_text.dart';
import 'package:flutter/material.dart';
import '../../core/network/api_client.dart';
import '../notifications/services/notification_preferences_service.dart';
import 'package:tototl_app/features/company/screens/profile/company_edit_profile_screen.dart';
import 'package:tototl_app/features/pilot/screens/profile/pilot_edit_profile_screen.dart';
import 'package:tototl_app/features/auth/screens/forgot_password/forgot_password_screen.dart';
import 'package:tototl_app/features/auth/controllers/auth_controller.dart';
import 'package:tototl_app/features/auth/services/auth_service.dart';

import '../../core/localization/app_language.dart';
import '../../core/theme/app_colors.dart';

String tr(String key) => AppLanguage.t(key);

// ============================================================================
// SETTINGS PAGE
// ============================================================================

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(AppLanguage.text(
          title),
          style: const TextStyle(
            color: AppColors.navy,
            fontWeight: FontWeight.w800,
            fontSize: 16,
          ),
        ),
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            size: 18,
          ),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: child,
      ),
    );
  }
}

// ============================================================================
// UPDATE PROFILE SCREEN
// ============================================================================

/// Compatibility route: use the real role-specific API editor.
/// Never show fabricated user data or claim that an unsent form was saved.
class UpdateProfileScreen extends StatelessWidget {
  const UpdateProfileScreen({super.key, required this.isCompany});
  final bool isCompany;

  @override
  Widget build(BuildContext context) => isCompany
      ? const CompanyEditProfileScreen()
      : const PilotEditProfileScreen();
}

// ============================================================================
// CHANGE PASSWORD SCREEN
// ============================================================================

/// There is no current-password update endpoint in the supplied OpenAPI.
/// The supported recovery flow sends a reset email; it does not claim success
/// until the backend confirms the request. Never display fake password changes.
class ChangePasswordScreen extends StatelessWidget {
  const ChangePasswordScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLanguage.text;
    return SettingsPage(
      title: AppLanguage.t('changePassword'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.lock_reset_outlined, size: 52, color: AppColors.primary),
            const SizedBox(height: 18),
            Text(t('Password reset'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(t('You can securely request a password reset link by email.'),
              textAlign: TextAlign.center),
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => ForgotPasswordScreen(
                  authController: AuthController(AuthService(ApiClient())),
                ),
              )),
              icon: const Icon(Icons.email_outlined),
              label: Text(t('Send password reset email')),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// LANGUAGE SCREEN
// ============================================================================

class LanguageScreen extends StatelessWidget {
  const LanguageScreen({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Locale>(
      valueListenable: AppLanguage.locale,
      builder: (
          _,
          locale,
          __,
          ) {
        return SettingsPage(
          title: tr('language'),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              _Card(
                child: Column(
                  crossAxisAlignment:
                  CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('appLanguage'),
                      style: _heading,
                    ),

                    const SizedBox(height: 5),

                    Text(
                      tr('selectLanguage'),
                      style: const TextStyle(
                        color: AppColors.grey,
                        fontSize: 12.5,
                      ),
                    ),

                    const SizedBox(height: 10),

                    ...const [
                      (
                      'en',
                      'English',
                      '🇬🇧',
                      ),
                      (
                      'ar',
                      'العربية',
                      '🇵🇸',
                      ),
                      (
                      'es',
                      'Español (México)',
                      '🇲🇽',
                      ),
                    ].map(
                          (item) {
                        return RadioListTile<String>(
                          contentPadding:
                          EdgeInsets.zero,
                          value: item.$1,
                          groupValue:
                          locale.languageCode,
                          onChanged: (value) {
                            if (value != null) {
                              AppLanguage.set(
                                value,
                              );
                            }
                          },
                          title: Text(
                            item.$2,
                            style: const TextStyle(
                              color:
                              AppColors.navy,
                              fontWeight:
                              FontWeight.w700,
                            ),
                          ),
                          secondary: Text(
                            item.$3,
                            style: const TextStyle(
                              fontSize: 16,
                            ),
                          ),
                          activeColor:
                          AppColors.primary,
                        );
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

// ============================================================================
// PRIVACY SCREEN
// ============================================================================

class PrivacyScreen extends StatefulWidget {
  const PrivacyScreen({
    super.key,
  });

  @override
  State<PrivacyScreen> createState() =>
      _PrivacyScreenState();
}

class _PrivacyScreenState
    extends State<PrivacyScreen> {
  bool publicProfile = true;
  bool showEmail = false;

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: tr('privacy'),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Card(
            child: Column(
              crossAxisAlignment:
              CrossAxisAlignment.start,
              children: [
                Text(
                  tr('privacyText'),
                  style: const TextStyle(
                    color: AppColors.grey,
                    fontSize: 13,
                    height: 1.45,
                  ),
                ),

                const SizedBox(height: 14),

                _switch(
                  tr('publicProfile'),
                  publicProfile,
                      (value) {
                    setState(() {
                      publicProfile =
                          value;
                    });
                  },
                ),

                const Divider(
                  color:
                  AppColors.cardBorder,
                ),

                _switch(
                  tr('showEmail'),
                  showEmail,
                      (value) {
                    setState(() {
                      showEmail = value;
                    });
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _switch(
      String text,
      bool value,
      ValueChanged<bool> change,
      ) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(
        text,
        style: const TextStyle(
          color: AppColors.navy,
          fontWeight: FontWeight.w700,
        ),
      ),
      value: value,
      activeColor: AppColors.primary,
      onChanged: change,
    );
  }
}

// ============================================================================
// ABOUT SCREEN
// ============================================================================

class AboutScreen extends StatelessWidget {
  const AboutScreen({
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: tr('about'),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _Card(
            child: Column(
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration:
                  const BoxDecoration(
                    color:
                    AppColors.blueBg,
                    shape:
                    BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.flight_rounded,
                    color: AppColors.blue,
                    size: 35,
                  ),
                ),

                const SizedBox(height: 16),

                const LocalizedText(
                  'TOTOTL',
                  style: TextStyle(
                    color: AppColors.navy,
                    fontSize: 16,
                    fontWeight:
                    FontWeight.w900,
                  ),
                ),

                const LocalizedText(
                  'I N T G R X',
                  style: TextStyle(
                    color:
                    AppColors.primary,
                    fontSize: 11,
                    fontWeight:
                    FontWeight.w800,
                    letterSpacing: 3,
                  ),
                ),

                const SizedBox(height: 20),

                Text(
                  tr('aboutText'),
                  textAlign:
                  TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.grey,
                    fontSize: 13.5,
                    height: 1.55,
                  ),
                ),

                const Padding(
                  padding:
                  EdgeInsets.symmetric(
                    vertical: 18,
                  ),
                  child: Divider(
                    color:
                    AppColors.cardBorder,
                  ),
                ),

                Row(
                  mainAxisAlignment:
                  MainAxisAlignment
                      .spaceBetween,
                  children: [
                    Text(
                      tr('version'),
                      style: _label,
                    ),
                    const LocalizedText(
                      '1.0.0',
                      style: TextStyle(
                        color:
                        AppColors.navy,
                        fontWeight:
                        FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}


// ============================================================================
// COMPANY SUBSCRIPTION
// ============================================================================

class CompanySubscriptionScreen extends StatelessWidget {
  const CompanySubscriptionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: 'Subscription',
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 30),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF071A35),
                  Color(0xFF0B4E6E),
                  Color(0xFF0D8AA5),
                ],
              ),
              borderRadius: BorderRadius.circular(21),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF071A35).withOpacity(.10),
                  blurRadius: 24,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(.12),
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: const Icon(
                    Icons.workspace_premium_outlined,
                    color: Colors.white,
                    size: 23,
                  ),
                ),
                const SizedBox(width: 12),
                 Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(AppLanguage.text(
                        'Company Subscription'),
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(AppLanguage.text(
                        'Plan and billing controls will live here.'),
                        style: TextStyle(
                          color: Color(0xFFD7E8EF),
                          fontSize: 11.3,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          _Card(
            child: Column(
              children: const [
                _SettingsInfoRow(
                  icon: Icons.layers_outlined,
                  title: 'Current plan',
                  value: 'Not available from API yet',
                ),
                Divider(color: AppColors.cardBorder),
                _SettingsInfoRow(
                  icon: Icons.autorenew_rounded,
                  title: 'Renewal',
                  value: 'Will appear when billing is connected',
                ),
                Divider(color: AppColors.cardBorder),
                _SettingsInfoRow(
                  icon: Icons.receipt_long_outlined,
                  title: 'Billing history',
                  value: 'No billing API connected yet',
                ),
              ],
            ),
          ),
          const SizedBox(height: 13),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFEAF9FA),
              borderRadius: BorderRadius.circular(17),
              border: Border.all(
                color: const Color(0xFF0FA6B4).withOpacity(.15),
              ),
            ),
            child:  Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: Color(0xFF078B98),
                  size: 18,
                ),
                SizedBox(width: 9),
                Expanded(
                  child: Text(AppLanguage.text(
                    'The interface is ready, but no subscription endpoint is currently connected. No plan, price, or billing status is being fabricated locally.'),
                    style: TextStyle(
                      color: Color(0xFF356475),
                      fontSize: 10.8,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// NOTIFICATION PREFERENCES
// ============================================================================

class NotificationPreferencesScreen extends StatefulWidget {
  const NotificationPreferencesScreen({super.key});

  @override
  State<NotificationPreferencesScreen> createState() =>
      _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState
    extends State<NotificationPreferencesScreen> {
  final NotificationPreferencesService _service =
      NotificationPreferencesService(ApiClient());
  Map<String, bool> _preferences = const {};
  final Set<String> _saving = <String>{};
  bool _loading = true;
  String? _error;

  static const _items = <(String, IconData, String, String)>[
    ('account', Icons.security_outlined, 'Account alerts', 'Account and verification updates'),
    ('jobs', Icons.work_outline_rounded, 'Job alerts', 'Matching and closing jobs'),
    ('applications', Icons.people_alt_outlined, 'Applications', 'Application status and invitations'),
    ('contracts', Icons.assignment_outlined, 'Contracts', 'Contract milestones'),
    ('payments', Icons.payments_outlined, 'Payments', 'Funding and refunds'),
    ('subscriptions', Icons.workspace_premium_outlined, 'Subscriptions', 'Plan and billing updates'),
    ('messages', Icons.chat_bubble_outline_rounded, 'Messages', 'New conversation messages'),
    ('reminders', Icons.alarm_outlined, 'Reminders', 'Upcoming work and deadlines'),
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final result = await _service.load();
      if (mounted) setState(() { _preferences = result; _loading = false; });
    } catch (_) {
      if (mounted) setState(() {
        _error = 'Could not load server notification preferences. Please retry.';
        _loading = false;
      });
    }
  }

  Future<void> _set(String category, bool value) async {
    if (_saving.contains(category)) return;
    setState(() { _saving.add(category); _error = null; });
    try {
      final result = await _service.update(category, value);
      if (mounted) setState(() => _preferences = result);
    } catch (_) {
      if (mounted) setState(() => _error =
          'Could not save this change to the server. Please retry.');
    } finally {
      if (mounted) setState(() => _saving.remove(category));
    }
  }

  @override
  Widget build(BuildContext context) => SettingsPage(
    title: 'Notifications',
    child: _loading
        ? const Center(child: CircularProgressIndicator())
        : ListView(padding: const EdgeInsets.fromLTRB(18, 14, 18, 30), children: [
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ],
          if (_preferences.isNotEmpty) _Card(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Push notification preferences', style:
                  TextStyle(color: AppColors.navy, fontSize: 15,
                      fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              const Text('Saved to your account. In-app notifications remain available when push is off.',
                style: TextStyle(color: AppColors.grey, fontSize: 11)),
              const SizedBox(height: 14),
              for (var i = 0; i < _items.length; i++) ...[
                if (i > 0) const Divider(color: AppColors.cardBorder),
                _NotificationToggle(icon: _items[i].$2,
                  title: _items[i].$3, subtitle: _items[i].$4,
                  value: _preferences[_items[i].$1] ?? true,
                  onChanged: _saving.contains(_items[i].$1)
                      ? null : (value) => _set(_items[i].$1, value)),
              ],
            ],
          )),
        ]),
  );
}

class _NotificationToggle extends StatelessWidget {
  const _NotificationToggle({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppColors.blueBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.blue, size: 17),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppLanguage.text(
                  title),
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 12.3,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(AppLanguage.text(
                  subtitle),
                  style: const TextStyle(
                    color: AppColors.grey,
                    fontSize: 10.4,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          Switch.adaptive(
            value: value,
            activeTrackColor: AppColors.blue,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

class _SettingsInfoRow extends StatelessWidget {
  const _SettingsInfoRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: AppColors.blue, size: 17),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppLanguage.text(
                  title),
                  style: const TextStyle(
                    color: AppColors.navy,
                    fontSize: 12.2,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(AppLanguage.text(
                  value),
                  style: const TextStyle(
                    color: AppColors.grey,
                    fontSize: 10.7,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================================
// SHARED STYLES
// ============================================================================

const _heading = TextStyle(
  color: AppColors.navy,
  fontSize: 16,
  fontWeight: FontWeight.w800,
);

const _label = TextStyle(
  color: AppColors.navy,
  fontSize: 13,
  fontWeight: FontWeight.w700,
);

InputDecoration _decoration(
    IconData icon,
    ) {
  return InputDecoration(
    prefixIcon: Icon(
      icon,
      color: AppColors.grey,
      size: 20,
    ),
    filled: true,
    fillColor: AppColors.background,
    contentPadding:
    const EdgeInsets.symmetric(
      vertical: 15,
      horizontal: 14,
    ),
    border: OutlineInputBorder(
      borderRadius:
      BorderRadius.circular(14),
      borderSide: const BorderSide(
        color: AppColors.border,
      ),
    ),
    enabledBorder:
    OutlineInputBorder(
      borderRadius:
      BorderRadius.circular(14),
      borderSide: const BorderSide(
        color: AppColors.border,
      ),
    ),
    focusedBorder:
    OutlineInputBorder(
      borderRadius:
      BorderRadius.circular(14),
      borderSide: const BorderSide(
        color: AppColors.primary,
      ),
    ),
  );
}

// ============================================================================
// CARD
// ============================================================================

class _Card extends StatelessWidget {
  const _Card({
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius:
        BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.cardBorder,
        ),
      ),
      child: child,
    );
  }
}

// ============================================================================
// SAVE BUTTON
// ============================================================================

class _SaveButton
    extends StatelessWidget {
  const _SaveButton({
    required this.label,
    required this.onTap,
  });

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 53,
      child: ElevatedButton(
        onPressed: onTap,
        style:
        ElevatedButton.styleFrom(
          backgroundColor:
          AppColors.primary,
          foregroundColor:
          Colors.white,
          shape:
          RoundedRectangleBorder(
            borderRadius:
            BorderRadius.circular(
              27,
            ),
          ),
        ),
        child: Text(AppLanguage.text(
          label),
          style: const TextStyle(
            fontWeight:
            FontWeight.w800,
            fontSize: 15,
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// MESSAGE
// ============================================================================

void _message(
    BuildContext context,
    String text,
    ) {
  ScaffoldMessenger.of(context)
      .showSnackBar(
    SnackBar(
      content: Text(text),
      behavior:
      SnackBarBehavior.floating,
    ),
  );
}
