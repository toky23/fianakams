import 'package:flutter/material.dart';

/// Palette Fianakams : identité vert forêt sur fond clair.
abstract final class FkColors {
  static const forest = Color(0xFF1E5631);
  static const forestDark = Color(0xFF143D22);
  static const forestSoft = Color(0xFFE3EFE6);
  static const background = Color(0xFFF4F7F5);
  static const surface = Color(0xFFFFFFFF);
  static const border = Color(0xFFE2E8E4);
  static const text = Color(0xFF1B2A21);
  static const textMuted = Color(0xFF5F6F66);

  static const success = Color(0xFF2E7D32);
  static const warning = Color(0xFFB26A00);
  static const danger = Color(0xFFC0392B);
  static const info = Color(0xFF2B6CB0);
  static const neutral = Color(0xFF6B7A72);

  /// Accents des cartes d'indicateurs.
  static const earth = Color(0xFF9C6B30);
  static const teal = Color(0xFF16807A);
  static const terracotta = Color(0xFFC0573E);
}

abstract final class FkSpacing {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 16.0;
  static const lg = 24.0;
  static const xl = 32.0;
}

abstract final class FkRadius {
  static const card = 16.0;
  static const control = 12.0;
  static const pill = 999.0;
}

/// Ombre discrète partagée par les cartes.
const fkCardShadow = [BoxShadow(color: Color(0x0F1B2A21), blurRadius: 18, offset: Offset(0, 6))];

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: FkColors.forest, brightness: Brightness.light).copyWith(
    primary: FkColors.forest,
    onPrimary: Colors.white,
    primaryContainer: FkColors.forestSoft,
    onPrimaryContainer: FkColors.forestDark,
    surface: FkColors.surface,
    onSurface: FkColors.text,
    onSurfaceVariant: FkColors.textMuted,
    outline: FkColors.neutral,
    outlineVariant: FkColors.border,
    error: FkColors.danger,
    tertiaryContainer: const Color(0xFFFFF1D6),
    onTertiaryContainer: const Color(0xFF5C3B00),
  );

  final base = ThemeData(useMaterial3: true, colorScheme: scheme);
  final text = base.textTheme.apply(bodyColor: FkColors.text, displayColor: FkColors.text);
  final controlShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(FkRadius.control));

  return base.copyWith(
    scaffoldBackgroundColor: FkColors.background,
    textTheme: text.copyWith(
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
      bodySmall: text.bodySmall?.copyWith(color: FkColors.textMuted),
    ),
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      backgroundColor: FkColors.background,
      surfaceTintColor: Colors.transparent,
      foregroundColor: FkColors.text,
      elevation: 0,
      scrolledUnderElevation: 0,
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: FkColors.surface,
      surfaceTintColor: Colors.transparent,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(FkRadius.card),
        side: const BorderSide(color: FkColors.border),
      ),
    ),
    dividerTheme: const DividerThemeData(color: FkColors.border, space: 1),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: FkSpacing.md),
      minVerticalPadding: 12,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: FkColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FkRadius.control),
        borderSide: const BorderSide(color: FkColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FkRadius.control),
        borderSide: const BorderSide(color: FkColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(FkRadius.control),
        borderSide: const BorderSide(color: FkColors.forest, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48), shape: controlShape),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(48, 48),
        shape: controlShape,
        side: const BorderSide(color: FkColors.border),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: controlShape)),
    chipTheme: base.chipTheme.copyWith(
      side: const BorderSide(color: FkColors.border),
      backgroundColor: FkColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(FkRadius.pill)),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        selectedBackgroundColor: FkColors.forestSoft,
        selectedForegroundColor: FkColors.forestDark,
        side: const BorderSide(color: FkColors.border),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: FkColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: FkColors.forestSoft,
      height: 68,
      labelTextStyle: WidgetStatePropertyAll(text.labelMedium),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: FkColors.forest,
      unselectedLabelColor: FkColors.textMuted,
      indicatorColor: FkColors.forest,
      dividerColor: FkColors.border,
    ),
    dataTableTheme: DataTableThemeData(
      headingRowColor: const WidgetStatePropertyAll(FkColors.background),
      headingTextStyle: text.labelLarge?.copyWith(color: FkColors.textMuted, fontWeight: FontWeight.w600),
      dataRowMinHeight: 52,
      dataRowMaxHeight: 60,
      dividerThickness: 1,
      horizontalMargin: FkSpacing.md,
      columnSpacing: FkSpacing.lg,
    ),
  );
}

/// Couleurs du bandeau signalant les données fictives.
extension FictitiousDataColors on ColorScheme {
  Color get fictitiousBackground => tertiaryContainer;
  Color get fictitiousForeground => onTertiaryContainer;
}
