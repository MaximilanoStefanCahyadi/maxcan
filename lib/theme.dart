import 'ui.dart';
import 'tokens.dart';
export 'format.dart';

class AppColors {
  AppColors._();

  static const teal = ClayColors.primary;
  static const primaryDeep = ClayColors.primaryDeep;
  static const red = Color(0xFFB84A50);
  static const blue = Color(0xFF557DB9);
  static const orange = Color(0xFFD68632);
  static const green = Color(0xFF568C76);
  static const gold = ClayColors.accentDark;
  static const panel = ClayColors.background;
  static const card = ClayColors.surface;
  static const field = Color(0xFFEEF3FB);
  static const textPrimary = ClayColors.textPrimary;
  static const dim = ClayColors.textSecondary;
}

ThemeData buildTheme() {
  final base = ThemeData(
    brightness: Brightness.light,
    useMaterial3: true,
    fontFamily: 'DMSans',
  );
  return base.copyWith(
    scaffoldBackgroundColor: ClayColors.background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: ClayColors.primary,
      brightness: Brightness.light,
    ).copyWith(
      primary: ClayColors.primaryDeep,
      surface: ClayColors.background,
      onSurface: ClayColors.textPrimary,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: ClayColors.textPrimary,
      displayColor: ClayColors.textPrimary,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: ClayColors.background,
      foregroundColor: ClayColors.textPrimary,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ClayColors.background,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: ClayColors.textPrimary,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
