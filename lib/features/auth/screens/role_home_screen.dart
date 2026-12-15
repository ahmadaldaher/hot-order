import 'package:flutter/material.dart';
import '../../../shared/models/profile.dart';
import 'auth_gate.dart';

class RoleHomeScreen extends StatelessWidget {
  const RoleHomeScreen({super.key, required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final (title, icon) = switch (profile.role) {
      'admin' => ('لوحة الإدارة', Icons.admin_panel_settings),
      'driver' => ('واجهة المندوب', Icons.delivery_dining),
      _ => ('واجهة التاجر', Icons.storefront),
    };
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: [
        IconButton(
          tooltip: 'تسجيل الخروج',
          onPressed: () => signOut(context),
          icon: const Icon(Icons.logout),
        ),
      ]),
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 64),
          Text('أهلاً ${profile.fullName}'),
          const Text('شاشات هذا الدور تُضاف في الدفعة التالية'),
        ]),
      ),
    );
  }
}
