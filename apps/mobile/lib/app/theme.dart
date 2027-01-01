import 'package:flutter/material.dart';

/// Design system «Cancha al mediodía» (proyecto Stitch «VoleyApp — Cancha»).
/// Papel cálido + superficies blancas con borde de 1px, tinta navy, un único acento
/// naranja quemado y tipografía deportiva condensada para titulares y cifras.
abstract final class AppColors {
  // Neutros
  static const ink = Color(
    0xFF101B2D,
  ); // Navy Ink: texto, iconos, contornos, selección
  static const inkSoft = Color(0xFF5A6B80); // Steel Muted: texto secundario
  static const paper = Color(0xFFF7F5F0); // Paper Canvas: fondo de la app
  static const canvas = Color(
    0xFFFFFFFF,
  ); // Pure Surface: tarjetas, hojas, inputs
  static const surface = Color(
    0xFFF3EFE7,
  ); // Sand Tint: rellenos suaves, stat tiles
  static const hairline = Color(0xFFDCE1E8); // Bordes de 1px y divisores

  // Acento único
  static const primary = Color(0xFFC2410C); // Signal Burnt Orange
  static const primaryPressed = Color(0xFFA8380A);
  static const primaryTint = Color(0xFFFBE7DB);
  static const onPrimary = Color(0xFFFFFFFF);

  // Tono estructural secundario
  static const navy = Color(0xFF12325B); // Court Navy
  static const navyTint = Color(0xFFE8EEF6);

  // Funcionales
  static const success = Color(0xFF1F7A4D);
  static const successTint = Color(0xFFE3F1E8);
  static const warning = Color(0xFF8A4B00);
  static const warningTint = Color(0xFFFFF1DC);
  static const danger = Color(0xFFB3261E);
  static const dangerTint = Color(0xFFFBE5E3);
  static const gold = Color(0xFFB8860B);
  static const goldTint = Color(0xFFFBF1D3);

  static const focusRing = Color(0x2EC2410C); // rgba(194, 65, 12, 0.18)
  static const whisperShadow = Color(0x0D101B2D); // rgba(16, 27, 45, 0.05)
}

const String kDisplayFont = 'BarlowCondensed';
const String kBodyFont = 'DMSans';

/// Texto de chips: blanco sobre tinta cuando está seleccionado; tinta sobre blanco cuando no.
TextStyle _chipLabelStyle(Set<WidgetState> states) => TextStyle(
  fontFamily: kBodyFont,
  fontSize: 13,
  fontWeight: FontWeight.w700,
  color: states.contains(WidgetState.selected)
      ? AppColors.canvas
      : AppColors.ink,
);

ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.light,
    primary: AppColors.primary,
    onPrimary: AppColors.onPrimary,
    secondary: AppColors.navy,
    onSecondary: AppColors.onPrimary,
    surface: AppColors.canvas,
    onSurface: AppColors.ink,
    error: AppColors.danger,
    onError: AppColors.onPrimary,
    outline: AppColors.hairline,
    outlineVariant: AppColors.hairline,
    surfaceContainerHighest: AppColors.surface,
    surfaceContainerHigh: AppColors.surface,
    surfaceContainer: AppColors.surface,
    surfaceContainerLow: AppColors.paper,
    surfaceContainerLowest: AppColors.canvas,
  );

  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: kBodyFont,
    scaffoldBackgroundColor: AppColors.paper,
    splashFactory: InkSparkle.splashFactory,
  );

  final textTheme = base.textTheme
      .apply(
        bodyColor: AppColors.ink,
        displayColor: AppColors.ink,
        fontFamily: kBodyFont,
      )
      .copyWith(
        displayLarge: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 46,
          fontWeight: FontWeight.w800,
          height: 1.0,
          color: AppColors.ink,
        ),
        displayMedium: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 38,
          fontWeight: FontWeight.w800,
          height: 1.02,
          color: AppColors.ink,
        ),
        headlineMedium: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 32,
          fontWeight: FontWeight.w700,
          height: 1.08,
          color: AppColors.ink,
        ),
        headlineSmall: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 27,
          fontWeight: FontWeight.w700,
          height: 1.1,
          color: AppColors.ink,
        ),
        titleLarge: const TextStyle(
          fontFamily: kDisplayFont,
          fontSize: 23,
          fontWeight: FontWeight.w700,
          height: 1.12,
          color: AppColors.ink,
        ),
        titleMedium: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
        titleSmall: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
        bodyLarge: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 16,
          fontWeight: FontWeight.w400,
          height: 1.4,
          color: AppColors.ink,
        ),
        bodyMedium: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 15,
          fontWeight: FontWeight.w400,
          height: 1.4,
          color: AppColors.ink,
        ),
        bodySmall: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 13,
          fontWeight: FontWeight.w500,
          height: 1.35,
          color: AppColors.inkSoft,
        ),
        labelLarge: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
        labelMedium: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
        labelSmall: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.1,
          color: AppColors.inkSoft,
        ),
      );

  final roundedShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );

  return base.copyWith(
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.paper,
      foregroundColor: AppColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontSize: 26,
        fontWeight: FontWeight.w800,
      ),
      iconTheme: const IconThemeData(color: AppColors.ink),
    ),
    cardTheme: CardThemeData(
      color: AppColors.canvas,
      surfaceTintColor: Colors.transparent,
      shadowColor: AppColors.whisperShadow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AppColors.hairline),
      ),
    ),
    dividerTheme: const DividerThemeData(
      color: AppColors.hairline,
      thickness: 1,
      space: 1,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            minimumSize: const Size(64, 56),
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.onPrimary,
            disabledBackgroundColor: const Color(0xFFE3D5CC),
            disabledForegroundColor: Colors.white70,
            elevation: 0,
            shape: roundedShape,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            textStyle: const TextStyle(
              fontFamily: kBodyFont,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ).copyWith(
            backgroundColor: WidgetStateProperty.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) {
                return const Color(0xFFE3D5CC);
              }
              if (states.contains(WidgetState.pressed)) {
                return AppColors.primaryPressed;
              }
              return AppColors.primary;
            }),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 56),
        foregroundColor: AppColors.ink,
        backgroundColor: AppColors.canvas,
        side: const BorderSide(color: AppColors.ink, width: 1.5),
        shape: roundedShape,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: AppColors.primary,
        textStyle: const TextStyle(
          fontFamily: kBodyFont,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
        shape: roundedShape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.canvas,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: const TextStyle(
        color: Color(0xFF98A4B5),
        fontWeight: FontWeight.w400,
      ),
      labelStyle: const TextStyle(
        color: AppColors.inkSoft,
        fontWeight: FontWeight.w600,
      ),
      floatingLabelStyle: const TextStyle(
        color: AppColors.ink,
        fontWeight: FontWeight.w700,
      ),
      helperStyle: const TextStyle(color: AppColors.inkSoft, fontSize: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.hairline, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.hairline, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.primary, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.danger, width: 1.5),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 70,
      indicatorColor: AppColors.primaryTint,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontFamily: kBodyFont,
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w800
              : FontWeight.w600,
          color: states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.inkSoft,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 25,
          color: states.contains(WidgetState.selected)
              ? AppColors.primary
              : AppColors.inkSoft,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.ink
              : AppColors.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.canvas
              : AppColors.ink,
        ),
        side: const WidgetStatePropertyAll(
          BorderSide(color: AppColors.hairline),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamily: kBodyFont,
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.canvas,
      selectedColor: AppColors.ink,
      secondarySelectedColor: AppColors.ink,
      side: const BorderSide(color: AppColors.hairline),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      // Ojo: en ChoiceChip el texto del chip NO seleccionado toma secondaryLabelStyle;
      // ambos resolvers deben dar tinta oscura cuando no está seleccionado (si no, queda blanco sobre blanco).
      labelStyle: WidgetStateTextStyle.resolveWith(_chipLabelStyle),
      secondaryLabelStyle: WidgetStateTextStyle.resolveWith(_chipLabelStyle),
      checkmarkColor: AppColors.canvas,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: const TextStyle(
        fontFamily: kBodyFont,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        color: AppColors.canvas,
      ),
      actionTextColor: const Color(0xFFFFB59A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      insetPadding: const EdgeInsets.all(14),
      elevation: 2,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.canvas,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: const TextStyle(
        fontFamily: kDisplayFont,
        fontSize: 26,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      contentTextStyle: const TextStyle(
        fontFamily: kBodyFont,
        fontSize: 15,
        height: 1.4,
        color: AppColors.ink,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.canvas,
      modalBackgroundColor: AppColors.canvas,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: AppColors.hairline,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.primary,
      linearTrackColor: Color(0xFFE7E1D7),
      circularTrackColor: Colors.transparent,
      linearMinHeight: 8,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: AppColors.ink,
      textColor: AppColors.ink,
      titleTextStyle: TextStyle(
        fontFamily: kBodyFont,
        fontSize: 16,
        fontWeight: FontWeight.w700,
        color: AppColors.ink,
      ),
      subtitleTextStyle: TextStyle(
        fontFamily: kBodyFont,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: AppColors.inkSoft,
      ),
    ),
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: AppColors.primary,
      selectionColor: AppColors.primaryTint,
      selectionHandleColor: AppColors.primary,
    ),
    checkboxTheme: CheckboxThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      side: const BorderSide(color: AppColors.inkSoft, width: 1.5),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.canvas
            : AppColors.inkSoft,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? AppColors.primary
            : AppColors.hairline,
      ),
    ),
    iconTheme: const IconThemeData(color: AppColors.ink),
  );
}
