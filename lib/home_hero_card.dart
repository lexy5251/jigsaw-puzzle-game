import 'package:flutter/material.dart';

import 'puzzle_catalog.dart';
import 'story_trail_art.dart' show dashPath;
import 'studio_surfaces.dart';
import 'studio_theme.dart';

/// The home screen's hero-card scaffold, shared by the daily Begin card and
/// the continue card. The two sit stacked on the home screen and must read
/// as one family — sharing the scaffold (framed thumbnail, small-caps
/// eyebrow, one-line title, detail lines, trailing action) makes drift
/// impossible instead of merely unlikely.
class HomeHeroCard extends StatelessWidget {
  const HomeHeroCard({
    super.key,
    required this.image,
    required this.eyebrow,
    required this.details,
    required this.onTap,
    this.action,
    this.marker,
    this.semanticsIdentifier,
    this.showTitle = true,
    this.footer,
  });

  /// The painting on the card; also provides the title line and the
  /// thumbnail's decode-failure fallback text.
  final PuzzleImage image;

  /// Small-caps kicker above the title ("TODAY'S PAINTING").
  final String eyebrow;

  /// Lines under the title (status, rule hints), styled by the caller.
  final List<Widget> details;

  final VoidCallback onTap;

  /// The card's button, if it has one. Trailing on wide layouts; dropped
  /// under the text on narrow phones or enlarged text. The scaffold hides
  /// it from screen readers — the card itself is the one semantic tap
  /// target (merged below), so they hear a single stop instead of the
  /// card and then a redundant button.
  final Widget? action;

  /// Non-interactive trailing ornament (the daily card's done sticker).
  /// Always keeps the row slot; callers pass [marker] or [action], not
  /// both.
  final Widget? marker;

  /// Stable e2e hook; null for cards found by their texts.
  final String? semanticsIdentifier;

  /// The daily card hides its visible title (owner's v23 "three info"
  /// ruling — the photo speaks); the painting's name stays in the merged
  /// screen-reader utterance either way.
  final bool showTitle;

  /// Extra content under a dashed rule (the daily card's week row). It
  /// sits outside the tap target and the merged screen-reader stop, so its
  /// parts keep their own announcements and a tap on it starts nothing.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Enlarged text or a narrow phone: the action moves under the text
    // instead of crushing the title.
    final stacked =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(16) > 24;
    final rowTrailing = marker ?? (stacked ? null : action);
    final actionBelow = stacked ? action : null;

    // Id and button role sit INSIDE the merge so they fold into the card's
    // one node. Outside it, iOS got a second, nameless "button" stop beside
    // the card, and Maestro saw the id and the text on different nodes.
    final tappable = MergeSemantics(
      child: Semantics(
        identifier: semanticsIdentifier,
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, footer == null ? 16 : 12),
            child: actionBelow == null
                ? _info(theme, trailing: rowTrailing)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _info(theme, trailing: rowTrailing),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: ExcludeSemantics(child: actionBelow),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );

    return PaintedCard(
      child: switch (footer) {
        null => tappable,
        final below => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tappable,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _DashedRule(),
                  const SizedBox(height: 14),
                  below,
                ],
              ),
            ),
          ],
        ),
      },
    );
  }

  Widget _info(ThemeData theme, {required Widget? trailing}) {
    return Row(
      children: [
        FramedThumbnail(
          dimension: 72,
          assetPath: image.assetPath,
          title: image.title,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(eyebrow, style: eyebrowTextStyle(theme)),
              if (showTitle) ...[
                const SizedBox(height: 2),
                Text(
                  image.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
              ] else
                // Keeps the painting's name in the merged utterance while
                // the visible card stays title-less.
                Semantics(label: image.title, child: const SizedBox.shrink()),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 2),
                ...details,
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: 8),
          // A marker carries its own semantics; an action is hidden (the
          // merged card is the tap target).
          identical(trailing, marker)
              ? trailing
              : ExcludeSemantics(child: trailing),
        ],
      ],
    );
  }
}

/// The hero cards' compact action button — one definition, two voices:
/// flame for the day's call to action (Begin), [ghost] cream for the
/// quieter Resume (v8 `.btn.ghost`). Both carry the hard press shadow,
/// a step shallower than full-width buttons at this compact size.
class HeroCardButton extends StatelessWidget {
  const HeroCardButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.ghost = false,
  });

  final String label;
  final VoidCallback onPressed;

  /// Card fill and ink text instead of flame.
  final bool ghost;

  @override
  Widget build(BuildContext context) {
    return ButtonShadow(
      // A step shallower than full-width buttons at this compact size.
      offset: const Offset(0, 3),
      child: FilledButton(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          visualDensity: VisualDensity.compact,
          backgroundColor: ghost ? StudioColors.card : null,
          foregroundColor: ghost ? StudioColors.ink : null,
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    );
  }
}

/// A thin dashed line splitting a card into sections.
class _DashedRule extends StatelessWidget {
  const _DashedRule();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      height: 2,
      width: double.infinity,
      child: CustomPaint(painter: _DashedRulePainter()),
    );
  }
}

class _DashedRulePainter extends CustomPainter {
  const _DashedRulePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final line = Path()
      ..moveTo(0, size.height / 2)
      ..lineTo(size.width, size.height / 2);
    canvas.drawPath(
      dashPath(line, dash: 6, gap: 5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.height
        ..color = StudioColors.track,
    );
  }

  @override
  bool shouldRepaint(_DashedRulePainter old) => false;
}
