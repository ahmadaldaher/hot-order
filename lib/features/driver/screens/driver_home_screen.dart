import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/utils/order_actions.dart';
import '../../../core/utils/status_flow.dart';
import '../../../core/widgets/order_card.dart';
import '../../../core/widgets/order_qr_dialog.dart';
import '../../../core/widgets/pin_dialog.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../shared/models/order.dart';
import '../../../shared/models/profile.dart';
import '../../auth/screens/auth_gate.dart';

const _activeStatuses = ['assigned', 'picked_up', 'in_transit'];

bool _isActive(Order o) =>
    _activeStatuses.contains(o.status) ||
    (o.status == 'returned' && o.data['returned_to_company'] != true);

class DriverHomeScreen extends StatefulWidget {
  const DriverHomeScreen({super.key, required this.profile});
  final Profile profile;

  @override
  State<DriverHomeScreen> createState() => _DriverHomeScreenState();
}

class _DriverHomeScreenState extends State<DriverHomeScreen> {
  final _db = Supabase.instance.client;
  late Stream<List<Map<String, dynamic>>> _orders = _watch();

  Stream<List<Map<String, dynamic>>> _watch() => _db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('driver_id', widget.profile.id)
      .order('created_at');

  Future<List<Map<String, dynamic>>> _ledger() =>
      _db.from('driver_ledger').select().eq('driver_id', widget.profile.id);

  Future<bool> _confirm(String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
        scrollable: true,
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('تراجع')),
            TextButton(
                onPressed: () => Navigator.pop(c, true), child: Text(action)),
          ],
        ),
      ) ??
      false;

  Future<void> _respond(Order order, bool accept) async {
    if (!accept &&
        !await _confirm('رفض الطلب؟', order.text('tracking_code'), 'رفض')) {
      return;
    }
    try {
      await _db.rpc('respond_assignment',
          params: {'p_order': order.id, 'p_accept': accept});
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(accept ? 'تم قبول الطلب' : 'تم رفض الطلب')));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _setStatus(Order order, String status, String label) async {
    if (const ['delivered', 'returned'].contains(status) &&
        !await _confirm('تأكيد: $label', order.text('tracking_code'), label)) {
      return;
    }
    if (!mounted) return;
    final ok = await changeStatus(context, 'driver', order.id, status);
    if (ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('تم تحديث الحالة: ${orderStatuses[status]?.$1}')));
    }
  }

  Future<void> _handReturn(Order order) async {
    try {
      final s = await _db
          .from('app_settings')
          .select('value')
          .eq('key', 'require_return_code')
          .maybeSingle();
      final params = <String, dynamic>{'p_order': order.id};
      if (s?['value'] == true) {
        if (!mounted) return;
        final code = await askCode(context,
            title: 'رمز تسليم المرتجع',
            hint: 'اطلب الرمز من مسؤول المرتجعات عند تسليمه الطرد');
        if (code == null) return;
        params['p_code'] = code;
      }
      if (!mounted) return;
      final ok = await runSensitive(context, 'confirm_return_to_company', params);
      if (ok && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('تم تسجيل تسليم المرتجع للشركة')));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget _failed(Object error, VoidCallback retry) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(errorMessage(error)),
          TextButton(onPressed: retry, child: const Text('إعادة المحاولة')),
        ]),
      );

  List<Widget> _actions(Order order) {
    if (order.status == 'returned' && order.data['returned_to_company'] != true) {
      return [
        FilledButton(
            onPressed: () => _handReturn(order),
            child: const Text('تسليم المرتجع للشركة')),
      ];
    }
    if (order.status == 'assigned' &&
        order.data['assignment_status'] == 'awaiting') {
      return [
        FilledButton(
            onPressed: () => _respond(order, true),
            child: const Text('قبول الطلب')),
        OutlinedButton(
            onPressed: () => _respond(order, false),
            child: const Text('رفض')),
      ];
    }
    return [
      for (final (status, label)
          in driverNextSteps[order.status] ?? const <(String, String)>[])
        FilledButton.tonal(
            onPressed: () => _setStatus(order, status, label),
            child: Text(label)),
    ];
  }

  Widget _list(List<Order> orders, String empty) => orders.isEmpty
      ? Center(child: Text(empty))
      : CenteredBody(children: [
          for (final order in orders)
            OrderCard(
              key: ValueKey(order.id),
              order: order,
              showMerchant: true,
              extra: _actions(order),
            ),
        ]);

  Widget _walletTab() => StatefulBuilder(
        builder: (_, refresh) => FutureBuilder<List<Map<String, dynamic>>>(
          future: _ledger(),
          builder: (_, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return _failed(snap.error!, () => refresh(() {}));
            }
            final rows = snap.data ?? [];
            return CenteredBody(children: [
              if (rows.isEmpty)
                const Center(child: Text('لا توجد طلبات مسلّمة بعد')),
              for (final row in rows.map(Order.new)) ...[
                Text('العملة: ${row.text('currency')}',
                    style: Theme.of(context).textTheme.titleMedium),
                for (final (label, key) in const [
                  ('إجمالي الكاش المحصّل', 'total_collected'),
                  ('أرباحك من التوصيل', 'total_earnings'),
                  ('الصافي (موجب: تسلّمه للإدارة، سالب: تستحقه من الشركة)', 'net_due'),
                ])
                  Card(
                    child: ListTile(
                      title: Text(label),
                      trailing: Text(formatMoney(row.money(key)),
                          style: Theme.of(context).textTheme.titleLarge),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              TextButton.icon(
                  onPressed: () => refresh(() {}),
                  icon: const Icon(Icons.refresh),
                  label: const Text('تحديث')),
            ]);
          },
        ),
      );

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: Text('المندوب ${widget.profile.fullName}'),
            actions: [
              IconButton(
                  tooltip: 'رمز PIN',
                  onPressed: () => showPinSetup(context),
                  icon: const Icon(Icons.pin)),
              IconButton(
                  tooltip: 'مسح رمز QR بالكاميرا',
                  onPressed: () => context.push('/scan'),
                  icon: const Icon(Icons.qr_code_scanner)),
              IconButton(
                  tooltip: 'تسجيل الخروج',
                  onPressed: () => signOut(context),
                  icon: const Icon(Icons.logout)),
            ],
            bottom: const TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.center,
              labelColor: Colors.white,
              unselectedLabelColor: Colors.white70,
              indicatorColor: Colors.white,
              tabs: [Tab(text: 'مهامي'), Tab(text: 'السجل'), Tab(text: 'المحفظة')],
            ),
          ),
          body: StreamBuilder<List<Map<String, dynamic>>>(
            stream: _orders,
            builder: (_, snap) {
              if (snap.hasError) {
                return _failed(
                    snap.error!, () => setState(() => _orders = _watch()));
              }
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final all = snap.data!.map(Order.new).toList();
              return TabBarView(children: [
                _list(
                    all
                        .where(_isActive)
                        .toList(),
                    'لا توجد طلبات موكلة إليك حالياً'),
                _list(
                    all
                        .where((o) => !_isActive(o))
                        .toList()
                        .reversed
                        .toList(),
                    'السجل فارغ'),
                _walletTab(),
              ]);
            },
          ),
        ),
      );
}
