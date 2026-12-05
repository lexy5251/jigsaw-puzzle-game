// Daily puzzle + streak overview:
// 1. Every calendar day maps to one catalog image — the "daily puzzle".
//    The pick starts from a date-seeded index (identical after a restart
//    and across platforms — no server involved) and walks forward past
//    every painting the player has already touched (owner ruling,
//    2026-12-02: the challenge always serves a FRESH painting — never one
//    finished or half-done in the gallery, never a past challenge win).
//    The resolved pick is pinned per day (daily_run.dart) so it cannot
//    change under the player as their exclusions grow mid-day.
// 2. The challenge is played in its own private slot (daily_run.dart);
//    ONLY that slot's finishes credit the streak — library runs of the
//    same painting are plain play (owner ruling, 2026-12-02).
// 3. Streak math works on day keys ("2026-11-02"): consecutive completed
//    days ending today (or yesterday — an unplayed today never shows a
//    broken streak before the day is over).
// Pure date/selection logic; storage lives in daily_streak.dart.

import 'piece_shapes.dart';
import 'puzzle_catalog.dart';

/// Calendar-day identity: "2026-11-02". Uses the device's local date and
/// zero-pads so keys sort chronologically as plain strings.
String dayKey(DateTime date) {
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '${date.year}-$month-$day';
}

/// [date]'s calendar day as a UTC midnight. All day arithmetic happens on
/// these values: adding or subtracting Durations on local DateTimes can
/// land on the wrong day around daylight-saving changes.
DateTime utcMidnight(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

/// The day key one calendar day before [day] (which must be valid) — the
/// credit grace window's other member, used to prune pinned picks.
String previousDayKey(String day) => dayKey(
  DateTime.parse('${day}T00:00:00Z').subtract(const Duration(days: 1)),
);

/// The puzzle image assigned to [date]'s calendar day: the date-seeded
/// pick, walked forward past [excludedIds] to the first fresh painting
/// (the owner's never-redo rule — callers pass the player's finished,
/// half-done and already-won paintings). A fully-played catalog falls
/// back to the plain seeded pick rather than serving nothing.
///
/// Seeded with [shapeSeedForKey] (stable across platforms — the same repo
/// rule as piece shapes). The pick still shifts as exclusions grow or the
/// catalog changes, which is why the resolved pick is PINNED per day
/// (see resolveDailyPuzzle in daily_run.dart) — this function alone is
/// only stable for a fixed date + exclusion set.
PuzzleImage dailyPuzzleFor(
  DateTime date, {
  List<PuzzleImage> catalog = puzzleCatalog,
  Set<String> excludedIds = const {},
}) {
  final seed = shapeSeedForKey('daily.${dayKey(date)}');
  final start = seed % catalog.length;
  for (var step = 0; step < catalog.length; step++) {
    final candidate = catalog[(start + step) % catalog.length];
    if (!excludedIds.contains(candidate.id)) {
      return candidate;
    }
  }
  return catalog[start];
}

/// Whether [day] is a real calendar day in canonical "2026-11-02" form.
/// Round-trip check: tryParse NORMALIZES malformed dates ("2026-11-31"
/// becomes Dec 1), which must not manufacture a creditable day.
bool isValidDayKey(String day) {
  final parsed = DateTime.tryParse('${day}T00:00:00Z');
  return parsed != null && dayKey(parsed) == day;
}

/// The day a finished daily run of [imageId] credits: [startedDay] — the
/// challenge day stamped into the slot's save — when the finish lands
/// within one day of it and the day's pinned pick (if any) agrees on the
/// painting. Null otherwise: nothing blooms.
///
/// Keying off the stamped day keeps the streak honest: a challenge begun
/// at 23:50 and finished at 00:05 (live, or reopened next morning) blooms
/// the pot of the day it belonged to, and a slot abandoned longer than
/// the grace credits nothing. The image check keeps it honest the other
/// way: when [pinnedPicks] names the day's painting, a run of any other
/// one (a stale pre-midnight card, a catalog reshuffle) must not bloom
/// that day. A day WITHOUT a pin trusts the run's own stamps: the slot is
/// only ever written by the daily flow, so an absent pin is treated as a
/// lost pin (both best-effort pin writes failed) — judging the run by the
/// raw seeded pick instead would disown a real run over a bookkeeping
/// hiccup, deleting live progress or burning an earned credit. The known
/// residual: [pinnedPicks] cannot tell an absent pin from one that is on
/// disk but momentarily unreadable (the store collapses a read error into
/// an empty map), so a transient read failure here can credit a run a
/// present pin would have refused. That is the accepted trade-off —
/// sparing a real run is worth more than refusing a rare wrong one — and
/// the cost is one cosmetic streak day, never lost progress. A null
/// [startedDay] (a save from before the stamp existed) credits nothing.
String? dailyRunCreditDay(
  String imageId,
  String? startedDay,
  DateTime completedAt, {
  Map<String, String> pinnedPicks = const {},
}) {
  if (startedDay == null || !isValidDayKey(startedDay)) {
    return null;
  }
  final started = DateTime.parse('${startedDay}T00:00:00Z');
  // One-day grace: finishing the day after the run began still blooms its
  // pot; any later (or a clock running backwards) credits nothing.
  final daysLate = utcMidnight(completedAt).difference(started).inDays;
  if (daysLate < 0 || daysLate > 1) {
    return null;
  }
  final pinned = pinnedPicks[startedDay];
  return (pinned == null || pinned == imageId) ? startedDay : null;
}

/// Full weekday names, Monday first (index = `DateTime.weekday - 1`).
const weekdayNames = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// The windowsill's streak phrase, kept here beside the streak math.
String streakLabel(int streak) => '$streak-day streak';

/// Consecutive completed days ending at [today] — or ending yesterday when
/// today is not done yet, so the streak reads "alive" until midnight.
int currentStreak(Set<String> completedDays, DateTime today) {
  var day = utcMidnight(today);
  const oneDay = Duration(days: 1);
  if (!completedDays.contains(dayKey(day))) {
    day = day.subtract(oneDay);
  }
  var streak = 0;
  while (completedDays.contains(dayKey(day))) {
    streak++;
    day = day.subtract(oneDay);
  }
  return streak;
}
