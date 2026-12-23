import 'package:flutter/material.dart';
import '../../../core/widgets/pin_dialog.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/order_card.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../../shared/models/order.dart';

typedef Rows = List<Map<String, dynamic>>;

class AdminSettlementsTab extends StatefulWidget {
  const AdminSettlementsTab({super.key});

  @override
  State<AdminSettlementsTab> createState() => _AdminSettlementsTabState();
}

class _AdminSettlementsTabState extends State<AdminSettlementsTab> {
  final _db = Supabase.instance.client;

  Future<List<Rows>> _load() => Future.wait<Rows>([
        _db.from('admin_ledger').select(),
        _db.from('merchant_ledger').select(),
        _db.from('driver_ledger').select(),
        _db.from('profiles').select('id, full_name'),
        _db
            .from('settlements')
            .select()
            .order('created_at', ascending: false)
            .limit(30),
      ]);

  Future<void> _settle(
      String id, String name, String cur, num amount, String direction) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        scrollable: true,
        title: Text('تصفية حساب $name'),
        content: Text('المبلغ: ${formatMoney(amount.abs())} $cur ($direction)\n'
            'ستُعلَّم الطلبات المسلّمة بهذه العملة كمصفّاة، ولا يمكن التراجع.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('تراجع')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('تصفية')),
        ],
      ),
    );
    if (yes != true) return;
    if (!mounted) return;
    final ok = await runSensitive(context, 'settle_account_pin',
        {'p_user_id': id, 'p_currency': cur},
        title: 'رمز PIN لتأكيد التصفية');
    if (ok && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تمت التصفية')));
    }
    if (mounted) setState(() {});
  }

  Widget _title(String text) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      );

  List<Widget> _debts(Rows rows, Map<String, String> names, String idKey,
      String amountKey, String empty, String pos, String neg) {
    final open = rows
        .map(Order.new)
        .where((r) => r.money(amountKey) != 0)
        .toList();
    if (open.isEmpty) return [Text(empty)];
    return [
      for (final r in open)
        Card(
          child: ListTile(
            title: Text(names[r.text(idKey)] ?? '—'),
            subtitle: Text(
                '${formatMoney(r.money(amountKey).abs())} ${r.text('currency')} — ${r.money(amountKey) > 0 ? pos : neg}'),
            trailing: FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(88, 40)),
              onPressed: () => _settle(
                  r.text(idKey),
                  names[r.text(idKey)] ?? '',
                  r.text('currency'),
                  r.money(amountKey),
                  r.money(amountKey) > 0 ? pos : neg),
              child: const Text('تصفية'),
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Rows>>(
        future: _load(),
        builder: (_, snap) {
          if (snap.hasError) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(errorMessage(snap.error!)),
                TextButton(
                    onPressed: () => setState(() {}),
                    child: const Text('إعادة المحاولة')),
              ]),
            );
          }
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snap.data!;
          final names = {
            for (final p in d[3])
              p['id'] as String: (p['full_name'] as String).isEmpty
                  ? 'بدون اسم'
                  : p['full_name'] as String
          };
          return CenteredBody(children: [
            _title('صافي أرباح الإدارة'),
            if (d[0].isEmpty) const Text('لا توجد طلبات مسلّمة بعد'),
            for (final r in d[0].map(Order.new))
              Card(
                child: ListTile(
                  title: Text('العملة: ${r.text('currency')}'),
                  subtitle: Text('الطلبات المسلّمة: ${r.text('delivered_count')}'),
                  trailing: Text(formatMoney(r.money('net_profit')),
                      style: Theme.of(context).textTheme.titleLarge),
                ),
              ),
            _title('مستحقات التجار لدى الشركة'),
            ..._debts(d[1], names, 'merchant_id', 'due', 'لا توجد مستحقات',
                'تدفعها الشركة للتاجر', 'يدفعها التاجر للشركة'),
            _title('المطلوب من المناديب للشركة'),
            ..._debts(d[2], names, 'driver_id', 'net_due', 'لا توجد ذمم',
                'يسلّمها المندوب للشركة', 'تدفعها الشركة للمندوب'),
            _title('آخر التسويات'),
            if (d[4].isEmpty) const Text('لا توجد تسويات بعد'),
            for (final s in d[4].map(Order.new))
              ListTile(
                dense: true,
                leading: const Icon(Icons.receipt_long),
                title: Text('${names[s.text('user_id')] ?? '—'} • '
                    '${s.text('party') == 'merchant' ? 'تاجر' : 'مندوب'}'),
                subtitle: Text('${formatMoney(s.money('amount'))} '
                    '${s.text('currency')} • ${s.text('orders_count')} طلب • '
                    '${DateFormat('yyyy/MM/dd HH:mm').format(DateTime.parse(s.text('created_at')).toLocal())}'),
              ),
          ]);
        },
      );
}
