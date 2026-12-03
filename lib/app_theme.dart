import 'package:flutter/material.dart';
import 'db.dart';

/// A colour scheme the app can be dressed in. Every palette has a light and
/// a dark version.
class ThemePalette {
  final String id, name;
  final Color seed;
  const ThemePalette(this.id, this.name, this.seed);
}

/// Palette, light/dark/system and pure black. The choices are kept on this
/// device.
class AppTheme {
  static const palettes = [
    ThemePalette('forest', 'Forest', Color(0xFF2F6F5E)),
    ThemePalette('ocean', 'Ocean', Color(0xFF1E6091)),
    ThemePalette('sky', 'Sky', Color(0xFF0288D1)),
    ThemePalette('violet', 'Violet', Color(0xFF6750A4)),
    ThemePalette('berry', 'Berry', Color(0xFF9C2F6B)),
    ThemePalette('rose', 'Rose', Color(0xFFD6336C)),
    ThemePalette('sunset', 'Sunset', Color(0xFFE0662B)),
    ThemePalette('amber', 'Amber', Color(0xFFB8860B)),
    ThemePalette('lime', 'Lime', Color(0xFF6B8E23)),
    ThemePalette('graphite', 'Graphite', Color(0xFF546E7A)),
  ];

  static final ValueNotifier<ThemeMode> mode = ValueNotifier(ThemeMode.system);
  static final ValueNotifier<String> palette = ValueNotifier('forest');
  static final ValueNotifier<bool> pureBlack = ValueNotifier(false);

  /// Anything in the app that should redraw when the look changes.
  static Listenable get changes => Listenable.merge([mode, palette, pureBlack]);

  /// Reads the saved choices (call once the database is open).
  static void load() {
    final db = AppDb.instance;
    final s = db.getSetting('theme_mode');
    mode.value = s == 'light'
        ? ThemeMode.light
        : (s == 'dark' ? ThemeMode.dark : ThemeMode.system);
    final p = db.getSetting('theme_palette');
    if (p != null && palettes.any((x) => x.id == p)) palette.value = p;
    pureBlack.value = db.getSetting('theme_black') == '1';
  }

  static void setMode(ThemeMode m) {
    mode.value = m;
    AppDb.instance.setSetting('theme_mode',
        m == ThemeMode.light ? 'light' : (m == ThemeMode.dark ? 'dark' : 'system'));
  }

  static void setPalette(String id) {
    palette.value = id;
    AppDb.instance.setSetting('theme_palette', id);
  }

  static void setPureBlack(bool v) {
    pureBlack.value = v;
    AppDb.instance.setSetting('theme_black', v ? '1' : '0');
  }

  static Color get seed =>
      palettes.firstWhere((p) => p.id == palette.value, orElse: () => palettes.first).seed;

  /// The roundness of cards (use it for anything that sits on a card).
  static const double cardRadius = 20;

  static ThemeData light() => _dress(_baseLight());

  static ThemeData dark() => _dress(_baseDark());

  /// The same shapes, spacing and transitions for every screen.
  static ThemeData _dress(ThemeData t) {
    final cs = t.colorScheme;
    // the Inter typeface that comes with the app (see pubspec.yaml)
    final tt = t.textTheme.apply(fontFamily: 'Inter');
    final round12 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    return t.copyWith(
      // cards: one roundness, a soft outline instead of shadows
      cardTheme: CardThemeData(
        elevation: 0,
        color: cs.surfaceContainer,
        margin: const EdgeInsets.symmetric(vertical: 6),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(cardRadius),
          side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.45)),
        ),
      ),
      // screens fade and slide a little instead of zooming
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
      }),
      appBarTheme: t.appBarTheme.copyWith(centerTitle: false, scrolledUnderElevation: 0),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dividerTheme: DividerThemeData(
        space: 1,
        thickness: 1,
        color: cs.outlineVariant.withValues(alpha: 0.6),
      ),
      listTileTheme: const ListTileThemeData(contentPadding: EdgeInsets.symmetric(horizontal: 16)),
      chipTheme: t.chipTheme.copyWith(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: round12, minimumSize: const Size(0, 44)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(shape: round12, minimumSize: const Size(0, 44)),
      ),
      // one scale for text: big numbers heavy, titles medium, small print calm
      textTheme: tt.copyWith(
        headlineMedium: tt.headlineMedium?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.5),
        headlineSmall: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.3),
        titleLarge: tt.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
        titleMedium: tt.titleMedium?.copyWith(fontWeight: FontWeight.w600),
        titleSmall: tt.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        bodyMedium: tt.bodyMedium?.copyWith(height: 1.35),
        labelLarge: tt.labelLarge?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }

  static ThemeData _baseLight() => ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.light,
      );

  static ThemeData _baseDark() {
    if (!pureBlack.value) {
      return ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
      );
    }
    // black background, good for OLED screens
    final cs = ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.dark)
        .copyWith(surface: Colors.black);
    return ThemeData(
      useMaterial3: true,
      colorScheme: cs,
      scaffoldBackgroundColor: Colors.black,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.black,
        surfaceTintColor: Colors.transparent,
      ),
      navigationBarTheme: const NavigationBarThemeData(backgroundColor: Colors.black),
    );
  }
}
