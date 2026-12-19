import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String errorMessage(Object error) {
  if (error is AuthException) {
    final m = error.message.toLowerCase();
    if (m.contains('invalid login')) {
      return 'البريد أو كلمة المرور غير صحيحة';
    }
    if (m.contains('not confirmed')) {
      return 'البريد غير مؤكَّد. أكّده من لوحة Supabase أو أنشئ الحساب من تبويب المستخدمين';
    }
    if (m.contains('logins are disabled') || m.contains('provider is disabled')) {
      return 'تسجيل الدخول بالبريد معطّل في إعدادات Supabase';
    }
    if (m.contains('banned')) return 'هذا الحساب موقوف';
    if (m.contains('rate limit')) {
      return 'محاولات كثيرة. انتظر بضع دقائق ثم أعد المحاولة';
    }
    return 'تعذر تسجيل الدخول (${error.statusCode ?? 'خطأ'}): ${error.message}';
  }
  if (error is PostgrestException) {
    if (error.code == '23505') return 'هذه القيمة موجودة مسبقاً';
    if (error.code == '23514') return 'قيمة غير صالحة أو عملية غير مسموحة';
    if (error.code == '42501') return 'لا تملك صلاحية هذه العملية';
    // رسائل قاعدة البيانات العربية تُعرض كما هي
    return RegExp(r'[\u0600-\u06FF]').hasMatch(error.message)
        ? error.message
        : 'تعذر تنفيذ العملية (${error.code ?? 'خطأ'})';
  }
  return 'تعذر الاتصال. تحقق من الإنترنت وحاول مرة أخرى';
}

void showError(BuildContext context, Object error) {
  debugPrint('$error');
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(errorMessage(error))),
  );
}
