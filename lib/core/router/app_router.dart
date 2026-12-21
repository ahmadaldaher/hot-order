import 'package:go_router/go_router.dart';
import '../../features/auth/screens/auth_gate.dart';
import '../../features/order/screens/order_scan_screen.dart';
import '../../features/scanner/screens/qr_scan_screen.dart';
import '../../features/tracking/screens/public_tracking_screen.dart';

final appRouter = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, __) => const AuthGate()),
    GoRoute(path: '/scan', builder: (_, __) => const QrScanScreen()),
    GoRoute(
      path: '/order/:code',
      builder: (_, state) =>
          OrderScanScreen(code: state.pathParameters['code'] ?? ''),
    ),
    GoRoute(
      path: '/track',
      builder: (_, state) =>
          PublicTrackingScreen(initialCode: state.uri.queryParameters['code']),
    ),
  ],
);
