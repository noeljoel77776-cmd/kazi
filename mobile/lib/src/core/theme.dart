import 'package:flutter/material.dart';

/// KAZI palette. Mirrors the design tokens used by the web app so the two
/// clients stay visually identical.
class KaziColors extends ThemeExtension<KaziColors> {
  const KaziColors({
    required this.bg,
    required this.surface,
    required this.surface2,
    required this.surface3,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.line,
    required this.brand,
    required this.brandInk,
    required this.brandSoft,
    required this.brandDeep,
    required this.accent,
    required this.accentSoft,
    required this.accentInk,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.successSoft,
  });

  final Color bg;
  final Color surface;
  final Color surface2;
  final Color surface3;
  final Color ink;
  final Color ink2;
  final Color ink3;
  final Color line;
  final Color brand;
  final Color brandInk;
  final Color brandSoft;
  final Color brandDeep;
  final Color accent;
  final Color accentSoft;
  final Color accentInk;
  final Color danger;
  final Color dangerSoft;
  final Color success;
  final Color successSoft;

  static const light = KaziColors(
    bg: Color(0xFFF6F5F2),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF1EFEA),
    surface3: Color(0xFFEAE7E0),
    ink: Color(0xFF10201C),
    // Both at least 4.5:1 on the page and on cards; the old faint grey
    // (8B9A95) measured 2.9:1 on white.
    ink2: Color(0xFF4F5F5A),
    ink3: Color(0xFF5F6E69),
    line: Color(0xFFE2E0DA),
    brand: Color(0xFF0C6B5C),
    brandInk: Color(0xFFFFFFFF),
    brandSoft: Color(0xFFE3F0EC),
    brandDeep: Color(0xFF08483E),
    accent: Color(0xFFF2B12A),
    accentSoft: Color(0xFFFDF1D8),
    accentInk: Color(0xFF6B4A00),
    danger: Color(0xFFC0392B),
    dangerSoft: Color(0xFFFBE9E7),
    success: Color(0xFF0F7A53),
    successSoft: Color(0xFFE4F4EC),
  );

  static const dark = KaziColors(
    // Surfaces sit clearly above the background: at the previous values a card
    // was almost indistinguishable from the page behind it.
    bg: Color(0xFF081310),
    // Lifted again: at #132420 a card cleared the page behind it by only
    // 1.17:1, which is why a list of them read as one flat sheet. These sit at
    // about 1.32:1 — visible as separate objects without turning grey.
    surface: Color(0xFF1A2E28),
    surface2: Color(0xFF223A33),
    surface3: Color(0xFF2B473E),
    ink: Color(0xFFF2F6F4),
    ink2: Color(0xFFB3C4BF),
    ink3: Color(0xFF8A9E98),
    line: Color(0xFF33544A),
    brand: Color(0xFF2FA98F),
    brandInk: Color(0xFF04231D),
    brandSoft: Color(0xFF0F312A),
    brandDeep: Color(0xFF2FA98F),
    accent: Color(0xFFF2B12A),
    accentSoft: Color(0xFF3A2E12),
    accentInk: Color(0xFFF7D89B),
    danger: Color(0xFFE4796B),
    dangerSoft: Color(0xFF3A1E1A),
    success: Color(0xFF3FC08D),
    successSoft: Color(0xFF0F3527),
  );

  @override
  KaziColors copyWith() => this;

  @override
  KaziColors lerp(ThemeExtension<KaziColors>? other, double t) {
    if (other is! KaziColors) return this;
    return t < 0.5 ? this : other;
  }
}

/// Convenience accessor: `context.kazi.brand`.
extension KaziTheme on BuildContext {
  KaziColors get kazi => Theme.of(this).extension<KaziColors>()!;

  bool get isDark => Theme.of(this).brightness == Brightness.dark;

  /// A brand-coloured block that carries white text: hero cards, the online
  /// card, your own chat bubbles. In dark mode the brand colour is a light
  /// teal (so buttons glow), and white on it fell to about 2.6:1 — unreadable.
  /// This is a deep teal there instead, where white text is about 7:1.
  Color get brandFill => isDark ? const Color(0xFF0F5A4C) : kazi.brand;

  /// The darker end of a [brandFill] gradient.
  Color get brandFillDeep => isDark ? const Color(0xFF0A4238) : kazi.brandDeep;

  /// Soft elevation for cards. Light mode lifts surfaces with shadow rather
  /// than outlining them; dark mode keeps a hairline, where shadow reads as mud.
  List<BoxShadow> get kaziShadow => isDark
      ? const []
      : [
          BoxShadow(
            color: const Color(0xFF10201C).withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
          BoxShadow(
            color: const Color(0xFF10201C).withValues(alpha: 0.03),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ];
}

/// Shared motion, so the product moves one way.
///
/// Durations are short on purpose: this is a utility app used one-handed,
/// often on a mid-range phone, and motion here is meant to explain what
/// changed — not to be noticed. Anything above about 300ms starts to feel like
/// waiting rather than responding.
class KaziMotion {
  /// Press feedback and other direct responses to a finger.
  static const fast = Duration(milliseconds: 120);

  /// The default: a state change the eye should be able to follow.
  static const base = Duration(milliseconds: 220);

  /// Screen-level changes — a pushed route, a sheet.
  static const slow = Duration(milliseconds: 300);

  /// Gap between items in a staggered reveal.
  static const stagger = Duration(milliseconds: 45);

  /// Entering: decelerates into place.
  static const enter = Curves.easeOutCubic;

  /// Leaving: accelerates away, so it does not hold the screen.
  static const exit = Curves.easeInCubic;

  /// Both directions, for something that moves and settles.
  static const standard = Curves.easeInOutCubic;

  /// A critically damped spring (no overshoot) as a curve: the default for
  /// anything returning to rest. Bounce is kept for motion a flick started.
  static const settle = Curves.easeOutQuart;
}

extension KaziMotionContext on BuildContext {
  /// True when the person has asked their phone to reduce motion.
  ///
  /// Every animation in the app checks this. iOS "Reduce Motion" exists partly
  /// because movement makes some people ill, so honouring it is not a polish
  /// item — an animation that ignores it is a defect.
  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;

  /// A duration that collapses to nothing when motion is reduced, so callers
  /// can animate unconditionally and still be well behaved.
  Duration motion(Duration d) => reduceMotion ? Duration.zero : d;

  /// Room to leave at the end of a tab's list so its last row can scroll clear
  /// of the translucent tab bar (and the home indicator beneath it).
  double get navClearance => MediaQuery.paddingOf(this).bottom;
}

/// Shared corner radii, so the product has one geometry.
class KaziRadius {
  static const card = 22.0;
  static const field = 16.0;
  static const sheet = 30.0;
  static const pill = 999.0;
}

/// Variable-font weight. `fontWeight` alone does not drive a variable axis.
List<FontVariation> _wght(double weight) => [FontVariation('wght', weight)];

TextStyle display(
  double size, {
  double weight = 700,
  Color? color,
  double height = 1.15,
}) => TextStyle(
  fontFamily: 'Outfit',
  fontSize: size,
  height: height,
  // Tighter as it gets larger, which is what makes big type feel designed
  // rather than merely big.
  letterSpacing: -size * (size >= 28 ? 0.032 : 0.022),
  fontWeight: FontWeight.w700,
  fontVariations: _wght(weight),
  color: color,
);

TextStyle sans(
  double size, {
  double weight = 500,
  Color? color,
  double height = 1.4,
}) => TextStyle(
  fontFamily: 'Manrope',
  fontSize: size,
  height: height,
  // Size-specific tracking, the other half of the rule `display` follows:
  // captions and labels open up a little so they stay legible small; body
  // text and up is set as drawn.
  letterSpacing: size < 13 ? (13 - size) * 0.06 : 0,
  fontWeight: FontWeight.w500,
  fontVariations: _wght(weight),
  color: color,
);

ThemeData buildTheme(Brightness brightness) {
  final c = brightness == Brightness.dark ? KaziColors.dark : KaziColors.light;
  final base = ThemeData(brightness: brightness, useMaterial3: true);

  final ios = base.platform == TargetPlatform.iOS;

  return base.copyWith(
    scaffoldBackgroundColor: c.bg,
    // iOS answers a touch with a highlight, not an ink ripple spreading from
    // the finger; the ripple is the first thing that makes an app feel ported.
    splashFactory: ios ? NoSplash.splashFactory : base.splashFactory,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: c.brand,
          brightness: brightness,
        ).copyWith(
          primary: c.brand,
          onPrimary: c.brandInk,
          surface: c.surface,
          onSurface: c.ink,
          error: c.danger,
        ),
    extensions: [c],
    textTheme: base.textTheme.apply(
      fontFamily: 'Manrope',
      bodyColor: c.ink,
      displayColor: c.ink,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: c.bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleSpacing: 20,
      titleTextStyle: display(26, weight: 700, color: c.ink),
      iconTheme: IconThemeData(color: c.ink, size: 22),
    ),
    dividerColor: c.line,
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      // A filled field on a quiet ground reads calmer than an outlined one.
      fillColor: c.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      hintStyle: sans(15, color: c.ink3),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(KaziRadius.field),
        borderSide: BorderSide(color: c.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(KaziRadius.field),
        borderSide: BorderSide(color: c.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(KaziRadius.field),
        borderSide: BorderSide(color: c.brand, width: 1.6),
      ),
    ),
    // Fully rounded actions, 56px tall, matching the web primary action.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: c.brand,
        foregroundColor: c.brandInk,
        disabledBackgroundColor: c.surface3,
        disabledForegroundColor: c.ink3,
        minimumSize: const Size.fromHeight(56),
        shape: const StadiumBorder(),
        textStyle: sans(16, weight: 700),
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: c.ink,
        minimumSize: const Size.fromHeight(52),
        side: BorderSide(color: c.line),
        shape: const StadiumBorder(),
        textStyle: sans(15, weight: 700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: c.brand,
        textStyle: sans(14, weight: 700),
        shape: const StadiumBorder(),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      // The iOS grabber: says "this can be pulled down" before anyone tries.
      dragHandleColor: c.ink3.withValues(alpha: 0.45),
      dragHandleSize: const Size(36, 5),
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(KaziRadius.sheet),
        ),
      ),
    ),
    // Dialogs in the app's own voice: display face for the question, body
    // face for the explanation. Material's defaults read as a system popup.
    dialogTheme: DialogThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KaziRadius.sheet),
      ),
      titleTextStyle: display(20, weight: 700, color: c.ink, height: 1.25),
      contentTextStyle: sans(14, color: c.ink2, height: 1.5),
    ),
    dividerTheme: DividerThemeData(color: c.line, thickness: 1, space: 1),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: c.surface,
      surfaceTintColor: Colors.transparent,
      // iOS tab bars mark the current tab with colour alone, at their own
      // compact height; the pill behind the icon is a Material idiom.
      indicatorColor: ios ? Colors.transparent : c.brandSoft,
      indicatorShape: const StadiumBorder(),
      height: ios ? 58 : 76,
      elevation: 0,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => sans(
          11.5,
          weight: states.contains(WidgetState.selected) ? 700 : 600,
          color: states.contains(WidgetState.selected) ? c.brand : c.ink3,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          size: 23,
          color: states.contains(WidgetState.selected) ? c.brand : c.ink3,
        ),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: c.ink,
      contentTextStyle: sans(13.5, weight: 700, color: c.bg),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
  );
}
