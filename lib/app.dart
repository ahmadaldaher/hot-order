import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

class HotOrderApp extends StatelessWidget {
  const HotOrderApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'HOT ORDER',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: appRouter,
      );
}
