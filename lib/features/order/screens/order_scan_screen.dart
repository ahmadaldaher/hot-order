import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/utils/order_actions.dart';
import '../../../core/utils/status_flow.dart';
import '../../../core/widgets/order_card.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../shared/models/order.dart';
import '../../../shared/models/profile.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/screens/login_screen.dart';

// الشاشة التي تُفتح عند مسح رمز QR الخاص بالطلب
class OrderScanScreen extends ConsumerStatefulWidget {
  const OrderScanScreen({super.key, required this.code});
  final String code;

  @override
  ConsumerState<OrderScanScreen> createState() => _OrderScanScreenState();
}

class _OrderScanScreenState extends ConsumerState<OrderScanScreen> {
  final _db = Supabase.instance.client;
  Future<Map<String, dynamic>?>? _future;

  Future<Map<String, dynamic>?> _load() async {
    final row = await _db
        .from('orders')
        .select()
        .eq('tracking_code', widget.code.trim().toUpperCase())
        .maybeSingle();
    if (row == null) return null;
    final logs = await _db
        .from('order_logs')
        .select()
        .eq('order_id', row['id'])
        .order('changed_at');
    return {...row, '_logs': logs};
  }

  Future<void> _set(Order order, String status, String label, String role) async {
    if (const ['delivered', 'returned', 'cancelled'].contains(status)) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
        scrollable: true,
          title: Text('تأكيد: $label'),
          content: Text(order.text('tracking_code')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('تراجع')),
            TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(label)),
          ],
        ),
      );
      if (yes != true) return;
    }
    if (!mounted) return;
    final ok = await changeStatus(context, role, order.id, status);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('تم تحديث الحالة: ${orderStatuses[status]?.$1 ?? status}')));
      setState(() => _future = _load());
    }
  }

  Widget _message(String text, {VoidCallback? retry}) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center),
            if (retry != null)
              TextButton(onPressed: retry, child: const Text('إعادة المحاولة')),
          ]),
        ),
      );

  Widget _order(Profile p) => FutureBuilder<Map<String, dynamic>?>(
        future: _future ??= _load(),
        builder: (_, snap) {
          if (snap.hasError) {
            return _message(errorMessage(snap.error!),
                retry: () => setState(() => _future = _load()));
          }
          if (snap.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.data == null) {
            return _message('الطلب غير موجود أو لا تملك صلاحية عليه');
          }
          final order = Order(snap.data!);
          final steps = stepsFor(p.role, order.status);
          return CenteredBody(children: [
            OrderCard(order: order, showMerchant: p.role != 'merchant'),
            Text('تغيير الحالة',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (steps.isEmpty)
              const Text('لا توجد إجراءات متاحة لك على هذا الطلب الآن'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (status, label) in steps)
                FilledButton.tonal(
                    onPressed: () => _set(order, status, label, p.role),
                    child: Text(label)),
            ]),
            const SizedBox(height: 12),
            ExpansionTile(
              title: const Text('سجل الحالات'),
              children: [
                for (final l in (snap.data!['_logs'] as List))
                  ListTile(
                    dense: true,
                    title: Text(orderStatuses['${l['new_status']}']?.$1 ??
                        '${l['new_status']}'),
                    subtitle: Text(DateFormat('yyyy/MM/dd HH:mm')
                        .format(DateTime.parse('${l['changed_at']}').toLocal())),
                  ),
              ],
            ),
          ]);
        },
      );

  @override
  Widget build(BuildContext context) {
    if (ref.watch(userIdProvider) == null) {
      _future = null;
      return const LoginScreen();
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.code, textDirection: TextDirection.ltr),
        leading: IconButton(
            tooltip: 'الرئيسية',
            onPressed: () => context.go('/'),
            icon: const Icon(Icons.home)),
      ),
      body: ref.watch(profileProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => _message(errorMessage(e),
                retry: () => ref.invalidate(profileProvider)),
            data: (p) => p == null || !p.isActive
                ? _message('حسابك بانتظار تفعيل الإدارة')
                : _order(p),
          ),
    );
  }
}
