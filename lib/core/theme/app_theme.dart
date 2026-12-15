import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppTheme {
  static const red = Color(0xFFD90429);
  static const background = Color(0xFFF8F9FA);

  static ThemeData get light {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: red).copyWith(
        primary: red,
        surface: background,
        surfaceContainerLow: Colors.white,
      ),
      scaffoldBackgroundColor: background,
    );
    return base.copyWith(
      textTheme: GoogleFonts.cairoTextTheme(base.textTheme),
      appBarTheme: const AppBarTheme(
          backgroundColor: red, foregroundColor: Colors.white),
      inputDecorationTheme: const InputDecorationTheme(
          filled: true, fillColor: Colors.white, border: OutlineInputBorder()),
      filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50))),
    );
  }
}
