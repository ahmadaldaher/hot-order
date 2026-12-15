import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/errors/error_handler.dart';
import '../../admin/screens/admin_home_screen.dart';
import '../../driver/screens/driver_home_screen.dart';
import '../../merchant/screens/merchant_home_screen.dart';
import '../providers/auth_providers.dart';
import 'login_screen.dart';
import 'role_home_screen.dart';

Future<void> signOut(BuildContext context) async {
  try {
    await Supabase.instance.client.auth.signOut();
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(userIdProvider) == null) return const LoginScreen();
    return ref.watch(profileProvider).when(
          skipLoadingOnReload: false,
          loading: () => const Scaffold(
              body: Center(child: CircularProgressIndicator())),
          error: (e, _) => _message(context, errorMessage(e),
              () => ref.invalidate(profileProvider)),
          data: (p) {
            if (p == null) return const LoginScreen();
            if (!p.isActive) {
              return _message(context, 'حسابك بانتظار تفعيل الإدارة',
                  () => ref.invalidate(profileProvider));
            }
            if (p.role == 'merchant') {
              return MerchantHomeScreen(key: ValueKey(p.id), profile: p);
            }
            if (p.role == 'admin') {
              return AdminHomeScreen(key: ValueKey(p.id), profile: p);
            }
            if (p.role == 'driver') {
              return DriverHomeScreen(key: ValueKey(p.id), profile: p);
            }
            return RoleHomeScreen(profile: p);
          },
        );
  }

  Widget _message(BuildContext context, String text, VoidCallback retry) =>
      Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
                onPressed: retry, child: const Text('إعادة المحاولة')),
            TextButton(
                onPressed: () => signOut(context),
                child: const Text('تسجيل الخروج')),
          ]),
        ),
      );
}
