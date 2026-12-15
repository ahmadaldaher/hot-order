import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../merchant/screens/new_order_screen.dart' show latinDigits;

class UserFormScreen extends StatefulWidget {
  const UserFormScreen({super.key, this.user});
  final Map<String, dynamic>? user;

  @override
  State<UserFormScreen> createState() => _UserFormScreenState();
}

class _UserFormScreenState extends State<UserFormScreen> {
  final _db = Supabase.instance.client;
  final _form = GlobalKey<FormState>();
  late final bool _edit = widget.user != null;
  late final bool _self = widget.user?['id'] == _db.auth.currentUser?.id;
  late final _c = {
    for (final k in [
      'full_name',
      'phone_call',
      'phone_whatsapp',
      'city',
      'address',
      'email',
      'password',
      'rate'
    ])
      k: TextEditingController(
          text: k == 'rate'
              ? '${widget.user?['driver_commission_rate'] ?? 0}'
              : '${widget.user?[k] ?? ''}')
  };
  late String _role = widget.user?['role'] as String? ?? 'merchant';
  late final Set<String> _routes = {
    for (final r in (widget.user?['assigned_routes'] as List? ?? [])) '$r'
  };
  List<String> _allRoutes = [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loadRoutes();
  }

  Future<void> _loadRoutes() async {
    try {
      final rows =
          await _db.from('routes').select('name').eq('is_active', true).order('id');
      if (!mounted) return;
      setState(() => _allRoutes = {
            for (final r in rows) r['name'] as String,
            ..._routes,
          }.toList());
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  String _v(String k) => latinDigits(_c[k]!.text.trim());

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final isDriver = _role == 'driver';
      final data = {
        'full_name': _c['full_name']!.text.trim(),
        'phone_call': _v('phone_call'),
        'phone_whatsapp':
            _v('phone_whatsapp').isEmpty ? _v('phone_call') : _v('phone_whatsapp'),
        'city': _c['city']!.text.trim(),
        'address': _c['address']!.text.trim(),
        'role': _role,
        'assigned_routes': isDriver ? _routes.toList() : <String>[],
        'driver_commission_rate': isDriver ? num.parse(_v('rate')) : 0,
      };
      if (_edit) {
        final rows = await _db
            .from('profiles')
            .update(data)
            .eq('id', widget.user!['id'])
            .select();
        if (rows.isEmpty) throw StateError('no rows');
      } else {
        await _db.functions.invoke('admin-users',
            body: {...data, 'email': _v('email'), 'password': _c['password']!.text});
      }
      if (mounted) Navigator.pop(context, true);
    } on FunctionException catch (e) {
      final d = e.details;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(d is Map && d['error'] is String
                ? d['error'] as String
                : 'تعذر إنشاء الحساب')));
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(String key, String label,
          {bool required = true,
          bool obscure = false,
          bool ltr = false,
          String? Function(String)? check}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          controller: _c[key],
          obscureText: obscure,
          textDirection: ltr ? TextDirection.ltr : null,
          decoration: InputDecoration(labelText: label),
          validator: (v) {
            final s = (v ?? '').trim();
            if (required && s.isEmpty) return 'هذا الحقل مطلوب';
            return check?.call(latinDigits(s));
          },
        ),
      );

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_edit ? 'تعديل مستخدم' : 'مستخدم جديد')),
        body: Form(
          key: _form,
          child: CenteredBody(children: [
            if (!_edit) ...[
              _field('email', 'البريد الإلكتروني',
                  ltr: true,
                  check: (s) => s.contains('@') ? null : 'بريد غير صحيح'),
              _field('password', 'كلمة مرور مؤقتة (8 أحرف فأكثر)',
                  obscure: true,
                  ltr: true,
                  check: (s) => s.length >= 8 ? null : 'كلمة المرور قصيرة'),
            ],
            _field('full_name', 'الاسم'),
            _field('phone_call', 'هاتف الاتصال'),
            _field('phone_whatsapp', 'واتساب (إن كان مختلفاً)', required: false),
            _field('city', 'المدينة', required: false),
            _field('address', 'العنوان', required: false),
            DropdownButtonFormField<String>(
              initialValue: _role,
              decoration: const InputDecoration(labelText: 'الدور'),
              items: const [
                DropdownMenuItem(value: 'merchant', child: Text('تاجر')),
                DropdownMenuItem(value: 'driver', child: Text('مندوب')),
                DropdownMenuItem(value: 'admin', child: Text('إدارة')),
              ],
              onChanged: _self ? null : (v) => setState(() => _role = v ?? _role),
            ),
            const SizedBox(height: 12),
            if (_role == 'driver') ...[
              _field('rate', 'نسبة المندوب من أجور التوصيل %',
                  check: (s) {
                final n = num.tryParse(s);
                return n != null && n >= 0 && n <= 100 ? null : 'من 0 إلى 100';
              }),
              const Text('المسارات التي يغطيها'),
              Wrap(spacing: 8, children: [
                for (final r in _allRoutes)
                  FilterChip(
                    label: Text(r),
                    selected: _routes.contains(r),
                    onSelected: (on) =>
                        setState(() => on ? _routes.add(r) : _routes.remove(r)),
                  ),
              ]),
              const SizedBox(height: 12),
            ],
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const CircularProgressIndicator()
                  : Text(_edit ? 'حفظ التعديلات' : 'إنشاء الحساب'),
            ),
          ]),
        ),
      );
}
