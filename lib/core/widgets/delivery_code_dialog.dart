import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../shared/models/order.dart';
import '../errors/error_handler.dart';
import '../utils/phone_utils.dart';

// يعرض رمز تأكيد التسليم للمدير ليرسله للعميل (لا يراه المندوب)
Future<void> showDeliveryCode(BuildContext context, Order order) async {
  try {
    final db = Supabase.instance.client;
    final row = await db
        .from('order_delivery_codes')
        .select('code')
        .eq('order_id', order.id)
        .maybeSingle();
    final setting = await db
        .from('app_settings')
        .select('value')
        .eq('key', 'require_delivery_code')
        .maybeSingle();
    if (!context.mounted) return;
    final code = row?['code'] as String?;
    final enabled = setting?['value'] == true;
    final message = 'مرحباً ${order.text('customer_name')}، رمز تأكيد استلام طردك '
        '(${order.text('tracking_code')}) هو: $code\n'
        'سلّمه للمندوب عند الاستلام فقط، ولا تعطه لأحد قبل ذلك.';
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('رمز تأكيد التسليم'),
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
          const Text('أرسله إلى العميل ليعطيه للمندوب عند الاستلام. لا تُعطه للمندوب.',
              textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton(
              onPressed: code == null
                  ? null
                  : () => Clipboard.setData(ClipboardData(text: code)),
              child: const Text('نسخ')),
          TextButton(
              onPressed: code == null
                  ? null
                  : () => openWhatsApp(
                      context, order.text('customer_phone_whatsapp'), message),
              child: const Text('إرسال للعميل')),
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
        ],
      ),
    );
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}
