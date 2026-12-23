import 'package:flutter/material.dart';

import 'bonus_track.dart';
import 'daily_puzzle.dart';
import 'home_hero_card.dart';
import 'puzzle_catalog.dart';
import 'riso_markers.dart';
import 'studio_theme.dart';

/// The daily-puzzle "Begin card": today's image, the one action, and the
/// week's streak row inside the same card. The row moved in (owner ruling,
/// 2026-12-04): as a separate strip, players read it as "any puzzle fills
/// today", but only this challenge does — one card makes that link.
class DailyPuzzleCard extends StatelessWidget {
  const DailyPuzzleCard({
    super.key,
    required this.image,
    required this.now,
    required this.completedDays,
    required this.inProgress,
    required this.showBonusHook,
    required this.onPlay,
  });

  final PuzzleImage image;

  /// The challenge's day; also anchors the week row.
  final DateTime now;

  /// Day keys on which the daily challenge was finished.
  final Set<String> completedDays;

  /// Passed through to [DailyStreakRow.showBonusHook].
  final bool showBonusHook;

  /// Whether today's challenge run sits unfinished in the private daily
  /// slot — the card offers Continue for it. The slot model keeps the
  /// rule line honest in every pending state: Begin starts fresh and
  /// Continue resumes today's own run, so finishing either always blooms
  /// today's pot.
  final bool inProgress;

  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final doneToday = completedDays.contains(dayKey(now));
    final weekday = weekdayNames[now.weekday - 1];
    return HomeHeroCard(
      image: image,
      // Owner's v23 rulings: challenge wording, and no visible title.
      // Since 11-26 the status text is gone too — the card reads as
      // eyebrow + rule line + action.
      eyebrow: "TODAY'S CHALLENGE",
      showTitle: false,
      details: [
        // No bare status text in ANY state: the action is the status —
        // Begin, Continue, or the done sticker (owner rulings, UI-2 +
        // 11-26). The button is hidden from screen readers (the card is
        // one merged stop), so the pending states ride along here as an
        // invisible label, like the hidden title above.
        if (doneToday)
          // The rule line's promise, fulfilled in its own words — the
          // sticker alone read unclear on device (owner feedback 11-26).
          Text(
            "$weekday's piece clicked in.",
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.primary,
            ),
          )
        else ...[
          Semantics(label: _statusText(), child: const SizedBox.shrink()),
          // The rule players otherwise trip over: only this challenge
          // fills today's piece. Naming the day ties the line to the
          // tagged slot in the row below (owner's wording pick A, 12-04).
          Text.rich(
            TextSpan(
              text: 'Finish this puzzle to fill ',
              children: [
                TextSpan(
                  text: weekday,
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const TextSpan(text: '.'),
              ],
            ),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
      onTap: onPlay,
      // Maestro's handle: the card has no visible title, and its merged
      // label changes with every day's painting.
      semanticsIdentifier: 'daily-card',
      action: doneToday
          ? null
          : HeroCardButton(
              label: inProgress ? 'Continue' : 'Begin',
              onPressed: onPlay,
            ),
      marker: doneToday ? _doneMarker() : null,
      footer: DailyStreakRow(
        now: now,
        completedDays: completedDays,
        showBonusHook: showBonusHook,
      ),
    );
  }

  /// The catalog's own done mark (v21 status family): the rule line's
  /// piece, clicked in — the plant-era cactus retired with the pots
  /// (owner ruling, 11-26). The sticker's own 'Completed' label joins the
  /// merged card utterance.
  Widget _doneMarker() => const DonePieceSticker();

  /// Screen-reader-only: visually the Begin/Continue button carries the
  /// pending states, but it is excluded from semantics. The done state has
  /// its own visible line and sticker instead.
  String _statusText() => inProgress ? statusInProgressLabel : 'Not started';
}

/// The current week as a row of family pieces, Monday to Sunday, with one
/// compact text line; lives inside [DailyPuzzleCard]. A completed daily
/// clicks its piece in (tomato); today waits bigger under a TODAY tag,
/// dashed in tomato until filled; missed days are faint outlines and days
/// still to come are dotted, so the two never read alike.
class DailyStreakRow extends StatelessWidget {
  const DailyStreakRow({
    super.key,
    required this.now,
    required this.completedDays,
    required this.showBonusHook,
  });

  final DateTime now;
  final Set<String> completedDays;

  /// Whether the line may mention bonus pieces. False until the journey
  /// unlocks (5 first finishes): before the player has seen the bonus
  /// board in Collection, "bonus piece" would be an unexplained promise
  /// (owner ruling, 11-26). Pieces bank silently either way.
  final bool showBonusHook;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = utcMidnight(now);
    final monday = today.subtract(Duration(days: now.weekday - 1));
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Equal slots: inside the card there is less width, and big
            // accessibility text must shrink the tag, not overflow the row.
            for (var i = 0; i < 7; i++)
              Expanded(
                child: _dayPiece(theme, monday.add(Duration(days: i)), today),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _streakText(theme),
      ],
    );
  }

  /// One line under the pieces — a live streak speaks up in tomato bold,
  /// and the tail looks FORWARD: days until the run earns its next bonus
  /// piece, never more than [streakDaysPerPiece] away (owner ruling,
  /// 11-26 — "best/longest" was a backward stat that explained nothing;
  /// a near reward is the come-back-tomorrow hook).
  Widget _streakText(ThemeData theme) {
    final streak = currentStreak(completedDays, now);
    final style = theme.textTheme.bodyMedium;
    if (streak > 0) {
      final daysLeft = streakDaysPerPiece - streak % streakDaysPerPiece;
      return Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: streakLabel(streak),
              style: style?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            if (showBonusHook)
              TextSpan(
                text:
                    ' · $daysLeft ${daysLeft == 1 ? 'day' : 'days'} '
                    'to a bonus piece',
              ),
          ],
        ),
        textAlign: TextAlign.center,
        style: style,
      );
    }
    final line = completedDays.isEmpty
        ? 'One challenge a day builds your streak.'
        : 'The pieces wait, no pressure.';
    return Text(line, textAlign: TextAlign.center, style: style);
  }

  Widget _dayPiece(ThemeData theme, DateTime day, DateTime today) {
    final done = completedDays.contains(dayKey(day));
    final isToday = day == today;
    final upcoming = day.isAfter(today);
    // A piece's state is invisible to screen readers. One label per day
    // replaces the bare weekday letter; container keeps each day its own
    // announcement instead of merging into the strip.
    return Semantics(
      container: true,
      label: _daySemantics(day, today, done),
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (isToday) ...[
            const FittedBox(fit: BoxFit.scaleDown, child: _TodayTag()),
            const SizedBox(height: 3),
          ],
          Opacity(
            opacity: done || isToday ? 1.0 : (upcoming ? 0.5 : 0.55),
            // 22/28: the streak is the screen's retention hook and earns
            // hero-adjacent weight (owner ruling, 11-26).
            child: _piece(
              size: isToday ? 28 : 22,
              done: done,
              isToday: isToday,
              upcoming: upcoming,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _letters[day.weekday - 1],
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: isToday ? FontWeight.w800 : FontWeight.w600,
              color: theme.colorScheme.onSurface.withValues(
                alpha: isToday ? 1 : 0.55,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _piece({
    required double size,
    required bool done,
    required bool isToday,
    required bool upcoming,
  }) {
    if (done) {
      return FamilyPiece(
        size: size,
        fill: StudioColors.tomato,
        // Today's win gets the print rim, like the sticker.
        stroke: isToday ? StudioColors.structureInk : null,
        strokeWidth: 3.5,
      );
    }
    if (isToday) {
      // Dashed flame: the open slot this card's challenge fills.
      return FamilyPiece(
        size: size,
        stroke: StudioColors.tomato,
        strokeWidth: 4,
        dashes: (dash: 5, gap: 4),
      );
    }
    return FamilyPiece(
      size: size,
      stroke: StudioColors.structureInk,
      strokeWidth: 4,
      // Dotted = not yet; solid faint = missed. Opacity alone made the two
      // nearly identical.
      dashes: upcoming ? (dash: 0.1, gap: 6) : null,
    );
  }

  String _daySemantics(DateTime day, DateTime today, bool done) {
    final name = weekdayNames[day.weekday - 1];
    if (done) {
      return '$name: done';
    }
    if (day == today) {
      return '$name: today, not done yet';
    }
    return day.isAfter(today) ? '$name: upcoming' : '$name: not done';
  }
}

/// The small label that marks today's slot in the week row.
///
/// Tomato outline, not a filled ink chip: it shares the dashed piece's
/// colour so tag and slot read as one marker, without outweighing the row.
class _TodayTag extends StatelessWidget {
  const _TodayTag();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: StudioColors.tomato, width: 1.5),
        borderRadius: const BorderRadius.all(Radius.circular(5)),
      ),
      child: Padding(
        // Same padding as the old filled chip, so the outer size is
        // unchanged: DecoratedBox paints the border over this padding
        // rather than adding room for it.
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
        child: Text(
          'TODAY',
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: StudioColors.tomato,
            fontSize: 9,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
      ),
    );
  }
}
