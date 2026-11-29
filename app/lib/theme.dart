// Look and feel of a team chat: a deep green sidebar, white and warm ivory panes, one leaf green accent.
// Colours come from one garden palette (ink, leaf, mint, sage, ivory, graphite); type is Inter for the
// interface and messages, Plus Jakarta Sans for headings. Both fonts ship in app/fonts (SIL OFL 1.1).

import 'package:flutter/material.dart';

/// The raw colours. Widgets use the [ColorScheme] and [Shell] roles, not these, except for fixed accents.
abstract final class Garden {
  static const ink900 = Color(0xFF1B2A1F);
  static const leaf50 = Color(0xFFEAF3E4);
  static const leaf100 = Color(0xFFDCEFE0);
  static const leaf600 = Color(0xFF3FA873);
  static const leaf700 = Color(0xFF2E8B5B);
  static const leaf800 = Color(0xFF237049);
  static const mint300 = Color(0xFF7DE3B0);
  static const mint400 = Color(0xFF6FD49B);
  static const moss700 = Color(0xFF40543F);
  static const sage300 = Color(0xFFA7B5A0);
  static const sage400 = Color(0xFF8B9687);
  static const sage700 = Color(0xFF5C6B57);
  static const chalk50 = Color(0xFFEAF1EA);
  static const ivory50 = Color(0xFFF3F2ED);
  static const ivory100 = Color(0xFFE9E8E3);
  static const ivory200 = Color(0xFFDCDBD5);
  static const soil850 = Color(0xFF12180F);
  static const soil900 = Color(0xFF0E140C);
  static const graphite900 = Color(0xFF121212);
  static const graphite850 = Color(0xFF181818);
  static const graphite800 = Color(0xFF1C1C1C);
  static const graphite700 = Color(0xFF262626);
  static const graphite600 = Color(0xFF323232);
  static const bloom500 = Color(0xFFE2592B);
  static const amber300 = Color(0xFFFFD37A);
  static const rose500 = Color(0xFFE2685F);
  static const azure400 = Color(0xFF3291FF);
  static const azure700 = Color(0xFF0051B3);
  static const violet = Color(0xFF63499C);
  static const teal = Color(0xFF1B6F58);
  static const clay = Color(0xFFA8501C);
  static const plum = Color(0xFF8A3566);

  /// Avatar grounds: every one carries white initials.
  static const avatars = [leaf700, azure700, bloom500, violet, moss700, teal, clay, plum];
}

/// Colours of the app frame that Material has no role for: the sidebar, list rows, the answer highlight.
@immutable
class Shell extends ThemeExtension<Shell> {
  const Shell({
    required this.sidebar,
    required this.sidebarText,
    required this.sidebarStrong,
    required this.sidebarMuted,
    required this.sidebarHover,
    required this.sidebarSelected,
    required this.sidebarSelectedText,
    required this.sidebarLine,
    required this.badge,
    required this.pane,
    required this.hover,
    required this.selectedRow,
    required this.answerTint,
    required this.answerBar,
    required this.online,
  });

  final Color sidebar;
  final Color sidebarText;
  final Color sidebarStrong;
  final Color sidebarMuted;
  final Color sidebarHover;
  final Color sidebarSelected;
  final Color sidebarSelectedText;
  final Color sidebarLine;

  /// Count badges (things waiting for the person).
  final Color badge;

  /// The conversation list's ground.
  final Color pane;
  final Color hover;
  final Color selectedRow;

  /// Behind an answer, and the bar on its left.
  final Color answerTint;
  final Color answerBar;
  final Color online;

  static Shell of(BuildContext context) => Theme.of(context).extension<Shell>()!;

  static const light = Shell(
    sidebar: Garden.ink900,
    sidebarText: Color(0xC7EAF1EA),
    sidebarStrong: Colors.white,
    sidebarMuted: Garden.sage300,
    sidebarHover: Color(0x14FFFFFF),
    sidebarSelected: Garden.leaf700,
    sidebarSelectedText: Colors.white,
    sidebarLine: Color(0x1AFFFFFF),
    badge: Garden.bloom500,
    pane: Colors.white,
    hover: Garden.ivory50,
    selectedRow: Garden.leaf50,
    answerTint: Color(0x99EAF3E4),
    answerBar: Garden.leaf700,
    online: Garden.leaf600,
  );

  static const dark = Shell(
    sidebar: Garden.soil850,
    sidebarText: Color(0xB8EAF1EA),
    sidebarStrong: Colors.white,
    sidebarMuted: Garden.sage400,
    sidebarHover: Color(0x12FFFFFF),
    sidebarSelected: Garden.leaf700,
    sidebarSelectedText: Colors.white,
    sidebarLine: Color(0x14FFFFFF),
    badge: Garden.bloom500,
    pane: Garden.graphite850,
    hover: Color(0x0DFFFFFF),
    selectedRow: Color(0x246FD49B),
    answerTint: Color(0x166FD49B),
    answerBar: Garden.mint400,
    online: Garden.mint400,
  );

  @override
  Shell copyWith() => this;

  @override
  Shell lerp(ThemeExtension<Shell>? other, double t) => t < 0.5 || other is! Shell ? this : other;
}

/// How a gig status reads in the app: a person's word for it and its colours.
class StatusLook {
  const StatusLook(this.label, this.dot, this.fg, this.bg);

  final String label;
  final Color dot;
  final Color fg;
  final Color bg;
}

class AppTheme {
  AppTheme._();

  static const String uiFont = 'Inter';
  static const String headingFont = 'PlusJakartaSans';

  static ThemeData light() => _build(_lightScheme(), Shell.light);
  static ThemeData dark() => _build(_darkScheme(), Shell.dark);

  static ColorScheme _lightScheme() => ColorScheme.fromSeed(seedColor: Garden.leaf700).copyWith(
        primary: Garden.leaf700,
        onPrimary: Colors.white,
        primaryContainer: Garden.leaf100,
        onPrimaryContainer: Garden.leaf800,
        secondary: Garden.sage700,
        onSecondary: Colors.white,
        secondaryContainer: Garden.leaf50,
        onSecondaryContainer: Garden.ink900,
        error: const Color(0xFFC0392B),
        surface: Colors.white,
        onSurface: Garden.ink900,
        onSurfaceVariant: Garden.sage700,
        surfaceContainerLowest: Colors.white,
        surfaceContainerLow: Garden.ivory50,
        surfaceContainer: const Color(0xFFEEEDE8),
        surfaceContainerHigh: Garden.ivory100,
        surfaceContainerHighest: Garden.ivory200,
        outline: Garden.sage400,
        outlineVariant: const Color(0xFFE3E2DC),
        surfaceTint: Colors.transparent,
        inverseSurface: Garden.ink900,
        onInverseSurface: Garden.chalk50,
      );

  static ColorScheme _darkScheme() =>
      ColorScheme.fromSeed(seedColor: Garden.leaf700, brightness: Brightness.dark).copyWith(
        primary: Garden.mint400,
        onPrimary: Garden.soil900,
        primaryContainer: const Color(0xFF1E3A2A),
        onPrimaryContainer: Garden.mint300,
        secondary: Garden.sage300,
        onSecondary: Garden.soil900,
        secondaryContainer: const Color(0xFF1E2B22),
        onSecondaryContainer: Garden.chalk50,
        error: const Color(0xFFF08A80),
        surface: Garden.graphite900,
        onSurface: Garden.chalk50,
        onSurfaceVariant: Garden.sage300,
        surfaceContainerLowest: const Color(0xFF0D0D0D),
        surfaceContainerLow: Garden.graphite850,
        surfaceContainer: Garden.graphite800,
        surfaceContainerHigh: Garden.graphite700,
        surfaceContainerHighest: Garden.graphite600,
        outline: const Color(0xFF5A6158),
        outlineVariant: const Color(0xFF2A2C29),
        surfaceTint: Colors.transparent,
        inverseSurface: Garden.chalk50,
        onInverseSurface: Garden.ink900,
      );

  static TextTheme _text(TextTheme base, ColorScheme cs) {
    TextStyle h(TextStyle? s, double size, FontWeight w, {double ls = -0.2}) =>
        (s ?? const TextStyle()).copyWith(fontFamily: headingFont, fontSize: size, fontWeight: w, letterSpacing: ls);
    TextStyle u(TextStyle? s, double size, FontWeight w, {double height = 1.4, double ls = 0}) =>
        (s ?? const TextStyle()).copyWith(fontSize: size, fontWeight: w, height: height, letterSpacing: ls);
    return base
        .copyWith(
          headlineMedium: h(base.headlineMedium, 26, FontWeight.w800, ls: -0.6),
          headlineSmall: h(base.headlineSmall, 22, FontWeight.w800, ls: -0.4),
          titleLarge: h(base.titleLarge, 19, FontWeight.w800, ls: -0.3),
          titleMedium: h(base.titleMedium, 16, FontWeight.w700),
          titleSmall: u(base.titleSmall, 14, FontWeight.w600, height: 1.35),
          bodyLarge: u(base.bodyLarge, 15, FontWeight.w400, height: 1.47),
          bodyMedium: u(base.bodyMedium, 14, FontWeight.w400, height: 1.45),
          bodySmall: u(base.bodySmall, 12.5, FontWeight.w400, height: 1.4),
          labelLarge: u(base.labelLarge, 14, FontWeight.w600, height: 1.3),
          labelMedium: u(base.labelMedium, 13, FontWeight.w600, height: 1.3),
          labelSmall: u(base.labelSmall, 11.5, FontWeight.w600, height: 1.3, ls: 0.1),
        )
        .apply(bodyColor: cs.onSurface, displayColor: cs.onSurface);
  }

  static ThemeData _build(ColorScheme cs, Shell shell) {
    final base = ThemeData(colorScheme: cs, useMaterial3: true, fontFamily: uiFont);
    final text = _text(base.textTheme, cs);
    final r8 = BorderRadius.circular(8);
    final rounded8 = RoundedRectangleBorder(borderRadius: r8);
    final edge = BorderSide(color: cs.outline.withValues(alpha: 0.5));

    return base.copyWith(
      scaffoldBackgroundColor: cs.surface,
      textTheme: text,
      extensions: [shell],
      appBarTheme: AppBarTheme(
        backgroundColor: cs.surface,
        foregroundColor: cs.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.titleMedium,
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: cs.surfaceContainerLowest,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: cs.outlineVariant)),
      ),
      dividerTheme: DividerThemeData(color: cs.outlineVariant, thickness: 1, space: 1),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: cs.surfaceContainerLowest,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        hintStyle: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant.withValues(alpha: 0.8)),
        border: OutlineInputBorder(borderRadius: r8, borderSide: edge),
        enabledBorder: OutlineInputBorder(borderRadius: r8, borderSide: edge),
        focusedBorder: OutlineInputBorder(borderRadius: r8, borderSide: BorderSide(color: cs.primary, width: 1.5)),
        disabledBorder: OutlineInputBorder(borderRadius: r8, borderSide: BorderSide(color: cs.outlineVariant)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 40), shape: rounded8, textStyle: text.labelLarge),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 36),
          shape: rounded8,
          foregroundColor: cs.onSurface,
          side: edge,
          textStyle: text.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(shape: rounded8, textStyle: text.labelLarge)),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(shape: rounded8)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: rounded8,
        backgroundColor: cs.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: cs.onInverseSurface),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cs.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        titleTextStyle: text.titleLarge,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: cs.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: r8, side: BorderSide(color: cs.outlineVariant)),
        textStyle: text.bodyMedium,
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        decoration: BoxDecoration(color: cs.inverseSurface, borderRadius: BorderRadius.circular(6)),
        textStyle: text.bodySmall?.copyWith(color: cs.onInverseSurface),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(6),
        radius: const Radius.circular(3),
        thumbColor: WidgetStatePropertyAll(cs.onSurface.withValues(alpha: 0.18)),
      ),
    );
  }

  /// A person's word for each gig status, and its colours.
  static StatusLook status(String status, ColorScheme cs) {
    final dark = cs.brightness == Brightness.dark;
    switch (status) {
      case 'open':
        return dark
            ? const StatusLook('Waiting', Garden.amber300, Garden.amber300, Color(0x24FFD37A))
            : const StatusLook('Waiting', Color(0xFFE0A100), Color(0xFF7A5300), Color(0xFFFFF3D6));
      case 'claimed':
        return dark
            ? const StatusLook('Working', Garden.azure400, Color(0xFF9CC8FF), Color(0x263291FF))
            : const StatusLook('Working', Garden.azure400, Garden.azure700, Color(0xFFE7F0FF));
      case 'answered':
        return dark
            ? const StatusLook('Answered', Garden.mint400, Garden.mint300, Color(0x226FD49B))
            : const StatusLook('Answered', Garden.leaf700, Garden.leaf800, Garden.leaf50);
      case 'stale':
        return dark
            ? const StatusLook('Stalled', Garden.rose500, Color(0xFFF2A9A3), Color(0x2EE2685F))
            : const StatusLook('Stalled', Garden.rose500, Color(0xFFA3352D), Color(0xFFFCE9E7));
      case 'closed':
        return dark
            ? const StatusLook('Closed', Garden.sage400, Garden.sage300, Color(0x10FFFFFF))
            : const StatusLook('Closed', Garden.sage400, Garden.sage700, Garden.ivory100);
      default:
        final label = status.isEmpty ? 'Unknown' : status[0].toUpperCase() + status.substring(1);
        return StatusLook(label, cs.outline, cs.onSurfaceVariant, cs.surfaceContainerHigh);
    }
  }
}
