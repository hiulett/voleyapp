import 'package:flutter/material.dart';

/// Paleta de alto contraste pensada para uso en cancha bajo el sol.
/// Texto principal casi negro sobre blanco (contraste > 15:1) y controles grandes.
abstract final class AppColors {
  static const ink = Color(0xFF0B1220);
  static const canvas = Color(0xFFFFFFFF);
  static const surface = Color(0xFFF1F4F9);
  static const primary = Color(0xFF0B3B8C);
  static const onPrimary = Color(0xFFFFFFFF);
  static const danger = Color(0xFFB3261E);
  static const success = Color(0xFF1B5E20);
  static const hairline = Color(0xFFB8C0CC);
}

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.light,
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    surface: AppColors.canvas,
    onSurface: AppColors.ink,
    error: AppColors.danger,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: AppColors.canvas,
  );

  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 56),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 56),
        side: const BorderSide(color: AppColors.ink, width: 1.5),
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
    ),
    listTileTheme: const ListTileThemeData(
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: AppColors.ink,
      ),
    ),
  );
}
