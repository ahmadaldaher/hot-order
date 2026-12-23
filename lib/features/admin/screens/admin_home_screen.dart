import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/widgets/order_qr_dialog.dart';
import '../../../core/widgets/pin_dialog.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../shared/models/profile.dart';
import '../../auth/screens/auth_gate.dart';
import '../../../core/widgets/order_card.dart' show formatMoney;
import '../../merchant/screens/new_order_screen.dart' show latinDigits;
import 'admin_orders_tab.dart';
import 'waybill_print_screen.dart' show WaybillPrintScreen, hexColor;
import 'admin_settlements_tab.dart';
import 'admin_users_tab.dart';

typedef Rows = List<Map<String, dynamic>>;

class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key, required this.profile});
  final Profile profile;

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  final _db = Supabase.instance.client;

  Future<Rows> _rows(String table, String order) async =>
      Rows.from(await _db.from(table).select().order(order));

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<List<String>?> _ask(String title, List<String> labels) async {
    final controllers = [for (final _ in labels) TextEditingController()];
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(
                  controller: controllers[i],
                  decoration: InputDecoration(labelText: labels[i])),
            ),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('إضافة')),
        ],
      ),
    );
    final values = [for (final c in controllers) c.text.trim()];
    for (final c in controllers) {
      c.dispose();
    }
    if (ok != true) return null;
    if (values.any((v) => v.isEmpty)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('جميع الحقول مطلوبة')));
      }
      return null;
    }
    return values;
  }

  Future<void> _addRoute() async {
    final v = await _ask('مسار جديد', ['اسم المسار (مثل: الحسكة - دمشق)']);
    if (v == null) return;
    await _run(() => _db.from('routes').insert({'name': v[0]}));
  }

  Future<void> _addCurrency() async {
    final v = await _ask('عملة جديدة',
        ['الرمز من 3 أحرف لاتينية (مثل EUR)', 'الاسم', 'الرمز المختصر']);
    if (v == null) return;
    await _run(() => _db.from('currencies').insert(
        {'code': v[0].toUpperCase(), 'name': v[1], 'symbol': v[2]}));
  }

  Widget _section(String title, VoidCallback onAdd, List<Widget> items) =>
      Card(
        child: Column(children: [
          ListTile(
            title: Text(title, style: Theme.of(context).textTheme.titleMedium),
            trailing: IconButton(
                tooltip: 'إضافة',
                onPressed: onAdd,
                icon: const Icon(Icons.add_circle)),
          ),
          ...items,
        ]),
      );

  Widget _loader<T>(Future<Rows> future, List<Widget> Function(Rows) build) =>
      FutureBuilder<Rows>(
        future: future,
        builder: (_, snap) {
          if (snap.hasError) {
            return ListTile(title: Text(errorMessage(snap.error!)));
          }
          if (!snap.hasData) {
            return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()));
          }
          return Column(children: build(snap.data!));
        },
      );

  Future<void> _pickColor(Map<String, dynamic> route) async {
    const palette = [
      '#D90429', '#F77F00', '#E9C46A', '#2A9D8F', '#2E7D32', '#1D7FD6',
      '#3A0CA3', '#7B2CBF', '#F72585', '#6D4C41', '#455A64', '#00B4D8',
    ];
    final hex = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('لون مسار: ${route['name']}'),
        content: Wrap(spacing: 12, runSpacing: 12, children: [
          for (final h in palette)
            InkWell(
              onTap: () => Navigator.pop(c, h),
              child: CircleAvatar(radius: 20, backgroundColor: hexColor(h)),
            ),
        ]),
      ),
    );
    if (hex == null) return;
    await _run(() => _db.from('routes').update({'color': hex}).eq('id', route['id']));
  }

  Widget _routesWithFees() => FutureBuilder<List<Rows>>(
        future: Future.wait<Rows>([
          _rows('routes', 'id'),
          _rows('route_fees', 'route_id'),
          _rows('currencies', 'created_at'),
        ]),
        builder: (_, snap) {
          if (snap.hasError) {
            return ListTile(title: Text(errorMessage(snap.error!)));
          }
          if (!snap.hasData) {
            return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()));
          }
          final routes = snap.data![0], fees = snap.data![1];
          final currencies = snap.data![2].where((c) => c['is_active'] == true).toList();
          String feeText(Map<String, dynamic> r) {
            final mine = fees.where((f) => f['route_id'] == r['id']);
            return mine.isEmpty
                ? 'لم تُحدَّد أجور التوصيل بعد'
                : mine.map((f) => '${f['currency']}: ${formatMoney(num.parse('${f['fee']}'))}').join(' • ');
          }
          return Column(children: [
            for (final r in routes)
              ListTile(
                leading: InkWell(
                  onTap: () => _pickColor(r),
                  child: CircleAvatar(
                      radius: 14,
                      backgroundColor: hexColor(r['color'] as String?)),
                ),
                title: Text(r['name'] as String),
                subtitle: Text(feeText(r)),
                onTap: () => _editFee(r, currencies),
                trailing: Switch(
                  value: r['is_active'] as bool,
                  onChanged: (v) => _run(() => _db
                      .from('routes')
                      .update({'is_active': v}).eq('id', r['id'])),
                ),
              ),
          ]);
        },
      );

  Future<void> _editFee(Map<String, dynamic> route, Rows currencies) async {
    if (currencies.isEmpty) return;
    var code = currencies.first['code'] as String;
    final amount = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (_, set) => AlertDialog(
        scrollable: true,
          title: Text('أجور التوصيل: ${route['name']}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<String>(
              initialValue: code,
              decoration: const InputDecoration(labelText: 'العملة'),
              items: [
                for (final cur in currencies)
                  DropdownMenuItem(
                      value: cur['code'] as String,
                      child: Text('${cur['name']} (${cur['code']})'))
              ],
              onChanged: (v) => set(() => code = v ?? code),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'مبلغ الأجور'),
            ),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('إلغاء')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('حفظ')),
          ],
        ),
      ),
    );
    final fee = num.tryParse(latinDigits(amount.text.trim()));
    amount.dispose();
    if (ok != true) return;
    if (fee == null || fee < 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('أدخل مبلغاً صحيحاً')));
      }
      return;
    }
    if (!mounted) return;
    final saved = await runSensitive(context, 'set_route_fee',
        {'p_route': route['id'], 'p_currency': code, 'p_fee': fee});
    if (saved && mounted) setState(() {});
  }

  Widget _deliveryCodeTile() => FutureBuilder<Map<String, dynamic>?>(
        future: _db
            .from('app_settings')
            .select('value')
            .eq('key', 'require_delivery_code')
            .maybeSingle(),
        builder: (_, snap) => Card(
          child: SwitchListTile(
            title: const Text('رمز تأكيد استلام العميل'),
            subtitle: const Text(
                'عند التفعيل يُلزَم المندوب بإدخال رمز يرسله العميل قبل "تم التسليم"'),
            value: snap.data?['value'] == true,
            onChanged: snap.connectionState != ConnectionState.done
                ? null
                : (v) async {
                    final ok = await runSensitive(context, 'set_app_setting',
                        {'p_key': 'require_delivery_code', 'p_value': v});
                    if (ok && mounted) setState(() {});
                  },
          ),
        ),
      );

  Widget _returnCodeTile() => FutureBuilder<Map<String, dynamic>?>(
        future: _db
            .from('app_settings')
            .select('value')
            .eq('key', 'require_return_code')
            .maybeSingle(),
        builder: (_, snap) => Card(
          child: SwitchListTile(
            title: const Text('رمز تسليم المرتجع للشركة'),
            subtitle: const Text(
                'عند التفعيل يُلزَم المندوب بإدخال رمز يعطيه مسؤول المرتجعات عند استلامه الطرد'),
            value: snap.data?['value'] == true,
            onChanged: snap.connectionState != ConnectionState.done
                ? null
                : (v) async {
                    final ok = await runSensitive(context, 'set_app_setting',
                        {'p_key': 'require_return_code', 'p_value': v});
                    if (ok && mounted) setState(() {});
                  },
          ),
        ),
      );

  Widget _officerPhoneTile() => FutureBuilder<Map<String, dynamic>?>(
        future: _db
            .from('app_settings')
            .select('value')
            .eq('key', 'returns_officer_phone')
            .maybeSingle(),
        builder: (_, snap) {
          final phone = '${snap.data?['value'] ?? ''}';
          return Card(
            child: ListTile(
              title: const Text('واتساب مسؤول المرتجعات'),
              subtitle: Text(phone.isEmpty ? 'لم يُحدَّد' : phone),
              trailing: const Icon(Icons.edit),
              onTap: snap.connectionState != ConnectionState.done
                  ? null
                  : () => _editOfficerPhone(phone),
            ),
          );
        },
      );

  Future<void> _editOfficerPhone(String current) async {
    final controller = TextEditingController(text: current);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: const Text('واتساب مسؤول المرتجعات'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.phone,
          textDirection: TextDirection.ltr,
          decoration: const InputDecoration(labelText: 'الرقم (مثل 0944000000)'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('حفظ')),
        ],
      ),
    );
    final phone = latinDigits(controller.text.trim());
    controller.dispose();
    if (ok != true || !mounted) return;
    final saved = await runSensitive(context, 'set_app_setting',
        {'p_key': 'returns_officer_phone', 'p_value': phone});
    if (saved && mounted) setState(() {});
  }

  Widget _returnFeeTile() => FutureBuilder<Map<String, dynamic>?>(
        future: _db
            .from('app_settings')
            .select('value')
            .eq('key', 'charge_return_fee')
            .maybeSingle(),
        builder: (_, snap) => Card(
          child: SwitchListTile(
            title: const Text('المرتجعات غير مجانية'),
            subtitle: const Text(
                'عند التفعيل تُحسب أجور التوصيل على التاجر في كل طلب يتحول إلى "مرتجع" بعد التفعيل، '
                'ويحتفظ المندوب بنسبته. لا يتغير أي طلب مرتجع سابق.'),
            value: snap.data?['value'] == true,
            onChanged: snap.connectionState != ConnectionState.done
                ? null
                : (v) async {
                    final ok = await runSensitive(context, 'set_app_setting',
                        {'p_key': 'charge_return_fee', 'p_value': v});
                    if (ok && mounted) setState(() {});
                  },
          ),
        ),
      );

  Widget _settings() => CenteredBody(children: [
          _deliveryCodeTile(),
          const SizedBox(height: 8),
          _returnCodeTile(),
          const SizedBox(height: 8),
          _officerPhoneTile(),
          const SizedBox(height: 8),
          _returnFeeTile(),
          const SizedBox(height: 16),
          _section('مسارات التوصيل وأجورها', _addRoute, [_routesWithFees()]),
          const SizedBox(height: 16),
          _section('العملات', _addCurrency, [
            _loader(
              _rows('currencies', 'created_at'),
              (rows) => [
                for (final c in rows)
                  SwitchListTile(
                    title: Text('${c['name']} (${c['code']}) ${c['symbol']}'),
                    subtitle: c['is_default'] as bool
                        ? const Text('العملة الافتراضية')
                        : (c['is_active'] as bool)
                            ? Align(
                                alignment: AlignmentDirectional.centerStart,
                                child: TextButton(
                                  onPressed: () => _run(() => _db.rpc(
                                      'set_default_currency',
                                      params: {'p_code': c['code']})),
                                  child: const Text('تعيين كافتراضية'),
                                ),
                              )
                            : null,
                    value: c['is_active'] as bool,
                    onChanged: (v) => _run(() => _db
                        .from('currencies')
                        .update({'is_active': v}).eq('code', c['code'])),
                  ),
              ],
            ),
          ]),
  ]);

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('لوحة الإدارة'),
            actions: [
              IconButton(
                  tooltip: 'طباعة البوليصات',
                  onPressed: () => Navigator.push(context,
                      MaterialPageRoute(builder: (_) => const WaybillPrintScreen())),
                  icon: const Icon(Icons.print)),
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
              tabs: [
                Tab(text: 'الطلبات'),
                Tab(text: 'المستخدمون'),
                Tab(text: 'التسويات'),
                Tab(text: 'الإعدادات')
              ],
            ),
          ),
          body: TabBarView(children: [
            const AdminOrdersTab(),
            const AdminUsersTab(),
            const AdminSettlementsTab(),
            _settings(),
          ]),
        ),
      );
}
