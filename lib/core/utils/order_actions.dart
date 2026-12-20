import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../errors/error_handler.dart';
import '../widgets/pin_dialog.dart';

bool statusNeedsPin(String role, String status) =>
    role == 'admin' ||
    (role == 'driver' && (status == 'delivered' || status == 'returned'));

// تغيير حالة الطلب عبر دالة الخادم المحمية (PIN، ورمز العميل عند تفعيله)
Future<bool> changeStatus(
    BuildContext context, String role, String orderId, String status) async {
  final params = <String, dynamic>{'p_order': orderId, 'p_status': status};
  if (role == 'driver' && status == 'delivered') {
    try {
      final s = await Supabase.instance.client
          .from('app_settings')
          .select('value')
          .eq('key', 'require_delivery_code')
          .maybeSingle();
      if (s?['value'] == true) {
        if (!context.mounted) return false;
        final code = await askDeliveryCode(context);
        if (code == null) return false;
        params['p_code'] = code;
      }
    } catch (e) {
      if (context.mounted) showError(context, e);
      return false;
    }
  }
  if (!context.mounted) return false;
  if (statusNeedsPin(role, status)) {
    return runSensitive(context, 'set_order_status', params);
  }
  try {
    final res =
        await Supabase.instance.client.rpc('set_order_status', params: params);
    return res is Map && res['ok'] == true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}
