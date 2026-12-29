import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:kazumi/services/storage/storage.dart';
import 'package:kazumi/utils/constants.dart';
import 'package:kazumi/utils/platform.dart';
import 'package:kazumi/utils/show_palette.dart';

/// Shared measurements for the black, poster-led look.
abstract final class AppDesign {
  static const surface = Color(0xFF1C1C1E);
  static const divider = Color(0xFF38383A);
  static const secondaryText = Color(0xFF98989F);
  static const skeleton = Color(0xFF212121);
  static const posterSpacing = 12.0;
  static const posterRadius = 12.0;
  static const pageInset = 20.0;

  /// Side insets for a full-width row, clear of the Dynamic Island sideways.
  static EdgeInsets rowInsets(
    BuildContext context, {
    double top = 0,
    double bottom = 0,
  }) {
    final safe = MediaQuery.paddingOf(context);
    return EdgeInsets.fromLTRB(
        pageInset + safe.left, top, pageInset + safe.right, bottom);
  }

  /// Side insets of a text or a list, [width] wide at most. It keeps to the
  /// middle, except in a window, where it lines up with the rows.
  static double textInset(double width, {double most = 950}) => isDesktop
      ? pageInset
      : ((width - most) / 2).clamp(pageInset, double.infinity);

  /// How wide the big card on Discover is.
  static double featuredWidth(double screen) =>
      isDesktop ? screen - 2 * pageInset : math.min(screen - 32, 520);

  /// Leaves the next row peeking in, also on a phone held sideways.
  static double heroHeight(double screen) => isDesktop
      ? (screen * 0.62).clamp(400.0, 600.0)
      : screen < 600 ? screen * 0.86 : (screen * 0.72).clamp(440.0, 840.0);
}

/// Apple's own typefaces, asked for by name so nothing else can be picked.
///
/// The first two are Flutter's names for San Francisco, the iPhone system
/// font: SF Pro Text below 20 points and SF Pro Display from 20 up. Apple
/// licenses it for its own platforms, so it comes from the phone and is not
/// part of the app. Menlo is the fixed-width font that ships with iOS.
abstract final class AppleFont {
  static const text = 'CupertinoSystemText';
  static const display = 'CupertinoSystemDisplay';
  static const mono = 'Menlo';

  static String forSize(double size) => size < 20 ? text : display;
}

/// The accent chosen in Settings → Appearance, or null for the clear default.
Color? chosenAccent() {
  final stored = GStorage.getSetting(SettingsKeys.themeColor);
  final value = int.tryParse(stored, radix: 16);
  return value == null ? null : Color(value);
}

/// Black or white, whichever reads better on [color].
Color inkOn(Color color) =>
    color.computeLuminance() > 0.36 ? Colors.black : Colors.white;

/// Apple's red, which is a little lighter on dark pages.
const _red = Color(0xFFFF3B30);
const _redOnBlack = Color(0xFFFF453A);

ThemeData buildAppTheme(Brightness brightness) {
  final accent = chosenAccent();
  final base = ThemeData(
    useMaterial3: true,
    // Without an accent everything is black, white and grey.
    colorScheme: ColorScheme.fromSeed(
      seedColor: accent ?? Colors.grey,
      brightness: brightness,
      dynamicSchemeVariant: accent == null
          ? DynamicSchemeVariant.monochrome
          : DynamicSchemeVariant.tonalSpot,
    ),
    progressIndicatorTheme: progressIndicatorTheme2024,
    sliderTheme: sliderTheme2024,
  );
  if (brightness == Brightness.dark &&
      GStorage.getSetting(SettingsKeys.oledEnhance)) {
    return oledDarkTheme(base, accent);
  }
  var scheme = base.colorScheme;
  if (accent != null) {
    scheme = scheme.copyWith(primary: accent, onPrimary: inkOn(accent));
  }
  if (brightness == Brightness.dark) return base.copyWith(colorScheme: scheme);
  // Pure white pages with light grey cards, or a soft white that is easier on
  // the eyes, with cards that are a little lighter.
  final pure = GStorage.getSetting(SettingsKeys.trueWhite);
  Color tinted(Color color, double amount) => accent == null
      ? color
      : Color.alphaBlend(accent.withValues(alpha: amount), color);
  final page = pure ? Colors.white : tinted(const Color(0xFFEAEAED), 0.035);
  final card = pure
      ? const Color(0xFFF2F2F7)
      : tinted(const Color(0xFFF7F7F9), 0.02);
  return base.copyWith(
    scaffoldBackgroundColor: page,
    canvasColor: page,
    colorScheme: scheme.copyWith(
      error: _red,
      onError: Colors.white,
      errorContainer: _red,
      onErrorContainer: Colors.white,
      surface: page,
      onSurface: Colors.black,
      onSurfaceVariant: const Color(0xFF6C6C72),
      surfaceTint: Colors.transparent,
      surfaceContainerLowest: card,
      surfaceContainerLow: card,
      surfaceContainer: card,
      surfaceContainerHigh: const Color(0xFFE1E1E6),
      surfaceContainerHighest: const Color(0xFFD8D8DD),
      outlineVariant: const Color(0xFFD4D4D9),
    ),
  );
}

/// Pure black with neutral greys. The accent is white unless one is chosen.
ThemeData oledDarkTheme(ThemeData base, [Color? chosen]) {
  final accent = chosen ?? Colors.white;
  final scheme = base.colorScheme.copyWith(
    primary: accent,
    onPrimary: inkOn(accent),
    primaryContainer: const Color(0xFF2A2A2A),
    onPrimaryContainer: Colors.white,
    secondary: const Color(0xFFD0D0D0),
    onSecondary: Colors.black,
    secondaryContainer: const Color(0xFF2A2A2A),
    onSecondaryContainer: Colors.white,
    tertiary: const Color(0xFFB8B8B8),
    onTertiary: Colors.black,
    tertiaryContainer: const Color(0xFF222222),
    onTertiaryContainer: Colors.white,
    surface: Colors.black,
    onSurface: Colors.white,
    onSurfaceVariant: const Color(0xFFA0A0A0),
    surfaceTint: Colors.transparent,
    surfaceDim: Colors.black,
    surfaceBright: const Color(0xFF2C2C2C),
    surfaceContainerLowest: Colors.black,
    surfaceContainerLow: AppDesign.surface,
    surfaceContainer: const Color(0xFF181818),
    surfaceContainerHigh: const Color(0xFF1E1E1E),
    surfaceContainerHighest: const Color(0xFF282828),
    error: _redOnBlack,
    onError: Colors.white,
    errorContainer: _redOnBlack,
    onErrorContainer: Colors.white,
    outline: const Color(0xFF6E6E6E),
    outlineVariant: const Color(0xFF303030),
  );
  return base.copyWith(
    scaffoldBackgroundColor: Colors.black,
    canvasColor: Colors.black,
    colorScheme: scheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.black,
      surfaceTintColor: Colors.transparent,
    ),
  );
}

/// [base] in the colours of a show's cover, always dark.
ThemeData showTheme(ThemeData base, ShowPalette palette) {
  final scheme = ColorScheme.fromSeed(
    seedColor: palette.glow,
    brightness: Brightness.dark,
  ).copyWith(
    primary: palette.accent,
    onPrimary: Colors.black,
    secondaryContainer: palette.surface,
    onSecondaryContainer: Colors.white,
    surface: palette.background,
    onSurface: Colors.white,
    onSurfaceVariant: const Color(0xB3FFFFFF),
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: palette.background,
    surfaceContainerLow: palette.surface,
    surfaceContainer: palette.surface,
    surfaceContainerHigh: palette.surface,
    surfaceContainerHighest: palette.surface,
    outlineVariant: const Color(0x26FFFFFF),
    error: _redOnBlack,
    onError: Colors.white,
  );
  final themed = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: palette.background,
    canvasColor: palette.background,
    platform: base.platform,
    progressIndicatorTheme: base.progressIndicatorTheme,
    sliderTheme: base.sliderTheme,
  );
  return withAppleType(themed);
}

/// Short messages sit clear of the soft edge above the tab bar, in the shade of
/// a raised card instead of Material's dark box.
SnackBarThemeData _toastTheme(ColorScheme scheme, TextTheme text) {
  final light = scheme.brightness == Brightness.light;
  return SnackBarThemeData(
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.all(Radius.circular(24)),
      side: BorderSide(
        color: scheme.onSurface.withValues(alpha: light ? 0.08 : 0.1),
        width: 0.5,
      ),
    ),
    elevation: 0,
    insetPadding: const EdgeInsets.fromLTRB(16, 5, 16, 34),
    backgroundColor: light
        ? Colors.white
        : Color.alphaBlend(
            const Color(0x26FFFFFF), scheme.surfaceContainerHigh),
    contentTextStyle: text.bodyMedium
        ?.copyWith(color: scheme.onSurface, fontWeight: FontWeight.w500),
    actionTextColor: scheme.primary,
  );
}

/// Buttons with a text are capsules, and only get lighter under a finger.
ButtonStyle _capsule(TextTheme text) => ButtonStyle(
      shape: const WidgetStatePropertyAll(StadiumBorder()),
      splashFactory: NoSplash.splashFactory,
      textStyle: WidgetStatePropertyAll(text.titleSmall),
      elevation: const WidgetStatePropertyAll(0),
    );

WidgetStateProperty<Color?> _pressed(Color ink) =>
    WidgetStateProperty.resolveWith((states) =>
        states.contains(WidgetState.pressed)
            ? ink.withValues(alpha: 0.12)
            : Colors.transparent);

/// Fields are filled and round, without a line around them.
InputDecorationTheme _fieldTheme(ColorScheme colors, TextTheme text) {
  OutlineInputBorder border([Color? line]) => OutlineInputBorder(
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        borderSide: line == null ? BorderSide.none : BorderSide(color: line),
      );
  return InputDecorationTheme(
    filled: true,
    fillColor: colors.onSurface.withValues(alpha: 0.07),
    contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
    border: border(),
    enabledBorder: border(),
    focusedBorder: border(),
    disabledBorder: border(),
    errorBorder: border(colors.error),
    focusedErrorBorder: border(colors.error),
    hintStyle: text.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
    labelStyle: text.bodyLarge?.copyWith(color: colors.onSurfaceVariant),
    floatingLabelStyle:
        text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
  );
}

/// San Francisco in Apple's text sizes and spacing, as SwiftUI's text styles
/// use them. Material would otherwise space its letters for Roboto.
ThemeData withAppleType(ThemeData base) {
  final t = base.textTheme;
  TextStyle? style(TextStyle? from, double size, double line, double tracking,
          FontWeight weight) =>
      from?.copyWith(
        fontFamily: AppleFont.forSize(size),
        fontSize: size,
        height: line / size,
        letterSpacing: tracking,
        fontWeight: weight,
      );
  const regular = FontWeight.w400;
  const semibold = FontWeight.w600;
  const bold = FontWeight.w700;
  final text = TextTheme(
    displayLarge: style(t.displayLarge, 48, 56, 0.35, bold),
    displayMedium: style(t.displayMedium, 40, 48, 0.37, bold),
    displaySmall: style(t.displaySmall, 34, 41, 0.40, bold),
    // Large title, title, title 2 and title 3.
    headlineLarge: style(t.headlineLarge, 34, 41, 0.40, bold),
    headlineMedium: style(t.headlineMedium, 28, 34, 0.38, bold),
    headlineSmall: style(t.headlineSmall, 22, 28, -0.26, bold),
    titleLarge: style(t.titleLarge, 20, 25, -0.45, semibold),
    // Headline and emphasised subheadline.
    titleMedium: style(t.titleMedium, 17, 22, -0.43, semibold),
    titleSmall: style(t.titleSmall, 15, 20, -0.23, semibold),
    // Body, subheadline and footnote.
    bodyLarge: style(t.bodyLarge, 17, 22, -0.43, regular),
    bodyMedium: style(t.bodyMedium, 15, 20, -0.23, regular),
    bodySmall: style(t.bodySmall, 13, 18, -0.08, regular),
    labelLarge: style(t.labelLarge, 15, 20, -0.23, semibold),
    labelMedium: style(t.labelMedium, 13, 18, -0.08, FontWeight.w500),
    labelSmall: style(t.labelSmall, 11, 13, 0.06, FontWeight.w500),
  ).apply(
    // The base text colours carry a hint of the seed colour.
    bodyColor: base.colorScheme.onSurface,
    displayColor: base.colorScheme.onSurface,
  );
  return base.copyWith(
    textTheme: text,
    primaryTextTheme: base.primaryTextTheme.apply(fontFamily: AppleFont.text),
    snackBarTheme: _toastTheme(base.colorScheme, text),
    // A row turns grey under a finger. Nothing spreads from where it is.
    splashFactory: NoSplash.splashFactory,
    splashColor: Colors.transparent,
    hoverColor: Colors.transparent,
    highlightColor: base.colorScheme.onSurface.withValues(alpha: 0.09),
    filledButtonTheme: FilledButtonThemeData(style: _capsule(text)),
    outlinedButtonTheme: OutlinedButtonThemeData(style: _capsule(text)),
    textButtonTheme: TextButtonThemeData(style: _capsule(text)),
    iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(overlayColor: _pressed(base.colorScheme.onSurface))),
    inputDecorationTheme: _fieldTheme(base.colorScheme, text),
    dialogTheme: DialogThemeData(
      backgroundColor: base.colorScheme.brightness == Brightness.dark
          ? const Color(0xFF2A2A2C)
          : const Color(0xFFFAFAFA),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(34))),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: base.colorScheme.primary,
      selectionHandleColor: base.colorScheme.primary,
      selectionColor: base.colorScheme.primary
          .withValues(alpha: 0.3),
    ),
    menuTheme: const MenuThemeData(
      style: MenuStyle(
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(20)))),
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 8)),
      ),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      titleTextStyle:
          text.titleMedium?.copyWith(color: base.colorScheme.onSurface),
      centerTitle: true,
    ),
  );
}
