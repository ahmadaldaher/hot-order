import 'package:flutter/material.dart';
import '../../../core/utils/order_actions.dart';
import '../../../core/widgets/delivery_code_dialog.dart';
import '../../merchant/screens/new_order_screen.dart';
import '../../../core/widgets/pin_dialog.dart';
import '../../../core/widgets/return_code_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/order_card.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../core/widgets/status_chip.dart';
import '../../../shared/models/order.dart';

class AdminOrdersTab extends StatefulWidget {
  const AdminOrdersTab({super.key});

  @override
  State<AdminOrdersTab> createState() => _AdminOrdersTabState();
}

class _AdminOrdersTabState extends State<AdminOrdersTab> {
  final _db = Supabase.instance.client;
  late Stream<List<Map<String, dynamic>>> _orders = _watch();
  final _search = TextEditingController();
  String? _filter;

  Stream<List<Map<String, dynamic>>> _watch() => _db
      .from('orders')
      .stream(primaryKey: ['id'])
      .order('created_at', ascending: false);

  Future<void> _update(Order order, Map<String, dynamic> values) async {
    try {
      final rows =
          await _db.from('orders').update(values).eq('id', order.id).select();
      if (rows.isEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('لم يتم تعديل الطلب')));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _assign(Order order) async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _DriverPicker(order: order),
    );
    if (picked == null) return;
    if (!mounted) return;
    await runSensitive(context, 'assign_driver',
        {'p_order': order.id, 'p_driver': picked.isEmpty ? null : picked});
  }

  Future<void> _cancel(Order order) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('إلغاء الطلب؟'),
        content: Text(order.text('tracking_code')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('تراجع')),
          TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('إلغاء الطلب')),
        ],
      ),
    );
    if (yes == true && mounted) {
      await changeStatus(context, 'admin', order.id, 'cancelled');
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<Map<String, dynamic>>>(
        stream: _orders,
        builder: (_, snap) {
          if (snap.hasError) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(errorMessage(snap.error!)),
                TextButton(
                    onPressed: () => setState(() => _orders = _watch()),
                    child: const Text('إعادة المحاولة')),
              ]),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final query = _search.text.trim().toLowerCase();
          final list = snap.data!
              .map(Order.new)
              .where((o) => _filter == null || o.status == _filter)
              .where((o) =>
                  query.isEmpty ||
                  [
                    o.text('tracking_code'),
                    o.text('customer_name'),
                    o.text('merchant_name')
                  ].any((s) => s.toLowerCase().contains(query)))
              .toList();
          return CenteredBody(children: [
            FilledButton.icon(
              onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const NewOrderScreen(onBehalf: true))),
              icon: const Icon(Icons.add_box_outlined),
              label: const Text('إضافة طلب نيابةً عن تاجر'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _search,
              decoration: const InputDecoration(
                  labelText: 'بحث بالرمز أو اسم العميل أو التاجر',
                  prefixIcon: Icon(Icons.search)),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                  label: Text('الكل (${snap.data!.length})'),
                  selected: _filter == null,
                  onSelected: (_) => setState(() => _filter = null)),
              for (final e in orderStatuses.entries)
                ChoiceChip(
                    label: Text(e.value.$1),
                    selected: _filter == e.key,
                    onSelected: (_) => setState(() => _filter = e.key)),
            ]),
            const SizedBox(height: 12),
            if (list.isEmpty) const Center(child: Text('لا توجد طلبات')),
            for (final order in list)
              OrderCard(
                key: ValueKey(order.id),
                order: order,
                showMerchant: true,
                extra: [
                  if (!const ['delivered', 'returned', 'cancelled']
                      .contains(order.status))
                    TextButton(
                      onPressed: () => showDeliveryCode(context, order),
                      child: const Text('رمز تأكيد التسليم'),
                    ),
                  if (!const ['delivered', 'returned', 'cancelled']
                      .contains(order.status))
                    TextButton(
                      onPressed: () => runSensitive(context, 'mark_received', {
                        'p_order': order.id,
                        'p_received': order.data['received_by_admin'] != true
                      }),
                      child: Text(order.data['received_by_admin'] == true
                          ? 'إلغاء تسجيل الاستلام'
                          : 'تسجيل استلام الطلب'),
                    ),
                  if (order.status == 'returned' &&
                      order.data['returned_to_company'] != true) ...[
                    TextButton(
                      onPressed: () => showReturnCode(context, order),
                      child: const Text('رمز تسليم المرتجع'),
                    ),
                    TextButton(
                      onPressed: () => runSensitive(context,
                          'confirm_return_to_company', {'p_order': order.id}),
                      child: const Text('تسجيل التسليم للشركة'),
                    ),
                  ],
                  if (order.status == 'returned' &&
                      order.data['returned_to_merchant'] != true)
                    TextButton(
                      onPressed: () => runSensitive(
                          context,
                          'mark_returned_to_merchant',
                          {'p_order': order.id, 'p_value': true}),
                      child: const Text('تم إرجاعه للمتجر'),
                    ),
                  if (const ['pending', 'assigned'].contains(order.status))
                    FilledButton.tonal(
                      onPressed: () => _assign(order),
                      child: Text(order.data['driver_id'] == null
                          ? 'تعيين مندوب'
                          : 'تغيير المندوب'),
                    ),
                  if (const ['pending', 'assigned'].contains(order.status))
                    TextButton(
                        onPressed: () => _cancel(order),
                        child: const Text('إلغاء الطلب')),
                ],
              ),
          ]);
        },
      );
}

class _DriverPicker extends StatefulWidget {
  const _DriverPicker({required this.order});
  final Order order;

  @override
  State<_DriverPicker> createState() => _DriverPickerState();
}

class _DriverPickerState extends State<_DriverPicker> {
  late final Future<List<Map<String, dynamic>>> _drivers = _load();

  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await Supabase.instance.client.rpc('suggest_drivers',
        params: {'p_order_id': widget.order.id});
    return List<Map<String, dynamic>>.from(rows as List);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: FutureBuilder<List<Map<String, dynamic>>>(
            future: _drivers,
            builder: (_, snap) {
              if (snap.hasError) {
                return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(errorMessage(snap.error!)));
              }
              if (!snap.hasData) {
                return const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()));
              }
              final drivers = snap.data!;
              return ListView(shrinkWrap: true, children: [
                ListTile(
                  title: Text('مندوب للمسار: ${widget.order.text('route_tag')}',
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                if (widget.order.data['driver_id'] != null)
                  ListTile(
                    leading: const Icon(Icons.person_off),
                    title: const Text('إلغاء التعيين'),
                    onTap: () => Navigator.pop(context, ''),
                  ),
                if (drivers.isEmpty)
                  const ListTile(title: Text('لا يوجد مناديب مفعّلون')),
                for (final d in drivers)
                  ListTile(
                    leading: Icon(
                        d['covers_route'] == true
                            ? Icons.check_circle
                            : Icons.person_outline,
                        color: d['covers_route'] == true ? Colors.green : null),
                    title: Text('${d['full_name']}'),
                    subtitle: Text((d['covers_route'] == true
                            ? 'يغطي هذا المسار • '
                            : 'لا يغطي هذا المسار • ') +
                        'طلبات نشطة: ${d['active_orders']}'),
                    onTap: () => Navigator.pop(context, d['id'] as String),
                  ),
              ]);
            },
          ),
        ),
      );
}
