import 'package:flutter/material.dart';
import '../../../core/widgets/pin_dialog.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../../core/widgets/responsive_layout.dart';
import 'user_form_screen.dart';

const _roleNames = {'admin': 'إدارة', 'merchant': 'تاجر', 'driver': 'مندوب'};

class AdminUsersTab extends StatefulWidget {
  const AdminUsersTab({super.key});

  @override
  State<AdminUsersTab> createState() => _AdminUsersTabState();
}

class _AdminUsersTabState extends State<AdminUsersTab> {
  final _db = Supabase.instance.client;
  String? _role;

  Future<List<Map<String, dynamic>>> _users() async => List.from(
      await _db.from('profiles').select().order('created_at', ascending: false));

  Future<void> _open([Map<String, dynamic>? user]) async {
    final saved = await Navigator.push<bool>(context,
        MaterialPageRoute(builder: (_) => UserFormScreen(user: user)));
    if (saved == true && mounted) setState(() {});
  }

  Future<void> _toggle(Map<String, dynamic> user, bool active) async {
    await runSensitive(context, 'update_user_profile',
        {'p_user': user['id'], 'p_data': {'is_active': active}});
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Map<String, dynamic>>>(
        future: _users(),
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
          final me = _db.auth.currentUser?.id;
          final users =
              snap.data!.where((u) => _role == null || u['role'] == _role);
          return CenteredBody(children: [
            FilledButton.icon(
                onPressed: () => _open(),
                icon: const Icon(Icons.person_add),
                label: const Text('إضافة مستخدم')),
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              ChoiceChip(
                  label: const Text('الكل'),
                  selected: _role == null,
                  onSelected: (_) => setState(() => _role = null)),
              for (final e in _roleNames.entries)
                ChoiceChip(
                    label: Text(e.value),
                    selected: _role == e.key,
                    onSelected: (_) => setState(() => _role = e.key)),
            ]),
            const SizedBox(height: 8),
            for (final u in users)
              Card(
                child: ListTile(
                  title: Text(
                      (u['full_name'] as String).isEmpty ? 'بدون اسم' : '${u['full_name']}'),
                  subtitle: Text([
                    _roleNames[u['role']] ?? '${u['role']}',
                    '${u['phone_call']}',
                    if (u['role'] == 'driver')
                      'العمولة ${u['driver_commission_rate']}% • '
                          '${(u['assigned_routes'] as List).join('، ')}',
                  ].join(' • ')),
                  onTap: () => _open(u),
                  trailing: Switch(
                    value: u['is_active'] as bool,
                    onChanged: u['id'] == me ? null : (v) => _toggle(u, v),
                  ),
                ),
              ),
          ]);
        },
      );
}
