import 'package:material_ui/material_ui.dart';

/// Live UI configuration that can be mutated dynamically by ACP-emitted A2UI
/// cards (`action.name == "apply_ui_theme"`).
@immutable
class StudioUiPreferences {
  const StudioUiPreferences({
    this.accentName = 'indigo',
    this.density = 'comfortable',
    this.chatMaxWidth = 860,
    this.showInlineTelemetry = true,
    this.darkMode = true,
  });

  final String accentName; // 'indigo' | 'emerald' | 'cyan' | 'amber' | 'rose'
  final String density; // 'compact' | 'comfortable' | 'spacious'
  final double chatMaxWidth;
  final bool showInlineTelemetry;
  final bool darkMode;

  Color get seedColor => StudioTheme.colorForAccent(accentName);

  VisualDensity get visualDensity {
    switch (density) {
      case 'compact':
        return VisualDensity.compact;
      case 'spacious':
        return const VisualDensity(horizontal: 1, vertical: 1);
      default:
        return VisualDensity.standard;
    }
  }

  StudioUiPreferences copyWith({
    String? accentName,
    String? density,
    double? chatMaxWidth,
    bool? showInlineTelemetry,
    bool? darkMode,
  }) {
    return StudioUiPreferences(
      accentName: accentName ?? this.accentName,
      density: density ?? this.density,
      chatMaxWidth: chatMaxWidth ?? this.chatMaxWidth,
      showInlineTelemetry: showInlineTelemetry ?? this.showInlineTelemetry,
      darkMode: darkMode ?? this.darkMode,
    );
  }
}

class StudioTheme {
  static const Color seed = Color(0xFF4F46E5); // Indigo 600
  static const Color accentEmerald = Color(0xFF10B981);
  static const Color accentCyan = Color(0xFF06B6D4);
  static const Color accentAmber = Color(0xFFF59E0B);
  static const Color accentRose = Color(0xFFF43F5E);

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
      surface: const Color(0xFF0F1117),
    );
    return ThemeData(
      useMaterial3: true,
      visualDensity: prefs.visualDensity,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF0B0D12),
      cardTheme: CardThemeData(
        color: const Color(0xFF151923),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF10141D),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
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
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: Colors.black.withValues(alpha: 0.08)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
    );
  }
}
