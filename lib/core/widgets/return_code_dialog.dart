import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../shared/models/order.dart';
import '../errors/error_handler.dart';
import '../utils/phone_utils.dart';

// يعرض رمز تسليم المرتجع للمدير ليرسله إلى مسؤول المرتجعات
Future<void> showReturnCode(BuildContext context, Order order) async {
  try {
    final db = Supabase.instance.client;
    final row = await db
        .from('order_delivery_codes')
        .select('return_code')
        .eq('order_id', order.id)
        .maybeSingle();
    final phoneRow = await db
        .from('app_settings')
        .select('value')
        .eq('key', 'returns_officer_phone')
        .maybeSingle();
    final enabled = (await db
            .from('app_settings')
            .select('value')
            .eq('key', 'require_return_code')
            .maybeSingle())?['value'] ==
        true;
    if (!context.mounted) return;
    final code = row?['return_code'] as String?;
    final phone = '${phoneRow?['value'] ?? ''}'.trim();
    final message = 'رمز تأكيد استلام المرتجع (${order.text('tracking_code')}) '
        'من المندوب هو: $code\n'
        'أعطه للمندوب عند استلامك الطرد فقط، ولا تعطه قبل أن يسلّمك إياه.';
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('رمز تسليم المرتجع'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (!enabled)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('هذه الميزة معطّلة حالياً. فعّلها من تبويب الإعدادات.',
                  textAlign: TextAlign.center),
            ),
          SelectableText(code ?? '—',
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                  fontSize: 34, fontWeight: FontWeight.w800, letterSpacing: 4)),
          const SizedBox(height: 8),
          Text(
              phone.isEmpty
                  ? 'لم يُحدَّد رقم واتساب مسؤول المرتجعات. أضفه من الإعدادات.'
                  : 'يُرسل إلى: $phone',
              textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton(
              onPressed: code == null
                  ? null
                  : () => Clipboard.setData(ClipboardData(text: code)),
              child: const Text('نسخ')),
          TextButton(
              onPressed: code == null || phone.isEmpty
                  ? null
                  : () => openWhatsApp(context, phone, message),
              child: const Text('إرسال للمسؤول')),
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
        ],
      ),
    );
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
