import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/order_card.dart' show formatMoney;
import '../../../core/widgets/responsive_layout.dart';

String latinDigits(String s) => s.replaceAllMapped(
    RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x660}');

class NewOrderScreen extends StatefulWidget {
  const NewOrderScreen({super.key, this.onBehalf = false});
  final bool onBehalf;

  @override
  State<NewOrderScreen> createState() => _NewOrderScreenState();
}

class _NewOrderScreenState extends State<NewOrderScreen> {
  final _form = GlobalKey<FormState>();
  final _fields = {
    for (final k in [
      'customer_name',
      'customer_city',
      'customer_address',
      'customer_phone_call',
      'customer_phone_whatsapp',
      'goods_price',
      'notes'
    ])
      k: TextEditingController()
  };
  List<String> _routes = [];
  Map<String, num> _fees = {};
  List<Map<String, dynamic>> _currencies = [];
  String? _route;
  String? _currency;
  bool _loading = true;
  bool _busy = false;
  bool _sent = false;
  bool _feeOnMerchant = false;
  bool _canFeeOnMerchant = false;
  List<Map<String, dynamic>> _merchants = [];
  String? _merchantId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final db = Supabase.instance.client;
      final r = await db
          .from('routes')
          .select('id, name')
          .eq('is_active', true)
          .order('id');
      final fr = await db.from('route_fees').select();
      if (!widget.onBehalf) {
        final p = await db
            .from('merchant_prefs')
            .select('allow_fee_on_merchant')
            .eq('merchant_id', db.auth.currentUser!.id)
            .maybeSingle();
        _canFeeOnMerchant = p?['allow_fee_on_merchant'] == true;
      }
      if (widget.onBehalf) {
        final m = await db
            .from('merchant_prefs')
            .select('merchant_id, allow_fee_on_merchant, profiles(full_name)')
            .eq('allow_company_entry', true);
        _merchants = List<Map<String, dynamic>>.from(m);
        _merchantId =
            _merchants.isEmpty ? null : _merchants.first['merchant_id'] as String;
      }
      final c = await db
          .from('currencies')
          .select()
          .eq('is_active', true)
          .order('is_default', ascending: false);
      if (!mounted) return;
      setState(() {
        _routes = [for (final x in r) x['name'] as String];
        final names = {for (final x in r) x['id']: x['name'] as String};
        _fees = {
          for (final f in fr)
            if (names[f['route_id']] != null)
              '${names[f['route_id']]}|${f['currency']}': num.parse('${f['fee']}')
        };
        _currencies = List<Map<String, dynamic>>.from(c);
        _route = _routes.isEmpty ? null : _routes.first;
        _currency =
            _currencies.isEmpty ? null : _currencies.first['code'] as String;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      showError(context, e);
      setState(() => _loading = false);
    }
  }

  num? get _fee => _fees['$_route|$_currency'];

  bool get _canFee {
    if (!widget.onBehalf) return _canFeeOnMerchant;
    for (final m in _merchants) {
      if (m['merchant_id'] == _merchantId) {
        return m['allow_fee_on_merchant'] == true;
      }
    }
    return false;
  }

  String _value(String k) => latinDigits(_fields[k]!.text.trim());

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    if (widget.onBehalf && _merchantId == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('لا يوجد تاجر سمح للشركة بإضافة طلباته')));
      return;
    }
    if (_fee == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('لم تحدد الإدارة أجور هذا المسار بهذه العملة')));
      return;
    }
    setState(() => _busy = true);
    try {
      final whatsapp = _value('customer_phone_whatsapp');
      final created = await Supabase.instance.client.from('orders').insert({
        'customer_name': _value('customer_name'),
        'customer_city': _value('customer_city'),
        'customer_address': _value('customer_address'),
        'notes': _value('notes'),
        'customer_phone_call': _value('customer_phone_call'),
        'customer_phone_whatsapp':
            whatsapp.isEmpty ? _value('customer_phone_call') : whatsapp,
        'goods_price': num.parse(_value('goods_price')),
        'delivery_fee': _fee,
        'fee_payer': _canFee && _feeOnMerchant ? 'merchant' : 'customer',
        'route_tag': _route,
        'currency': _currency,
        'merchant_id': widget.onBehalf
            ? _merchantId
            : Supabase.instance.client.auth.currentUser!.id,
      }).select('id').single();
      if (_sent && !widget.onBehalf) {
        await Supabase.instance.client.rpc('mark_merchant_sent',
            params: {'p_order': created['id'], 'p_sent': true});
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم إنشاء الطلب')));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _input(String key, String label,
          {bool required = true, bool number = false, bool phone = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: _fields[key],
          keyboardType: number
              ? TextInputType.number
              : phone
                  ? TextInputType.phone
                  : TextInputType.text,
          decoration: InputDecoration(labelText: label),
          validator: (v) {
            final s = latinDigits(v?.trim() ?? '');
            if (required && s.isEmpty) return 'هذا الحقل مطلوب';
            final n = num.tryParse(s);
            if (number && (n == null || !n.isFinite || n < 0)) {
              return 'أدخل رقماً صحيحاً';
            }
            return null;
          },
        ),
      );

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_route == null || _currency == null) {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.onBehalf ? 'طلب جديد نيابةً عن تاجر' : 'طلب جديد')),
        body: const Center(
            child: Text('لا توجد مسارات أو عملات مفعّلة. تواصل مع الإدارة')),
      );
    }
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.onBehalf ? 'طلب جديد نيابةً عن تاجر' : 'طلب جديد')),
      body: Form(
        key: _form,
        child: CenteredBody(children: [
          if (widget.onBehalf) ...[
            if (_merchants.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                    'لا يوجد تاجر فعّل خيار "السماح للشركة بإضافة طلباتي". يفعّله التاجر من واجهته.',
                    style: TextStyle(color: Colors.red)),
              )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: DropdownButtonFormField<String>(
                  initialValue: _merchantId,
                  decoration: const InputDecoration(labelText: 'التاجر'),
                  items: [
                    for (final m in _merchants)
                      DropdownMenuItem(
                          value: m['merchant_id'] as String,
                          child: Text('${(m['profiles'] as Map?)?['full_name'] ?? '—'}'))
                  ],
                  onChanged: (v) => setState(() {
                    _merchantId = v;
                    if (!_canFee) _feeOnMerchant = false;
                  }),
                ),
              ),
          ],
          _input('customer_name', 'اسم العميل'),
          _input('customer_city', 'المدينة'),
          _input('customer_address', 'العنوان'),
          _input('customer_phone_call', 'هاتف العميل', phone: true),
          _input('customer_phone_whatsapp', 'واتساب (إن كان مختلفاً)',
              required: false, phone: true),
          DropdownButtonFormField<String>(
            initialValue: _route,
            decoration: const InputDecoration(labelText: 'المسار'),
            items: [
              for (final r in _routes)
                DropdownMenuItem(value: r, child: Text(r))
            ],
            onChanged: (v) => setState(() => _route = v ?? _route),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _currency,
            decoration: const InputDecoration(labelText: 'العملة'),
            items: [
              for (final c in _currencies)
                DropdownMenuItem(
                    value: c['code'] as String,
                    child: Text('${c['name']} (${c['code']})'))
            ],
            onChanged: (v) => setState(() => _currency = v ?? _currency),
          ),
          const SizedBox(height: 12),
          _input('goods_price', 'ثمن البضاعة', number: true),
          Card(
            child: ListTile(
              title: const Text('أجور التوصيل (تحددها الإدارة)'),
              trailing: Text(
                _fee == null ? 'غير محددة' : '${formatMoney(_fee!)} $_currency',
                style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: _fee == null ? Colors.red : null),
              ),
            ),
          ),
          if (_canFee) ...[
            const Text('من يدفع أجور التوصيل؟'),
            const SizedBox(height: 6),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('على العميل')),
                ButtonSegment(value: true, label: Text('على التاجر')),
              ],
              selected: {_feeOnMerchant},
              onSelectionChanged: (s) => setState(() => _feeOnMerchant = s.first),
            ),
            const SizedBox(height: 12),
          ],
          _input('notes', 'ملاحظات', required: false),
          if (!widget.onBehalf)
            SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('هل أرسلت الطلب إلى الشركة؟'),
            subtitle: Text(_sent ? 'نعم، تم إرساله' : 'لا، لم أرسله بعد'),
            value: _sent,
            onChanged: (v) => setState(() => _sent = v),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy || _fee == null ? null : _save,
            child: _busy
                ? const CircularProgressIndicator()
                : const Text('إنشاء الطلب'),
          ),
        ]),
      ),
    );
  }
}
