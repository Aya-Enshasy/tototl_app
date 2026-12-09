import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'generated_ui_translations.dart';
import 'supplemental_mexican_spanish.dart';

class AppLanguage {
  AppLanguage._();

  static final ValueNotifier<Locale> locale = ValueNotifier(const Locale('en'));
  static const supportedCodes = ['en', 'ar', 'es'];

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('app_language') ?? 'en';
    locale.value = saved == 'de' ? const Locale('es', 'MX') : (saved == 'es' || saved == 'es-MX' ? const Locale('es', 'MX') : Locale(supportedCodes.contains(saved) ? saved : 'en'));
  }

  static Future<void> set(String code) async {
    final safeCode = supportedCodes.contains(code) ? code : 'en';
    locale.value = safeCode == 'es' ? const Locale('es', 'MX') : Locale(safeCode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('app_language', safeCode);
  }

  /// Translates older screens whose copy was originally available in two
  /// languages. The Mexican Spanish branch always translates the English
  /// source; it never shows the Arabic source as a fallback.
  static String bilingual(String english, String arabic) {
    switch (locale.value.languageCode) {
      case 'ar': return arabic;
      case 'es': return text(english);
      default: return english;
    }
  }

  static String t(String key) => _values[locale.value.languageCode]?[key] ??
      _values['en']![key] ??
      key;

  /// Translates static interface copy while retaining English as the source
  /// language and a safe fallback for content received from the server.
  static String text(String source) {
    final code = locale.value.languageCode;
    if (source.trim().isEmpty) return source;

    // Friendly labels for backend capability enum values. This is display-only;
    // multipart form and query values are always handled by DroneCapabilities.
    const capabilityNames = <String, String>{
      'thermal': 'Thermal Camera',
      'laser': 'Laser',
      'night_vision': 'Night Vision',
      'lidar': 'LiDAR',
      'radar': 'Radar',
      'imaging': 'Imaging',
      'rtk': 'RTK',
      'zoom': 'Zoom',
      'other': 'Other',
    };
    final readable = capabilityNames[source] ?? source;
    if (code == 'en') return readable;

    final exact = generatedUiTranslations[code]?[readable] ??
        (code == 'es' ? supplementalMexicanSpanish[readable] : null);
    if (exact != null) return exact;

    // Small dynamic UI patterns used by registration pickers/progress labels.
    final years = RegExp(r'^(\d+) years?$').firstMatch(source);
    if (years != null) {
      final n = years.group(1)!;
      if (code == 'ar') return '$n سنة';
      if (code == 'es') return '$n ${n == '1' ? 'año' : 'años'}';
    }

    final selected = RegExp(r'^(\d+) selected$', caseSensitive: false).firstMatch(source);
    if (selected != null) {
      final n = selected.group(1)!;
      if (code == 'ar') return 'تم اختيار $n';
      if (code == 'es') return '$n seleccionados';
    }

    final cities = RegExp(r'^(\d+) cities$', caseSensitive: false).firstMatch(source);
    if (cities != null) {
      final n = cities.group(1)!;
      if (code == 'ar') return '$n مدينة';
      if (code == 'es') return '$n ciudades';
    }

    final upload = RegExp(r'^Uploading (\d+)%$').firstMatch(source);
    if (upload != null) {
      final n = upload.group(1)!;
      if (code == 'ar') return 'جارٍ الرفع $n%';
      if (code == 'es') return 'Subiendo $n%';
    }

    final jobsFound = RegExp(r'^(\d+) jobs found$').firstMatch(source);
    if (jobsFound != null) {
      final n = jobsFound.group(1)!;
      if (code == 'ar') return 'تم العثور على $n وظيفة';
      if (code == 'es') return 'Se encontraron $n trabajos';
    }

    final jobPostingLimit = RegExp(r'^Job postings: (.+)$').firstMatch(source);
    if (jobPostingLimit != null) {
      if (code == 'ar') return 'الوظائف المنشورة: ${jobPostingLimit.group(1)}';
      if (code == 'es') return 'Ofertas publicadas: ${jobPostingLimit.group(1)}';
    }

    final pilotApplications = RegExp(r'^Pilot applications: (.+)$').firstMatch(source);
    if (pilotApplications != null) {
      if (code == 'ar') return 'طلبات الطيار: ${pilotApplications.group(1)}';
      if (code == 'es') return 'Solicitudes de pilotos: ${pilotApplications.group(1)}';
    }

    final currentStatus = RegExp(r'^Status: (.+)$').firstMatch(source);
    if (currentStatus != null) {
      if (code == 'ar') return 'الحالة: ${currentStatus.group(1)}';
      if (code == 'es') return 'Estado: ${currentStatus.group(1)}';
    }

    // Dynamic server-backed labels must keep identifiers and amounts exactly
    // as supplied; translate *only* the human-readable prefix and suffix.
    final patterns = <(RegExp, String Function(Match))>[
      (RegExp(r'^Application for Job #(\d+)$'), (m) => code == 'ar' ? 'طلب لوظيفة رقم ${m[1]}' : 'Solicitud para la oferta n.º ${m[1]}'),
      (RegExp(r'^(\d+) total applications?$'), (m) => code == 'ar' ? 'إجمالي الطلبات: ${m[1]}' : 'Solicitudes en total: ${m[1]}'),
      (RegExp(r'^If an account exists for\n(.+)\nwe’ve sent password reset instructions.$', dotAll: true),
          (m) => code == 'ar'
            ? 'إذا كان هناك حساب مرتبط بالبريد ${m[1]}، فقد أرسلنا تعليمات إعادة تعيين كلمة المرور.'
            : 'Si hay una cuenta asociada a ${m[1]}, enviamos las instrucciones para restablecer la contraseña.'),
      (RegExp(r'^This will permanently remove (.+) from your profile.$'), (m) => code == 'ar'
            ? 'سيؤدي ذلك إلى إزالة ${m[1]} نهائيًا من ملفك.'
            : 'Esto eliminará permanentemente ${m[1]} de tu perfil.'),
      (RegExp(r'^Cancel "(.+)" permanently\? This keeps the job in history as Cancelled.$'), (m) => code == 'ar'
            ? 'هل تريد إلغاء «${m[1]}» نهائيًا؟ ستبقى الوظيفة في السجل بحالة ملغاة.'
            : '¿Cancelar «${m[1]}» definitivamente? La oferta permanecerá en el historial como cancelada.'),
      (RegExp(r'^Funding queue (\d+)\s*·\s*Compliance records (\d+)$'), (m) => code == 'ar'
            ? 'بانتظار التمويل: ${m[1]} · سجلات الامتثال: ${m[2]}'
            : 'Pendientes de financiamiento: ${m[1]} · Registros de cumplimiento: ${m[2]}'),
      (RegExp(r'^Remove "(.+)" from the company profile\?$'), (m) => code == 'ar'
            ? 'هل تريد إزالة «${m[1]}» من ملف الشركة؟'
            : '¿Quitar «${m[1]}» del perfil de la empresa?'),
      (RegExp(r'^Submitted (.+)$'), (m) => code == 'ar'
            ? 'تم التسليم ${m[1]}'
            : 'Entregado: ${m[1]}'),
      (RegExp(r'^Applied (.+)$'), (m) => code == 'ar'
            ? 'تم التقديم ${m[1]}'
            : 'Solicitud enviada: ${m[1]}'),
      (RegExp(r'^This job is (.+)\.$'), (m) => code == 'ar'
            ? 'حالة الوظيفة: ${m[1]}.'
            : 'Estado de la oferta: ${m[1]}.'),
      (RegExp(r'^Contract #(\d+)$'), (m) => code == 'ar' ? 'عقد رقم ${m[1]}' : 'Contrato n.º ${m[1]}'),
      (RegExp(r'^Application #(\d+)$'), (m) => code == 'ar' ? 'طلب رقم ${m[1]}' : 'Solicitud n.º ${m[1]}'),
      (RegExp(r'^Pilot #(\d+)$'), (m) => code == 'ar' ? 'الطيار رقم ${m[1]}' : 'Piloto n.º ${m[1]}'),
      (RegExp(r'^Admin #(\d+)$'), (m) => code == 'ar' ? 'المسؤول رقم ${m[1]}' : 'Administrador n.º ${m[1]}'),
      (RegExp(r'^Round (\d+)$'), (m) => code == 'ar' ? 'الجولة ${m[1]}' : 'Ronda ${m[1]}'),
      (RegExp(r'^Amount in (.+)$'), (m) => code == 'ar' ? 'المبلغ بعملة ${m[1]}' : 'Monto en ${m[1]}'),
      (RegExp(r'^View all (\d+)$'), (m) => code == 'ar' ? 'عرض الكل (${m[1]})' : 'Ver los ${m[1]}'),
      (RegExp(r'^Funded (.+)$'), (m) => code == 'ar' ? 'تمويل بقيمة ${m[1]}' : 'Financiado: ${m[1]}'),
      (RegExp(r'^Funding queue (\d+)$'), (m) => code == 'ar' ? 'عقود بانتظار التمويل: ${m[1]}' : 'Pendientes de financiamiento: ${m[1]}'),
      (RegExp(r'^(\d+) pending$'), (m) => code == 'ar' ? '${m[1]} قيد الانتظار' : '${m[1]} pendientes'),
      (RegExp(r'^(\d+) total$'), (m) => code == 'ar' ? 'المجموع ${m[1]}' : '${m[1]} en total'),
      (RegExp(r'^Company budget: (.+)$'), (m) => code == 'ar' ? 'ميزانية الشركة: ${m[1]}' : 'Presupuesto de la empresa: ${m[1]}'),
      (RegExp(r'^With (.+)$'), (m) => code == 'ar' ? 'مع ${m[1]}' : 'Con ${m[1]}'),
      (RegExp(r'^Some accounts could not be loaded: (.+)$', dotAll: true), (m) => code == 'ar' ? 'تعذّر تحميل بعض الحسابات: ${m[1]}' : 'No se pudieron cargar algunas cuentas: ${m[1]}'),
      (RegExp(r'^Unable to display this PDF: (.+)$', dotAll: true), (m) => code == 'ar' ? 'تعذّر عرض ملف PDF: ${m[1]}' : 'No se pudo mostrar el PDF: ${m[1]}'),
    ];
    for (final (pattern, translate) in patterns) {
      final match = pattern.firstMatch(readable);
      if (match != null) return translate(match);
    }
    return readable;
  }

  static const _values = {
    'en': {
      'settings': 'Settings', 'profile': 'Profile', 'updateProfile': 'Update profile',
      'notifications': 'Notifications', 'jobUpdates': 'Job recommendations',
      'applicationUpdates': 'Application updates', 'emailUpdates': 'Email updates',
      'account': 'Account', 'changePassword': 'Change password', 'privacy': 'Privacy controls',
      'language': 'Language', 'about': 'About', 'saveChanges': 'Save changes',
      'saved': 'Changes saved successfully', 'currentPassword': 'Current password',
      'newPassword': 'New password', 'confirmPassword': 'Confirm new password',
      'passwordChanged': 'Password changed successfully', 'personalInfo': 'Personal information',
      'fullName': 'Full name', 'email': 'Email', 'phone': 'Phone', 'location': 'Location',
      'appLanguage': 'App language', 'selectLanguage': 'Select your preferred language',
      'privacyText': 'Manage how your profile and information are shared.',
      'publicProfile': 'Public profile', 'showEmail': 'Show email address',
      'aboutText': 'TOTOTL INTGRX connects skilled drone pilots with companies that need reliable aerial services.',
      'version': 'Version', 'back': 'Back', 'security': 'Password & security',
    },
    'ar': {
      'settings': 'الإعدادات', 'profile': 'الملف الشخصي', 'updateProfile': 'تعديل الملف الشخصي',
      'notifications': 'الإشعارات', 'jobUpdates': 'توصيات الوظائف', 'applicationUpdates': 'تحديثات الطلبات',
      'emailUpdates': 'تحديثات البريد الإلكتروني', 'account': 'الحساب', 'changePassword': 'تغيير كلمة المرور',
      'privacy': 'الخصوصية', 'language': 'اللغة', 'about': 'حول التطبيق', 'saveChanges': 'حفظ التغييرات',
      'saved': 'تم حفظ التغييرات بنجاح', 'currentPassword': 'كلمة المرور الحالية',
      'newPassword': 'كلمة المرور الجديدة', 'confirmPassword': 'تأكيد كلمة المرور الجديدة',
      'passwordChanged': 'تم تغيير كلمة المرور بنجاح', 'personalInfo': 'المعلومات الشخصية',
      'fullName': 'الاسم الكامل', 'email': 'البريد الإلكتروني', 'phone': 'رقم الهاتف', 'location': 'الموقع',
      'appLanguage': 'لغة التطبيق', 'selectLanguage': 'اختر لغتك المفضلة',
      'privacyText': 'تحكم في كيفية مشاركة ملفك الشخصي ومعلوماتك.', 'publicProfile': 'ملف شخصي عام',
      'showEmail': 'إظهار عنوان البريد الإلكتروني',
      'aboutText': 'توتوتل إنتجركس تربط طياري الدرون المحترفين بالشركات التي تحتاج إلى خدمات جوية موثوقة.',
      'version': 'الإصدار', 'back': 'رجوع', 'security': 'كلمة المرور والأمان',
    },
    'es': {
      'settings': 'Configuración', 'profile': 'Perfil', 'updateProfile': 'Editar perfil',
      'notifications': 'Notificaciones', 'jobUpdates': 'Recomendaciones de trabajo',
      'applicationUpdates': 'Actualizaciones de solicitudes',
      'emailUpdates': 'Novedades por correo', 'account': 'Cuenta',
      'changePassword': 'Cambiar contraseña', 'privacy': 'Privacidad',
      'language': 'Idioma', 'about': 'Acerca de', 'saveChanges': 'Guardar cambios',
      'saved': 'Cambios guardados correctamente', 'currentPassword': 'Contraseña actual',
      'newPassword': 'Nueva contraseña', 'confirmPassword': 'Confirmar nueva contraseña',
      'passwordChanged': 'Contraseña cambiada correctamente',
      'personalInfo': 'Información personal', 'fullName': 'Nombre completo',
      'email': 'Correo electrónico', 'phone': 'Teléfono', 'location': 'Ubicación',
      'appLanguage': 'Idioma de la aplicación',
      'selectLanguage': 'Selecciona el idioma que prefieras',
      'privacyText': 'Controla cómo se comparte tu perfil e información.',
      'publicProfile': 'Perfil público', 'showEmail': 'Mostrar correo electrónico',
      'aboutText': 'TOTOTL INTGRX conecta pilotos de drones profesionales con empresas que necesitan servicios aéreos confiables.',
      'version': 'Versión', 'back': 'Volver', 'security': 'Contraseña y seguridad',
    },
  };
}
