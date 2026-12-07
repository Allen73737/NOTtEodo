import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/widget_sync_service.dart';
import '../state/app_settings.dart';

/// The two ways the app can look. Stored as `cardStyle` ('editorial' / 'bento').
String viewStyleName(String cardStyle) => cardStyle == 'editorial' ? 'Editorial' : 'Cards';

String viewStyleDescription(String cardStyle) => cardStyle == 'editorial'
    ? 'Words on paper. No boxes or borders, just type, space and gentle motion.'
    : 'Every item in its own card, with colour, texture and depth.';

String otherViewStyle(String cardStyle) => cardStyle == 'editorial' ? 'bento' : 'editorial';

/// Whether the editorial view is on. Kept in sync with settings by the app root so
/// plain functions like [edBox] can read it during build.
abstract final class EditorialMode {
  static bool active = false;

  // Look-and-feel choices from Settings, applied by the app root before each build.
  static String accent = 'oxblood';
  static String headlineFamily = 'Bodoni Moda';
  static double rowPadding = 13;
  static bool swipeActions = true;
  static bool confirmDeletes = false;
  static bool celebrate = true;
  static bool tactileCeremonies = true;
  static bool craftFlourishes = false;
  static String ceremonyFinish = 'adaptive';

  /// Whether tactile ceremony overlays (paper bills, stamps, seals, dispatches) run.
  static bool get ceremoniesEnabled => tactileCeremonies;

  /// Whether ceremonies should render in the borderless ink-on-paper Editorial finish
  /// instead of the sculpted dimensional Cards finish.
  static bool get useEditorialCeremony =>
      ceremonyFinish == 'editorial' || (ceremonyFinish == 'adaptive' && active);

  /// Copies the current preferences into the statics above.
  static void apply(AppSettings s) {
    final p = UiPrefs.of(s);
    active = s.cardStyle == 'editorial';
    accent = p.accent;
    headlineFamily = UiPrefs.headlines[p.headline] ?? 'Bodoni Moda';
    rowPadding = p.rowPadding;
    swipeActions = p.swipeActions;
    confirmDeletes = p.confirmDeletes;
    celebrate = p.celebrate;
    tactileCeremonies = p.tactileCeremonies;
    craftFlourishes = p.craftFlourishes;
    ceremonyFinish = p.ceremonyFinish;
  }
}

/// Accent choices as (light, dark) pairs, each at least 4.5:1 on its page colour.
const Map<String, (Color, Color)> accentColors = {
  'oxblood': (Color(0xFF7A1F2B), Color(0xFFD0485A)),
  'ink': (Color(0xFF1C1917), Color(0xFFF6F3ED)),
  'ruby': (Color(0xFF9B1B30), Color(0xFFE0475C)),
  'plum': (Color(0xFF7A3B5E), Color(0xFFB86A97)),
  'wine': (Color(0xFF5C1620), Color(0xFFC86A78)),
};

/// The colour behind every dialog, sheet and full-screen overlay: the page colour at
/// full strength, so nothing underneath shows through. Pitch black in dark mode,
/// ivory in light mode.
Color overlayScrim(BuildContext context) => Theme.of(context).scaffoldBackgroundColor.withValues(alpha: 1);

Color accentFor(bool dark) {
  final pair = accentColors[EditorialMode.accent] ?? accentColors['oxblood']!;
  return dark ? pair.$2 : pair.$1;
}

/// Switches between the editorial and card views from anywhere, then rebuilds
/// every widget so decorations made with [edBox] pick up the change at once.
void toggleViewStyle(BuildContext context, WidgetRef ref, {String? to}) {
  final next = to ?? otherViewStyle(ref.read(appSettingsProvider).cardStyle);
  HapticFeedback.mediumImpact();
  ref.read(appSettingsProvider.notifier).setCardStyle(next);
  EditorialMode.active = next == 'editorial';
  WidgetSyncService.setStyle(next);
  rebuildAllWidgets(context);
}

/// Marks the whole widget tree for rebuild, from the root down.
void rebuildAllWidgets(BuildContext context) {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  WidgetsBinding.instance.addPostFrameCallback((_) {
    final root = WidgetsBinding.instance.rootElement;
    if (root != null) mark(root);
  });
}

/// A neutral page or card colour: almost no hue, and very light or very dark.
bool _isSurface(Color c) {
  final r = c.r, g = c.g, b = c.b;
  final maxC = math.max(r, math.max(g, b)), minC = math.min(r, math.min(g, b));
  final lightness = (maxC + minC) / 2;
  return maxC - minC < 0.09 && (lightness > 0.8 || lightness < 0.17);
}

/// A [BoxDecoration] that follows the view style.
///
/// In the card view it is exactly the decoration described. In the editorial view
/// the surface goes away: shadows always, borders unless they mark a circle or an
/// accent, neutral fills and faint tints. Meaningful colour stays: accent fills,
/// progress bars, swatches, images and circles (dots, avatars, toggles).
BoxDecoration edBox({
  Color? color,
  DecorationImage? image,
  BoxBorder? border,
  BorderRadiusGeometry? borderRadius,
  List<BoxShadow>? boxShadow,
  Gradient? gradient,
  BlendMode? backgroundBlendMode,
  BoxShape shape = BoxShape.rectangle,
  bool opaque = false,
}) {
  if (!EditorialMode.active || opaque) {
    return BoxDecoration(
      color: color,
      image: image,
      border: border,
      borderRadius: borderRadius,
      boxShadow: boxShadow,
      gradient: gradient,
      backgroundBlendMode: backgroundBlendMode,
      shape: shape,
    );
  }
  final circle = shape == BoxShape.circle;
  bool faint(Color c) => c.a < 0.22;
  bool plain(Color c) => _isSurface(c) || (!circle && faint(c));

  BoxBorder? keptBorder;
  if (border is Border && (circle || !_isSurface(border.top.color) && !faint(border.top.color))) {
    keptBorder = circle ? border : Border.all(color: border.top.color, width: math.min(border.top.width, 1));
  }
  final keptGradient = gradient != null && gradient.colors.any((c) => !plain(c)) ? gradient : null;
  return BoxDecoration(
    color: color != null && !plain(color) ? color : null,
    image: image,
    border: keptBorder,
    borderRadius: circle ? null : borderRadius,
    gradient: keptGradient,
    backgroundBlendMode: backgroundBlendMode,
    shape: shape,
  );
}

/// The Material theme with every container flattened, for the editorial view.
ThemeData editorialTheme(ThemeData base) {
  final dark = base.brightness == Brightness.dark;
  final paper = base.scaffoldBackgroundColor;
  final ink = dark ? const Color(0xFFF6F3ED) : const Color(0xFF1C1917);
  final accent = accentFor(dark);
  const none = BorderSide.none;
  // Hairlines take the place of boxes: under fields and between rows.
  final rule = ink.withValues(alpha: dark ? 0.14 : 0.12);
  const flat = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18)));
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(secondary: accent),
    textSelectionTheme: base.textSelectionTheme.copyWith(cursorColor: accent, selectionHandleColor: accent),
    cardTheme: base.cardTheme.copyWith(color: Colors.transparent, elevation: 0, shadowColor: Colors.transparent, shape: const RoundedRectangleBorder()),
    dialogTheme: base.dialogTheme.copyWith(backgroundColor: paper, elevation: 0, shape: flat),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(backgroundColor: paper, modalBackgroundColor: paper, elevation: 0),
    popupMenuTheme: base.popupMenuTheme.copyWith(color: paper, elevation: 2, shape: flat),
    dividerTheme: base.dividerTheme.copyWith(color: rule, thickness: 1),
    // A field is a line to write on: a hairline that turns accent while typing.
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: false,
      contentPadding: const EdgeInsets.fromLTRB(0, 12, 0, 10),
      border: UnderlineInputBorder(borderSide: BorderSide(color: rule)),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: rule)),
      focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: accent, width: 1.5)),
      errorBorder: UnderlineInputBorder(borderSide: BorderSide(color: base.colorScheme.error)),
      disabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: rule.withValues(alpha: 0.5))),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? ink : Colors.transparent),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? paper : ink),
        side: WidgetStatePropertyAll(BorderSide(color: rule)),
        shape: const WidgetStatePropertyAll(StadiumBorder()),
        visualDensity: VisualDensity.compact,
      ),
    ),
    chipTheme: base.chipTheme.copyWith(backgroundColor: Colors.transparent, side: none, elevation: 0, selectedColor: accent.withValues(alpha: 0.12)),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(foregroundColor: ink, side: none, shape: const StadiumBorder()),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(elevation: 0, backgroundColor: ink, foregroundColor: paper, shape: const StadiumBorder()),
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(backgroundColor: ink, foregroundColor: paper, shape: const StadiumBorder())),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: accent)),
    listTileTheme: base.listTileTheme.copyWith(tileColor: Colors.transparent, shape: const RoundedRectangleBorder()),
    appBarTheme: base.appBarTheme.copyWith(backgroundColor: paper, elevation: 0, scrolledUnderElevation: 0, surfaceTintColor: Colors.transparent),
    navigationBarTheme: base.navigationBarTheme.copyWith(backgroundColor: paper, elevation: 0, indicatorColor: Colors.transparent),
    snackBarTheme: base.snackBarTheme.copyWith(backgroundColor: ink, elevation: 0),
  );
}
