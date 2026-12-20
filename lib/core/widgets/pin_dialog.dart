import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../features/merchant/screens/new_order_screen.dart' show latinDigits;
import '../errors/error_handler.dart';

void _toast(BuildContext c, String m) {
  if (c.mounted) {
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));
  }
}

Future<List<String>?> _pinForm(
    BuildContext context, String title, List<String> labels) async {
  final controllers = [for (final _ in labels) TextEditingController()];
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 0; i < labels.length; i++)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: controllers[i],
              obscureText: true,
              keyboardType: TextInputType.number,
              maxLength: 8,
              autofocus: i == 0,
              textDirection: TextDirection.ltr,
              decoration:
                  InputDecoration(labelText: labels[i], counterText: ''),
              onSubmitted:
                  i == labels.length - 1 ? (_) => Navigator.pop(c, true) : null,
            ),
          ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('إلغاء')),
        FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('تأكيد')),
      ],
    ),
  );
  final values = [for (final c in controllers) latinDigits(c.text.trim())];
  for (final c in controllers) {
    c.dispose();
  }
  return ok == true ? values : null;
}

// إنشاء رمز PIN أو تغييره
Future<bool> showPinSetup(BuildContext context, {bool firstTime = false}) async {
  final db = Supabase.instance.client;
  try {
    final has = firstTime ? false : (await db.rpc('has_my_pin')) == true;
    if (!context.mounted) return false;
    final v = await _pinForm(
      context,
      has ? 'تغيير رمز PIN' : 'إنشاء رمز PIN',
      has
          ? ['الرمز الحالي', 'الرمز الجديد (4 إلى 8 أرقام)', 'تأكيد الرمز الجديد']
          : ['رمز جديد (4 إلى 8 أرقام)', 'تأكيد الرمز'],
    );
    if (v == null) return false;
    final newPin = has ? v[1] : v[0];
    final confirm = has ? v[2] : v[1];
    if (newPin != confirm) {
      _toast(context, 'الرمزان غير متطابقين');
      return false;
    }
    final res = await db.rpc('set_my_pin',
        params: {'p_new': newPin, if (has) 'p_old': v[0]});
    if (res is Map && res['ok'] == true) {
      _toast(context, 'تم حفظ رمز PIN');
      return true;
    }
    _toast(context, res is Map ? '${res['error'] ?? 'تعذر حفظ الرمز'}' : 'تعذر حفظ الرمز');
    return false;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

Future<bool> ensureMyPin(BuildContext context) async {
  final has = await Supabase.instance.client.rpc('has_my_pin');
  if (has == true) return true;
  if (!context.mounted) return false;
  return showPinSetup(context, firstTime: true);
}

// تنفيذ عملية حساسة: يطلب PIN، ويرسله للخادم الذي يتحقق منه
Future<bool> runSensitive(
    BuildContext context, String fn, Map<String, dynamic> params,
    {String title = 'أدخل رمز PIN للتأكيد'}) async {
  try {
    if (!await ensureMyPin(context)) return false;
    if (!context.mounted) return false;
    final v = await _pinForm(context, title, ['رمز PIN']);
    if (v == null) return false;
    final res = await Supabase.instance.client
        .rpc(fn, params: {...params, 'p_pin': v.first});
    if (res is Map && res['ok'] == true) return true;
    _toast(context, res is Map ? '${res['error'] ?? 'تعذر تنفيذ العملية'}' : 'تعذر تنفيذ العملية');
    return false;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

Future<String?> askPin(BuildContext context,
    {String title = 'أدخل رمز PIN للتأكيد'}) async {
  if (!await ensureMyPin(context)) return null;
  if (!context.mounted) return null;
  final v = await _pinForm(context, title, ['رمز PIN']);
  return v?.first;
}
