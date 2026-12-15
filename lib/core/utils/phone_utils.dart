import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

String normalizeSyrianPhone(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var s = input.split('').map((c) {
    final i = arabic.indexOf(c);
    return i < 0 ? c : '$i';
  }).join();
  s = s.replaceAll(RegExp(r'[^0-9]'), '');
  if (s.startsWith('00')) s = s.substring(2);
  if (s.startsWith('09')) return '963${s.substring(1)}';
  if (s.startsWith('9') && s.length == 9) return '963$s';
  return s;
}

String orderMessage(String recipientName, String trackingCode) =>
    'مرحباً $recipientName، بخصوص طردك من HOT ORDER برمز التتبع $trackingCode';

Future<void> _open(BuildContext context, Uri uri) async {
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) throw Exception('launch failed');
  } catch (e) {
    debugPrint('$e');
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تعذر فتح الاتصال أو واتساب')),
    );
  }
}

Future<void> callPhone(BuildContext context, String phone) => _open(
    context, Uri(scheme: 'tel', path: '+${normalizeSyrianPhone(phone)}'));

Future<void> openWhatsApp(BuildContext context, String phone, String message) =>
    _open(
        context,
        Uri.parse('https://wa.me/${normalizeSyrianPhone(phone)}'
            '?text=${Uri.encodeComponent(message)}'));
