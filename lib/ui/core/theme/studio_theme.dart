import 'package:material_ui/material_ui.dart';

/// Compact live UI configuration that server-driven A2UI actions
/// (`action.name == "apply_ui_theme"`) can update at runtime.
@immutable
class StudioUiPreferences {
  const StudioUiPreferences({
    this.accentName = 'indigo',
    this.density = 'compact',
    this.canvasMaxWidth = 760,
    this.darkMode = true,
  });

  final String accentName; // 'indigo' | 'emerald' | 'cyan' | 'amber' | 'rose'
  final String density; // 'compact' | 'comfortable'
  final double canvasMaxWidth;
  final bool darkMode;

  Color get seedColor => StudioTheme.colorForAccent(accentName);

  VisualDensity get visualDensity =>
      density == 'comfortable' ? VisualDensity.standard : VisualDensity.compact;

  StudioUiPreferences copyWith({
    String? accentName,
    String? density,
    double? canvasMaxWidth,
    bool? darkMode,
  }) {
    return StudioUiPreferences(
      accentName: accentName ?? this.accentName,
      density: density ?? this.density,
      canvasMaxWidth: canvasMaxWidth ?? this.canvasMaxWidth,
      darkMode: darkMode ?? this.darkMode,
    );
  }
}

/// Compact obsidian theme inspired by Antigravity's focused desktop workspace.
class StudioTheme {
  static const Color seed = Color(0xFF6366F1);
  static const Color accentEmerald = Color(0xFF10B981);
  static const Color accentCyan = Color(0xFF06B6D4);
  static const Color accentAmber = Color(0xFFF59E0B);
  static const Color accentRose = Color(0xFFF43F5E);

  static const Color obsidianBg = Color(0xFF0A0C10);
  static const Color obsidianSurface = Color(0xFF11141B);
  static const Color obsidianElevated = Color(0xFF161A23);

  static Color colorForAccent(String name) {
    final normalized = name.trim().toLowerCase();
    switch (normalized) {
      case 'emerald':
      case 'green':
        return accentEmerald;
      case 'cyan':
      case 'teal':
        return accentCyan;
      case 'amber':
      case 'orange':
        return accentAmber;
      case 'rose':
      case 'pink':
      case 'red':
        return accentRose;
      default:
        if (normalized.startsWith('#') && normalized.length == 7) {
          final parsed = int.tryParse(normalized.substring(1), radix: 16);
          if (parsed != null) return Color(0xFF000000 | parsed);
        }
        return seed;
    }
  }

  static ThemeData dark({
    StudioUiPreferences prefs = const StudioUiPreferences(),
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: prefs.seedColor,
      brightness: Brightness.dark,
      surface: obsidianSurface,
    );
    return ThemeData(
      useMaterial3: true,
      visualDensity: prefs.visualDensity,
      colorScheme: scheme,
      scaffoldBackgroundColor: obsidianBg,
      cardTheme: CardThemeData(
        color: obsidianElevated,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: obsidianSurface,
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.3),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 0),
      ),
    );
  }

  static ThemeData light({
    StudioUiPreferences prefs = const StudioUiPreferences(),
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: prefs.seedColor,
      brightness: Brightness.light,
    );
    return ThemeData(
      useMaterial3: true,
      visualDensity: prefs.visualDensity,
      colorScheme: scheme,
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      ),
    );
  }
}
