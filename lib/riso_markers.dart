// The puzzle-piece status family (owner's v21 pick A): done, ongoing and
// streak all speak in the app's own object. One shape — riso_icons'
// familyPiecePath — so the nav icon, the done sticker, the % pill, the
// category meter and the home streak can never drift apart.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'riso_icons.dart';
import 'story_trail_art.dart' show dashPath;
import 'studio_theme.dart';

/// The category header's progress line; shared with tests.
/// One family piece, painted. The building block of every marker.
class FamilyPiece extends StatelessWidget {
  const FamilyPiece({
    super.key,
    required this.size,
    this.fill,
    this.stroke,
    this.strokeWidth = 3,
    this.outline,
    this.rotationDegrees = 0,
    this.dashes,
  });

  final double size;

  /// Solid ink; null paints no fill.
  final Color? fill;

  /// Stroked ink; null paints no stroke.
  final Color? stroke;
  final double strokeWidth;

  /// A contrasting rim around a filled piece (the done sticker's cream
  /// edge); drawn outside the fill.
  final Color? outline;

  final double rotationDegrees;

  /// Breaks the [stroke] into dashes, in the 48-unit icon grid. A
  /// near-zero dash with round caps draws dots.
  final ({double dash, double gap})? dashes;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: _FamilyPiecePainter(
        fill: fill,
        stroke: stroke,
        strokeWidth: strokeWidth,
        outline: outline,
        rotationDegrees: rotationDegrees,
        dashes: dashes,
      ),
    );
  }
}

class _FamilyPiecePainter extends CustomPainter {
  const _FamilyPiecePainter({
    required this.fill,
    required this.stroke,
    required this.strokeWidth,
    required this.outline,
    required this.rotationDegrees,
    required this.dashes,
  });

  final Color? fill;
  final Color? stroke;
  final double strokeWidth;
  final Color? outline;
  final double rotationDegrees;
  final ({double dash, double gap})? dashes;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.shortestSide / 48);
    if (rotationDegrees != 0) {
      canvas
        ..translate(24, 24)
        ..rotate(rotationDegrees * math.pi / 180)
        ..translate(-24, -24);
    }
    final path = familyPiecePath();
    if (outline case final rim?) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth * 2
          ..strokeJoin = StrokeJoin.round
          ..color = rim,
      );
    }
    if (fill case final ink?) {
      canvas.drawPath(path, Paint()..color = ink);
    }
    if (stroke case final ink?) {
      canvas.drawPath(
        switch (dashes) {
          null => path,
          final d => dashPath(path, dash: d.dash, gap: d.gap),
        },
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeJoin = StrokeJoin.round
          // Round caps turn the dotted style's tiny dashes into dots.
          ..strokeCap = dashes == null ? StrokeCap.butt : StrokeCap.round
          ..color = ink,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FamilyPiecePainter old) =>
      old.fill != fill ||
      old.stroke != stroke ||
      old.strokeWidth != strokeWidth ||
      old.outline != outline ||
      old.rotationDegrees != rotationDegrees ||
      old.dashes != dashes;
}

/// The clicked-in piece, sans semantics: a flame piece with the pale halo
/// and a thin espresso print line (v8 `.donesticker`), tilted like it was
/// slapped on. [DonePieceSticker] and the completion card's journey pickup
/// share this one recipe so the two cannot drift apart.
class StickerPiece extends StatelessWidget {
  const StickerPiece({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    return FamilyPiece(
      size: size,
      fill: StudioColors.tomato,
      outline: StudioColors.onTomato,
      stroke: StudioColors.structureInk,
      strokeWidth: 2.2,
      rotationDegrees: 8,
    );
  }
}

/// "Done" — the [StickerPiece] with its status label. Sits on a card's
/// top-right corner, hanging slightly over the edge. The old
/// displaced-copy shadow retired with the vintage lock — the halo alone
/// lifts it off the photo.
class DonePieceSticker extends StatelessWidget {
  const DonePieceSticker({super.key, this.size = 44});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      // Own node: without it the label merges into the card's
      // title-labelled node and completed state goes silent for a11y/e2e.
      container: true,
      label: statusCompletedLabel,
      child: SizedBox.square(
        dimension: size,
        child: StickerPiece(size: size),
      ),
    );
  }
}

/// "Ongoing" — a cream pill with an open (stroked) piece and the percent,
/// both in flame (v8 `.pctpill`): borderless, floating on a small
/// translucent shadow — chunky borders are menu chrome, and this pill
/// lives on the art. Sits on a card's bottom-right corner, inside the
/// photo.
class ProgressPiecePill extends StatelessWidget {
  const ProgressPiecePill({super.key, required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: statusInProgressLabel,
      value: '$percent%',
      // The visual % must not merge into the label (e2e matches it exactly).
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(7, 4, 10, 4),
        decoration: const BoxDecoration(
          color: StudioColors.card,
          borderRadius: BorderRadius.all(Radius.circular(999)),
          boxShadow: [
            BoxShadow(color: StudioColors.warmShadow, offset: Offset(1, 2)),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const FamilyPiece(
              size: 15,
              stroke: StudioColors.tomato,
              strokeWidth: 5,
            ),
            const SizedBox(width: 4),
            Text(
              '$percent%',
              style: const TextStyle(
                fontFamily: 'Nunito',
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: StudioColors.tomato,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
