import 'package:flutter/material.dart';

/// BusinessPilot's shared visual language.
/// Warm neutrals and understated bronze accents keep numbers easy to read.
class AppColors {
  static const navy = Color(0xFF172C30);
  static const blue = Color(0xFF245B57);
  static const softBlue = Color(0xFFEAF2EF);
  static const muted = Color(0xFF667778);
  static const canvas = Color(0xFFF7F7F2);
  static const border = Color(0xFFE3E8E1);

  static const gold = Color(0xFFAC8956);
  static const deep = Color(0xFF10282B);
  static const mint = Color(0xFFDCECE5);
  static const paleGold = Color(0xFFF6F0E4);
  static const danger = Color(0xFFB14F4C);
}

class AppTheme {
  static ThemeData get light {
    const radius = 16.0;
    const inputRadius = BorderRadius.all(Radius.circular(14));
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.blue,
      brightness: Brightness.light,
      surface: Colors.white,
    ).copyWith(
      primary: AppColors.blue,
      onPrimary: Colors.white,
      secondary: AppColors.gold,
      onSecondary: AppColors.deep,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: AppColors.canvas,
      outline: AppColors.border,
      onSurface: AppColors.navy,
      error: AppColors.danger,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.canvas,
      fontFamily: 'Roboto',
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      dividerTheme: const DividerThemeData(
        color: AppColors.border, thickness: 1, space: 1,
      ),
      textTheme: const TextTheme(
        displaySmall: TextStyle(fontSize: 34, fontWeight: FontWeight.w700,
          color: AppColors.navy, letterSpacing: -1.1, height: 1.15),
        headlineMedium: TextStyle(fontSize: 27, fontWeight: FontWeight.w700,
          color: AppColors.navy, letterSpacing: -0.7),
        headlineSmall: TextStyle(fontSize: 23, fontWeight: FontWeight.w700,
          color: AppColors.navy, letterSpacing: -0.55),
        titleLarge: TextStyle(fontSize: 19, fontWeight: FontWeight.w700,
          color: AppColors.navy, letterSpacing: -0.35),
        titleMedium: TextStyle(fontSize: 15, fontWeight: FontWeight.w700,
          color: AppColors.navy),
        bodyLarge: TextStyle(fontSize: 15, color: AppColors.navy, height: 1.5),
        bodyMedium: TextStyle(fontSize: 14, color: AppColors.navy, height: 1.45),
        bodySmall: TextStyle(fontSize: 12.5, color: AppColors.muted, height: 1.4),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.canvas,
        foregroundColor: AppColors.navy,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: AppColors.border),
        ),
      ),
      inputDecorationTheme: const InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        isDense: true,
        contentPadding: EdgeInsets.symmetric(horizontal: 15, vertical: 15),
        hintStyle: TextStyle(color: AppColors.muted),
        labelStyle: TextStyle(color: AppColors.muted),
        floatingLabelStyle: TextStyle(color: AppColors.blue),
        border: OutlineInputBorder(borderRadius: inputRadius,
          borderSide: BorderSide(color: AppColors.border)),
        enabledBorder: OutlineInputBorder(borderRadius: inputRadius,
          borderSide: BorderSide(color: AppColors.border)),
        focusedBorder: OutlineInputBorder(borderRadius: inputRadius,
          borderSide: BorderSide(color: AppColors.blue, width: 1.5)),
        errorBorder: OutlineInputBorder(borderRadius: inputRadius,
          borderSide: BorderSide(color: AppColors.danger)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          backgroundColor: AppColors.blue,
          foregroundColor: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 46),
          elevation: 0,
          backgroundColor: AppColors.softBlue,
          foregroundColor: AppColors.blue,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius)),
          textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 43),
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 10),
          foregroundColor: AppColors.blue,
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius)),
          textStyle: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppColors.blue,
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        elevation: 12,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        titleTextStyle: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700,
          color: AppColors.navy),
        contentTextStyle: const TextStyle(fontSize: 14,
          color: AppColors.muted, height: 1.5),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.softBlue,
        labelStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600,
          color: AppColors.blue),
        side: BorderSide.none,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
      ),
      navigationDrawerTheme: const NavigationDrawerThemeData(
        backgroundColor: Colors.white,
      ),
    );
  }
}
