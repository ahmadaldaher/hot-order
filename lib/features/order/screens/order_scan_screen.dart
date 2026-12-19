import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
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

  Future<Map<String, dynamic>?> _load() => _db
      .from('orders')
      .select()
      .eq('tracking_code', widget.code.trim().toUpperCase())
      .maybeSingle();

  Future<void> _set(Order order, String status, String label) async {
    if (const ['delivered', 'returned', 'cancelled'].contains(status)) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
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
    try {
      final rows = await _db
          .from('orders')
          .update({'status': status})
          .eq('id', order.id)
          .select();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(rows.isEmpty
              ? 'لا يمكنك تعديل هذا الطلب الآن'
              : 'تم تحديث الحالة: ${orderStatuses[status]?.$1 ?? status}')));
      setState(() => _future = _load());
    } catch (e) {
      if (mounted) showError(context, e);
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
                    onPressed: () => _set(order, status, label),
                    child: Text(label)),
            ]),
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
