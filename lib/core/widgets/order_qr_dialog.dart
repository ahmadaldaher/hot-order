import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import '../config/env.dart';

String _baseUrl() {
  if (Env.appUrl.isNotEmpty) {
    return Env.appUrl.endsWith('/') ? Env.appUrl : '${Env.appUrl}/';
  }
  try {
    final b = Uri.base;
    return '${b.origin}${b.path}';
  } catch (_) {
    return '';
  }
}

// الرابط الذي يفتح الطلب مباشرة عند مسح الرمز بأي كاميرا
String orderLink(String code) => '${_baseUrl()}#/order/${Uri.encodeComponent(code)}';

void showOrderQr(BuildContext context, String code) {
  showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
        scrollable: true,
      title: SelectableText(code, textDirection: TextDirection.ltr),
      content: SizedBox(
        width: 260,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          QrImageView(
              data: orderLink(code),
              size: 220,
              backgroundColor: Colors.white,
              padding: const EdgeInsets.all(12)),
          const SizedBox(height: 8),
          const Text('امسح الرمز بكاميرا الهاتف لفتح الطلب وتغيير حالته',
              textAlign: TextAlign.center),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Text('إغلاق')),
      ],
    ),
  );
}

// فتح طلب بكتابة رمزه (بديل عن المسح)
Future<void> openOrderByCode(BuildContext context) async {
  final controller = TextEditingController();
  final code = await showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
        scrollable: true,
      title: const Text('فتح طلب برمزه'),
      content: TextField(
        controller: controller,
        autofocus: true,
        textDirection: TextDirection.ltr,
        decoration: const InputDecoration(hintText: 'HO-2026-000000'),
        onSubmitted: (v) => Navigator.pop(c, v),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c), child: const Text('إلغاء')),
        FilledButton(
            onPressed: () => Navigator.pop(c, controller.text),
            child: const Text('فتح')),
      ],
    ),
  );
  controller.dispose();
  final clean = (code ?? '').trim().toUpperCase();
  if (clean.isNotEmpty && context.mounted) {
    context.push('/order/${Uri.encodeComponent(clean)}');
  }
}
