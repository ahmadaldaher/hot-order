import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String errorMessage(Object error) {
  if (error is AuthException) {
    return error.message.contains('Invalid login')
        ? 'البريد أو كلمة المرور غير صحيحة'
        : 'تعذر تسجيل الدخول. حاول مرة أخرى';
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
