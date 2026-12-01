import 'package:flutter/material.dart';

class Brand {
  static const primary = Color(0xFF147D70);
  static const primarySoft = Color(0xFFDCEFE8);
  static const ink = Color(0xFF173B36);
  static const muted = Color(0xFF667C76);
  static const line = Color(0xFFDCE8E2);
  static const surface = Color(0xFFF3F8F5);
  static const amber = Color(0xFFC89545);
  static const danger = Color(0xFFB94A48);
  static const ok = Color(0xFF36866B);
  static const owner = Color(0xFF587E75);
  static const admin = Color(0xFFAD7840);
}

Color tint(Color c, double opacity) => c.withAlpha((opacity * 255).round());

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.primary,
    brightness: Brightness.light,
    surface: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.surface,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: Brand.ink,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

InputDecoration inputDeco(String label, {IconData? icon, String? hint}) =>
    InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon),
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Brand.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Brand.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Brand.primary, width: 1.6),
      ),
    );
