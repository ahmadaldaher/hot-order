import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/utils/order_actions.dart';
import '../../../core/widgets/order_card.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../shared/models/order.dart';
import '../../../shared/models/profile.dart';
import '../../auth/screens/auth_gate.dart';
import 'new_order_screen.dart';

class MerchantHomeScreen extends StatefulWidget {
  const MerchantHomeScreen({super.key, required this.profile});
  final Profile profile;

  @override
  State<MerchantHomeScreen> createState() => _MerchantHomeScreenState();
}

class _MerchantHomeScreenState extends State<MerchantHomeScreen> {
  final _db = Supabase.instance.client;
  late Stream<List<Map<String, dynamic>>> _orders = _watch();

  Stream<List<Map<String, dynamic>>> _watch() => _db
      .from('orders')
      .stream(primaryKey: ['id'])
      .eq('merchant_id', widget.profile.id)
      .order('created_at');

  Future<List<Map<String, dynamic>>> _ledger() =>
      _db.from('merchant_ledger').select().eq('merchant_id', widget.profile.id);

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
    if (yes != true) return;
    if (!mounted) return;
    await changeStatus(context, 'merchant', order.id, 'cancelled');
  }

  Future<void> _toggleSent(Order order) async {
    try {
      await _db.rpc('mark_merchant_sent', params: {
        'p_order': order.id,
        'p_sent': order.data['sent_by_merchant'] != true
      });
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  late Future<Map<String, dynamic>?> _prefs = _loadPrefs();

  Future<Map<String, dynamic>?> _loadPrefs() => _db
      .from('merchant_prefs')
      .select()
      .eq('merchant_id', widget.profile.id)
      .maybeSingle();

  Widget _prefsCard() => FutureBuilder<Map<String, dynamic>?>(
        future: _prefs,
        builder: (_, snap) => Card(
          child: SwitchListTile(
            title: const Text('السماح للشركة بإضافة طلباتي'),
            subtitle: const Text(
                'أرسل الطرد وعليه ورقة ببيانات العميل، وتُدخل الشركة الطلب نيابةً عنك. '
                'يُسجَّل أنك أرسلته وأنها استلمته، ويظهر لك كل طلب تضيفه. يمكنك الإيقاف في أي وقت.'),
            value: snap.data?['allow_company_entry'] == true,
            onChanged: snap.connectionState != ConnectionState.done
                ? null
                : (v) async {
                    try {
                      await _db.rpc('set_company_entry', params: {'p_allow': v});
                    } catch (e) {
                      if (mounted) showError(context, e);
                    }
                    if (mounted) setState(() => _prefs = _loadPrefs());
                  },
          ),
        ),
      );

  Widget _failed(Object error, VoidCallback retry) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(errorMessage(error)),
          TextButton(onPressed: retry, child: const Text('إعادة المحاولة')),
        ]),
      );

  Widget _ordersTab() => StreamBuilder<List<Map<String, dynamic>>>(
        stream: _orders,
        builder: (_, snap) {
          if (snap.hasError) {
            return _failed(
                snap.error!, () => setState(() => _orders = _watch()));
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.data!.isEmpty) {
            return CenteredBody(children: [
              _prefsCard(),
              const SizedBox(height: 24),
              const Center(child: Text('لا توجد طلبات بعد. اضغط "طلب جديد"')),
            ]);
          }
          return CenteredBody(children: [
            _prefsCard(),
            const SizedBox(height: 8),
            for (final order in snap.data!.map(Order.new))
              OrderCard(
                key: ValueKey(order.id),
                order: order,
                onCancel: const ['pending', 'assigned'].contains(order.status)
                    ? () => _cancel(order)
                    : null,
                extra: [
                  if (const ['pending', 'assigned'].contains(order.status) &&
                      order.data['received_by_admin'] != true)
                    TextButton.icon(
                      onPressed: () => _toggleSent(order),
                      icon: Icon(order.data['sent_by_merchant'] == true
                          ? Icons.undo
                          : Icons.local_shipping_outlined),
                      label: Text(order.data['sent_by_merchant'] == true
                          ? 'إلغاء تحديد الإرسال'
                          : 'تحديد كمُرسَل'),
                    ),
                ],
              ),
            const SizedBox(height: 72),
          ]);
        },
      );

  Widget _ledgerTab() => StatefulBuilder(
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
                  ('مبيعات الطلبات المسلّمة', 'total_sales'),
                  ('المبالغ المصفّاة', 'settled'),
                  ('الرصيد (موجب: لك على الشركة، سالب: عليك)', 'due'),
                  ('أجور توصيل محسوبة عليك', 'fees_charged'),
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
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text('متجر ${widget.profile.fullName}'),
            actions: [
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
              tabs: [Tab(text: 'طلباتي'), Tab(text: 'كشف الحساب')],
            ),
          ),
          body: TabBarView(children: [_ordersTab(), _ledgerTab()]),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => const NewOrderScreen())),
            icon: const Icon(Icons.add),
            label: const Text('طلب جديد'),
          ),
        ),
      );
}
