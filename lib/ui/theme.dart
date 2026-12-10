import 'package:flutter/material.dart';

/// 判分高亮配色（与研究报告 §1.4 一致）。
class JudgeColors {
  /// replace：写错
  static const Color replace = Color(0xFFD1242F);

  /// delete：漏写（灰 + 删除线）
  static const Color delete = Color(0xFF8A8F98);

  /// insert：多写
  static const Color insert = Color(0xFFBF6B00);

  static const Color replaceBg = Color(0x1AD1242F);
  static const Color insertBg = Color(0x1FBF6B00);
}

class AppColors {
  static const Color primary = Color(0xFF2F6FEB);
  static const Color success = Color(0xFF1A7F37);
  static const Color warning = Color(0xFF9A6700);
  static const Color muted = Color(0xFF8A8F98);
  static const Color line = Color(0xFFE3E5E8);
  static const Color soft = Color(0xFFF6F7F9);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.primary,
    brightness: Brightness.light,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.white,
    appBarTheme: const AppBarTheme(
      centerTitle: false,
      elevation: 0,
      scrolledUnderElevation: 0,
      backgroundColor: Colors.white,
      foregroundColor: Color(0xFF1F2328),
    ),
    listTileTheme: const ListTileThemeData(
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.soft,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    ),
  );
}
