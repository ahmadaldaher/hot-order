import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/widgets/order_qr_dialog.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/order_card.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../shared/models/order.dart';
import '../../../shared/models/profile.dart';
import '../../auth/screens/auth_gate.dart';

const _activeStatuses = ['assigned', 'picked_up', 'in_transit'];

// الانتقالات المسموحة للمندوب (نفس قواعد قاعدة البيانات)
const Map<String, List<(String, String)>> _nextSteps = {
  'assigned': [('picked_up', 'تم الاستلام'), ('cancelled', 'إلغاء')],
  'picked_up': [
    ('in_transit', 'قيد التوصيل'),
    ('returned', 'مرتجع'),
    ('cancelled', 'إلغاء')
  ],
  'in_transit': [
    ('delivered', 'تم التسليم'),
    ('returned', 'مرتجع'),
    ('cancelled', 'إلغاء')
  ],
};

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

  Future<void> _setStatus(Order order, String status) async {
    if (const ['delivered', 'returned', 'cancelled'].contains(status)) {
      final label = orderStatuses[status]!.$1;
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
      if (rows.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('لا يمكن تعديل هذا الطلب الآن')));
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

  Widget _list(List<Order> orders, String empty) => orders.isEmpty
      ? Center(child: Text(empty))
      : CenteredBody(children: [
          for (final order in orders)
            OrderCard(
              key: ValueKey(order.id),
              order: order,
              showMerchant: true,
              extra: [
                for (final (status, label) in _nextSteps[order.status] ?? const <(String, String)>[])
                  FilledButton.tonal(
                    onPressed: () => _setStatus(order, status),
                    child: Text(label),
                  ),
              ],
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
                  ('الواجب تسليمه للإدارة', 'net_due'),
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
                  tooltip: 'فتح طلب برمزه',
                  onPressed: () => openOrderByCode(context),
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
                        .where((o) => _activeStatuses.contains(o.status))
                        .toList(),
                    'لا توجد طلبات موكلة إليك حالياً'),
                _list(
                    all
                        .where((o) => !_activeStatuses.contains(o.status))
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
