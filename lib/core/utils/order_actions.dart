import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../errors/error_handler.dart';
import '../widgets/pin_dialog.dart';

bool statusNeedsPin(String role, String status) =>
    role == 'admin' ||
    (role == 'driver' && (status == 'delivered' || status == 'returned'));

// تغيير حالة الطلب عبر دالة الخادم المحمية
Future<bool> changeStatus(
    BuildContext context, String role, String orderId, String status) async {
  final params = {'p_order': orderId, 'p_status': status};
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
