import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/widgets/order_qr_dialog.dart';
import '../../../core/widgets/pin_dialog.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../shared/models/profile.dart';
import '../../auth/screens/auth_gate.dart';
import 'admin_orders_tab.dart';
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

  Widget _settings() => CenteredBody(children: [
          _section('مسارات التوصيل', _addRoute, [
            _loader(
              _rows('routes', 'id'),
              (rows) => [
                for (final r in rows)
                  SwitchListTile(
                    title: Text(r['name'] as String),
                    value: r['is_active'] as bool,
                    onChanged: (v) => _run(() => _db
                        .from('routes')
                        .update({'is_active': v}).eq('id', r['id'])),
                  ),
              ],
            ),
          ]),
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
                  tooltip: 'رمز PIN',
                  onPressed: () => showPinSetup(context),
                  icon: const Icon(Icons.pin)),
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
