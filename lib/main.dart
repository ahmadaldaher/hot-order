import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'app.dart';
import 'core/config/env.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Env.url.isEmpty || Env.anonKey.isEmpty) {
      throw StateError('missing env');
    }
    await Supabase.initialize(url: Env.url, anonKey: Env.anonKey);
    runApp(const ProviderScope(child: HotOrderApp()));
  } catch (e) {
    debugPrint('$e');
    runApp(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text('تعذر تشغيل التطبيق. تحقق من رابط ومفتاح Supabase.',
              textDirection: TextDirection.rtl),
        ),
      ),
    ));
  }
}
