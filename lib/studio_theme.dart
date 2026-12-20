// The approved "FillGood" look (owner pivot 2026-12-01, visual contract:
// fillgood-skin-all-pages-v8.html; palette doc: docs/ui-theme-colors.md).
// One deep ink carries borders, shadows and text; flame (coral) is the only
// chrome color; white cards sit on the cream ground. This file is the
// single source of truth for its tokens; screens read colors via
// Theme.of(context) and Flame code uses StudioColors directly.

import 'package:flutter/material.dart';

import 'riso_icons.dart';

/// Status wording shared by every surface that names a run's state (size
/// sheet, category badges, daily card). The Maestro e2e flows assert these
/// exact texts — change them here and in .maestro/ together.
const statusInProgressLabel = 'In progress';
const statusCompletedLabel = 'Completed';

/// Corner rounding of every flame button (v8 `.btn`). The theme's button
/// shape, [ButtonShadow] and the hero cards' compact shadow all read this
/// one value — if they drift apart the hard shadow peeks past the corners.
const buttonCornerRadius = Radius.circular(13);

/// The display voice (v8: Fredoka, always w600) for the call sites that
/// paint their own text instead of reading a theme style — one pair of
/// consts so the next font swap is a one-liner, not a nine-file hunt
/// (this swap's lesson; the eyebrow helper below is the precedent).
const displayFontFamily = 'Fredoka';
const displayFontWeight = FontWeight.w600;

/// The flame small-caps eyebrow (v8 `.eyebrow`) — one recipe for every
/// kicker (TODAY'S CHALLENGE, FINISHED, BONUS PUZZLE, SCENE N …) so the
/// letterspacing cannot drift per call site.
TextStyle? eyebrowTextStyle(ThemeData theme) =>
    theme.textTheme.labelSmall?.copyWith(
      color: StudioColors.tomato,
      fontWeight: FontWeight.w800,
      letterSpacing: 1.6,
    );

/// Design tokens. Hex values come from the FillGood v8 contract and must
/// stay in sync with docs/ui-theme-colors.md.
abstract final class StudioColors {
  /// THE one ink: borders, hard offset shadows, titles, body text, icons,
  /// doodles. Deep blue-black — FillGood keeps the vintage one-ink rule,
  /// only the ink itself changed (espresso retired with the 12-01 pivot).
  static const structureInk = Color(0xFF1F1B2E);

  /// Cream page background the whole app sits on.
  static const ground = Color(0xFFF6F1E6);

  /// Card / hero fill — pure white, popping off the cream ground.
  static const card = Color(0xFFFFFFFF);

  /// Hard sticker shadow under cards — same ink as the border, zero blur
  /// (border + shadow in ONE ink = printed shape). NEVER use with a
  /// blurRadius: an opaque ink under blur reads as a saturated glow —
  /// blurred surfaces take [warmShadow].
  static const cardShadow = structureInk;

  /// The translucent ink shadow for the few surfaces that legitimately
  /// keep a soft BLURRED shadow (loose gameplay pieces, menus) — these sit
  /// outside the sticker system by the board-calm gate.
  static const warmShadow = Color(0x4D1F1B2E);

  /// Text ink — the same deep ink as the structure ink (one-ink rule).
  static const ink = structureInk;

  /// Secondary text (counts, captions, inactive labels, resting status
  /// words like an unselected "Completed").
  static const mutedInk = Color(0xFF6F6A77);

  /// The one chrome color — flame (FillGood coral). Play/Begin buttons,
  /// active controls, streak-filled pieces, "In progress" words. ACTIONS,
  /// PROGRESS AND LIVE STATE ONLY.
  ///
  /// One step deeper than the mock's #FF6A4D: white-on-coral there measured
  /// 2.83:1 and this value reaches the 3:1 UI floor (3.10:1) while staying
  /// in the same coral family. Full AA-normal (4.5:1) would need a brick
  /// this skin retired — owner-accepted trade.
  static const tomato = Color(0xFFFA5F42);

  /// Text/icons on tomato.
  static const onTomato = Color(0xFFFFFFFF);

  /// Candy rose — celebration specks and the theme tertiary (was the
  /// gallery-title accent; the title is plain ink now).
  /// Deepened from the mock's FF8FB1 (1.9:1 on the ground — unreadable):
  /// this value reaches 3.21:1 on ground and 3.62:1 on card, clearing the
  /// same 3:1 large-text floor the tomato trades at.
  static const rose = Color(0xFFDE5784);

  /// Butter yellow — celebration specks today; reserved as the fill of the
  /// PLANNED Silkscreen micro-label chips (no chip surface exists yet).
  static const butter = Color(0xFFFFD24A);

  /// Lavender — the Story trail's dotted path and the trail's doodles.
  /// Decoration only, never a control color (flame keeps that job).
  static const lavender = Color(0xFFA98BFF);

  /// Recessed control fill: slider tracks and the OFF side of toggles
  /// (cool lavender-grey — the v3 "no green anywhere" purge).
  static const track = Color(0xFFDCD9E6);

  /// The scrim hue behind modal moments (completion blur, the size sheet's
  /// dim) — ink, always applied with an alpha, never opaque.
  static const scrim = structureInk;

  // ---- gameplay surfaces. The board and tray stay quiet neutrals so the
  // chrome never competes with the puzzle (owner's board-calm gate).

  /// Flame board backdrop — FillGood cream, the app's own ground (owner's
  /// P2 pick from play-board-tone-pick-v1, 12-02).
  static const board = Color(0xFFF6F1E6);

  /// Board outline stroke on light backdrops (ink at ~35%).
  static const boardOutline = Color(0x591F1B2E);

  /// Board outline for dark backdrops — white at the same ~35%.
  static const boardOutlineOnDark = Color(0x59FFFFFF);

  /// Piece tray band — one step deeper than the board; keeps a hint of
  /// translucency so dragged pieces passing under its edge stay faintly
  /// visible.
  static const tray = Color(0xF2ECE4D3);
}

/// One selectable board backdrop. Dark fills need their own outline color:
/// the default ink stroke all but disappears on them.
@immutable
class BoardColorOption {
  const BoardColorOption({
    required this.id,
    required this.label,
    required this.background,
    required this.outline,
  });

  /// Persisted in the settings blob — never rename an existing id.
  final String id;

  /// Shown in the picker's Semantics labels; keep constant for e2e tests.
  final String label;

  final Color background;
  final Color outline;
}

/// The player-selectable board backdrops: a light→dark ramp of muted tones
/// so both dark and white-heavy photos can get contrast. Order is the
/// picker's display order.
const boardColorOptions = <BoardColorOption>[
  BoardColorOption(
    id: 'linen',
    label: 'Linen',
    // The pre-FillGood default board tan: when the default moved onto the
    // page ground (F6F1E6), the old linen F3EBD9 sat indistinguishably
    // beside it (ΔE ≈ 4) — this keeps six genuinely different swatches.
    background: Color(0xFFE7DABD),
    outline: StudioColors.boardOutline,
  ),
  defaultBoardColorOption,
  BoardColorOption(
    id: 'taupe',
    label: 'Taupe',
    background: Color(0xFFBCAF99),
    outline: StudioColors.boardOutline,
  ),
  BoardColorOption(
    id: 'sage',
    label: 'Sage',
    background: Color(0xFFA5AB8B),
    outline: StudioColors.boardOutline,
  ),
  BoardColorOption(
    id: 'slate',
    label: 'Slate',
    background: Color(0xFF75808B),
    outline: StudioColors.boardOutlineOnDark,
  ),
  BoardColorOption(
    id: 'charcoal',
    label: 'Charcoal',
    // Near-black with a warm tint (owner's pick from the 11-10 pick sheet,
    // candidate C) — "not exact black, but darker".
    background: Color(0xFF221D17),
    outline: StudioColors.boardOutlineOnDark,
  ),
];

/// FillGood cream — the board's default backdrop (the id predates the
/// 12-02 cream pick and is persisted in saves, so it stays 'tan').
const defaultBoardColorOption = BoardColorOption(
  id: 'tan',
  label: 'Cream',
  background: StudioColors.board,
  outline: StudioColors.boardOutline,
);

/// Unknown ids (old installs, future removals) degrade to the default
/// instead of crashing the game screen.
BoardColorOption boardColorOptionFor(String id) => boardColorOptions.firstWhere(
  (option) => option.id == id,
  orElse: () => defaultBoardColorOption,
);

/// Per-category personality: only two things change per category — the
/// accent and its tint. One table over the shared theme, never eight themes.
/// Under the vintage chrome these color only small in-page touches (mascot
/// motifs); cards sit plain on the ground.
class StudioCategoryStyle {
  const StudioCategoryStyle({required this.accent, required this.tint});

  /// Saturated color for the category's swatch, kickers, and CTAs.
  // Nothing renders these since the category pages retired with layout B
  // (2026-11-19); the owner's curated palette and its catalog-sync test
  // stay for the next categorized surface.
  final Color accent;

  /// Pale wash for a category hero band, should one return.
  final Color tint;
}

/// Keys match `PuzzleCategory.id` in puzzle_catalog.dart; a test keeps the
/// two in sync.
const studioCategoryStyles = <String, StudioCategoryStyle>{
  'landscapes': StudioCategoryStyle(
    accent: Color(0xFF7B8456),
    tint: Color(0xFFDFE3C9),
  ),
  'cozy': StudioCategoryStyle(
    accent: Color(0xFFC06A45),
    tint: Color(0xFFF0D9C8),
  ),
  'animals': StudioCategoryStyle(
    accent: Color(0xFFC98977),
    tint: Color(0xFFF4DDD3),
  ),
  'flowers': StudioCategoryStyle(
    accent: Color(0xFFC9962E),
    tint: Color(0xFFF0E4BC),
  ),
  'cities': StudioCategoryStyle(
    accent: Color(0xFF71908B),
    tint: Color(0xFFDAE3DF),
  ),
  // Dusty rose — the vintage half of the approved sage/rose direction.
  'vintage_prints': StudioCategoryStyle(
    accent: Color(0xFFAD6A74),
    tint: Color(0xFFF2DCDC),
  ),
  // TEMP cinnamon, pending owner ruling — the warm ochre slot of the aged
  // palette, picked to stay distinct from cozy's terracotta and flowers'
  // mustard.
  'food': StudioCategoryStyle(
    accent: Color(0xFFA8784A),
    tint: Color(0xFFF0E3CF),
  ),
  'art': StudioCategoryStyle(
    accent: Color(0xFF9D6A80),
    tint: Color(0xFFEAD9E0),
  ),
};

/// Falls back to the app-wide accent so an unstyled new category degrades
/// gracefully instead of crashing the select screen.
StudioCategoryStyle categoryStyleFor(String categoryId) =>
    studioCategoryStyles[categoryId] ??
    const StudioCategoryStyle(
      accent: StudioColors.tomato,
      tint: StudioColors.onTomato,
    );

/// The app-wide theme: cream ground, one deep ink, flame actions.
/// Fredoka carries headings, titles and button words (always w600 in the
/// FillGood voice), Nunito carries everything else; Silkscreen ships in
/// the bundle for the PLANNED pixel chips — nothing renders it yet.
ThemeData studioTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: StudioColors.tomato,
        brightness: Brightness.light,
      ).copyWith(
        primary: StudioColors.tomato,
        onPrimary: StudioColors.onTomato,
        secondary: StudioColors.structureInk,
        tertiary: StudioColors.rose,
        surface: StudioColors.card,
        onSurface: StudioColors.ink,
        surfaceContainerHighest: StudioColors.track,
      );

  final base = ThemeData(colorScheme: scheme, fontFamily: 'Nunito');
  final textTheme = base.textTheme
      .apply(bodyColor: StudioColors.ink, displayColor: StudioColors.ink)
      .copyWith(
        bodySmall: base.textTheme.bodySmall?.copyWith(
          color: StudioColors.mutedInk,
        ),
        headlineSmall: base.textTheme.headlineSmall?.copyWith(
          fontFamily: displayFontFamily,
          fontWeight: displayFontWeight,
          color: StudioColors.ink,
        ),
        titleLarge: base.textTheme.titleLarge?.copyWith(
          fontFamily: displayFontFamily,
          fontWeight: displayFontWeight,
          color: StudioColors.ink,
        ),
        titleMedium: base.textTheme.titleMedium?.copyWith(
          fontFamily: displayFontFamily,
          fontWeight: displayFontWeight,
          color: StudioColors.ink,
        ),
        titleSmall: base.textTheme.titleSmall?.copyWith(
          fontFamily: displayFontFamily,
          fontWeight: displayFontWeight,
          color: StudioColors.ink,
        ),
      );

  return base.copyWith(
    scaffoldBackgroundColor: StudioColors.ground,
    textTheme: textTheme,
    // Every BackButton app-wide draws the v8 boxed arrow — a small card
    // with the ink border and a hard 3,3 shadow (tests still
    // find.byType(BackButton)). Ink, not Container: the IconButton paints
    // its pressed/ripple overlay beneath its child, so an opaque box would
    // swallow all tap feedback.
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (context) => Ink(
        width: 38,
        height: 38,
        decoration: const BoxDecoration(
          color: StudioColors.card,
          borderRadius: BorderRadius.all(Radius.circular(12)),
          border: Border.fromBorderSide(
            BorderSide(color: StudioColors.structureInk, width: 2),
          ),
          boxShadow: [
            BoxShadow(color: StudioColors.cardShadow, offset: Offset(3, 3)),
          ],
        ),
        child: const Center(child: RisoIcon(RisoGlyph.back)),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: StudioColors.ground,
      foregroundColor: StudioColors.ink,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
    ),
    // No cardTheme / bottomSheetTheme: PaintedCard replaced Card outright,
    // and the one bottom sheet (the size picker) paints its own floating
    // card over a transparent route — themed blocks here would style
    // invisible surfaces.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: StudioColors.tomato,
        foregroundColor: StudioColors.onTomato,
        // The v8 button: flame fill inside the ink border; the hard press
        // shadow under it is painted by [ButtonShadow] call sites.
        side: const BorderSide(color: StudioColors.structureInk, width: 2.5),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(buttonCornerRadius),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        textStyle: const TextStyle(
          fontFamily: displayFontFamily,
          fontWeight: displayFontWeight,
          fontSize: 15,
        ),
      ),
    ),
    // The v8 recessed controls: flame fill in an ink-rimmed lavender-grey
    // track, white knob (settings sliders and every switch).
    sliderTheme: const SliderThemeData(
      trackHeight: 7,
      activeTrackColor: StudioColors.tomato,
      inactiveTrackColor: StudioColors.track,
      thumbColor: StudioColors.card,
      trackShape: VintageSliderTrackShape(),
      thumbShape: VintageSliderThumbShape(),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(StudioColors.card),
      trackColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected)
            ? StudioColors.tomato
            : StudioColors.track,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(
        StudioColors.structureInk,
      ),
      trackOutlineWidth: const WidgetStatePropertyAll(2),
    ),
    // Top tabs (My Puzzles): the live tab speaks flame — word and underline
    // both — the rest sit muted on the cream, no hairline divider.
    tabBarTheme: TabBarThemeData(
      labelColor: StudioColors.tomato,
      indicatorColor: StudioColors.tomato,
      unselectedLabelColor: StudioColors.mutedInk,
      dividerColor: Colors.transparent,
      labelStyle: const TextStyle(
        fontFamily: 'Nunito',
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
      unselectedLabelStyle: const TextStyle(
        fontFamily: 'Nunito',
        fontSize: 12,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.2,
      ),
    ),
  );
}

/// The v8 slider track: the stock rounded track plus the 2px ink rim
/// around the whole groove (`.track`'s border) — a recessed control, not a
/// floating bar.
class VintageSliderTrackShape extends RoundedRectSliderTrackShape {
  const VintageSliderTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
    double additionalActiveTrackHeight = 2,
  }) {
    super.paint(
      context,
      offset,
      parentBox: parentBox,
      sliderTheme: sliderTheme,
      enableAnimation: enableAnimation,
      textDirection: textDirection,
      thumbCenter: thumbCenter,
      secondaryOffset: secondaryOffset,
      isDiscrete: isDiscrete,
      isEnabled: isEnabled,
      // The active side must not bulge past the rim.
      additionalActiveTrackHeight: 0,
    );
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = StudioColors.structureInk,
    );
  }
}

/// The v8 slider knob: a white disc with its own 2px ink rim
/// (`.track .knob`).
class VintageSliderThumbShape extends SliderComponentShape {
  const VintageSliderThumbShape({this.radius = 10});

  final double radius;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      Size.fromRadius(radius);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    context.canvas
      ..drawCircle(center, radius, Paint()..color = StudioColors.card)
      ..drawCircle(
        center,
        radius - 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = StudioColors.structureInk,
      );
  }
}
