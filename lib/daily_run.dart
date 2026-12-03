// Daily-run slot overview:
// 1. The daily challenge plays in ONE private save slot, fully separate
//    from the library BOTH ways (owner ruling, 2026-12-02): it never
//    appears in My Puzzles, the grid pills, the size sheet, or the
//    continue card; library runs of the same painting never earn the
//    streak; and a challenge win writes no completion record — the
//    painting stays fresh in the gallery, replayable as new.
// 2. The slot holds a normal PuzzleSaveState. Its startedDay IS the
//    challenge day the run belongs to, its imageId the painting it was cut
//    from, and its piece count identifies the size — nothing else needs
//    storing.
// 3. One run at a time: beginning a daily overwrites the slot, finishing
//    deletes it, and an unfinished run simply goes stale once its credit
//    grace runs out. The home refresh sweeps stale slots and settles
//    finished ones whose record writes failed (the slot has no visible
//    Resume surface, so the refresh is the one retry seam that always
//    runs).
// 4. The challenge always serves a FRESH painting (owner ruling,
//    2026-12-02): [resolveDailyPuzzle] walks the date-seeded pick past
//    everything the player touched and PINS the result for the day, so
//    the card's painting cannot change underneath them as exclusions
//    grow. Wins enter the played history, so no painting is ever the
//    challenge twice.

import 'daily_puzzle.dart';
import 'daily_streak.dart';
import 'puzzle_catalog.dart';
import 'puzzle_save.dart';

/// The one key the daily challenge saves under. Deliberately outside the
/// 'save.' prefix, so every library scan ([PuzzleSaveStore.listSavedKeys])
/// is blind to the slot by construction rather than by filtering.
const dailyRunSaveKey = 'daily.run';

/// What sits in the daily slot: the snapshot and the size its piece count
/// matches. The challenge day and painting read straight off the
/// snapshot's own stamps — [loadDailyRun] guarantees both are present, so
/// a slot can never disagree with its save.
class DailyRunSlot {
  const DailyRunSlot({required this.save, required this.size});

  final PuzzleSaveState save;
  final PuzzleSize size;

  /// Day key ("2026-11-02") of the challenge this run belongs to.
  String get day => save.startedDay!;

  /// Catalog id of the painting this run was cut from.
  String get imageId => save.imageId!;

  /// Whether every piece is locked — a finished run whose record writes
  /// are still owed (the finish flow deletes the slot once they land).
  bool get isFinished => save.lockedPieceIndexes.length == size.pieceCount;
}

/// The slot's current run — or null when the slot is empty, corrupt,
/// missing its day or painting stamp, day-stamped with garbage, or
/// matching no offered size, which all read the same "no run".
Future<DailyRunSlot?> loadDailyRun(
  PuzzleSaveStore store, {
  List<PuzzleSize> sizes = puzzleSizes,
}) async {
  final save = await store.load(dailyRunSaveKey);
  final day = save?.startedDay;
  if (save == null || save.imageId == null || day == null) {
    return null;
  }
  // A malformed day would dodge every date comparison downstream (and a
  // "future" string check), so it is rejected as no-run here, once.
  if (!isValidDayKey(day)) {
    return null;
  }
  // Piece counts are distinct across the ladder (pinned by the square-grid
  // test), so the consistency check identifies the size the snapshot was
  // cut for.
  for (final size in sizes) {
    if (save.isConsistentFor(size.pieceCount)) {
      return DailyRunSlot(save: save, size: size);
    }
  }
  return null;
}

/// Whether the daily card may offer Continue for [slot] as today's
/// challenge [dailyImageId]: the run must be TODAY's (yesterday's day is
/// over), of TODAY's painting (a catalog update can reshuffle the pick out
/// from under a half-done run — its snapshot must not reopen under the new
/// painting's art), and written at the current catalog resolution (the
/// game's scale guard starts any other width fresh, and Continue must
/// never silently restart).
bool dailyRunResumable(DailyRunSlot slot, DateTime now, String dailyImageId) =>
    slot.day == dayKey(now) &&
    slot.imageId == dailyImageId &&
    slot.save.resumableAtCurrentResolution;

/// Loads the slot, deletes a run that can no longer credit anything, and
/// returns the survivor (or null). Staleness delegates to
/// [dailyRunCreditDay] — the sweep must never outlive or undercut the one
/// credit rule — except that a FUTURE-dated run is spared: after a clock
/// rollback it becomes today's creditable run again once the date catches
/// up. An unreadable slot is deleted too; leaving it would park garbage in
/// the slot forever.
Future<DailyRunSlot?> sweepDailyRun(
  PuzzleSaveStore store,
  DateTime now, {
  DailyStreakStore streakStore = const SharedPreferencesDailyStreakStore(),
  Map<String, String>? pinnedPicks,
}) async {
  // The picks snapshot is read BEFORE the slot (callers in a refresh pass
  // their own, so all the daily helpers agree on the day's painting). The
  // order matters for the STALE-RUN delete below: it leaves no suspension
  // point between that load and the delete, so the run the sweep judges is
  // the run it deletes. (The unreadable-slot delete just below re-reads to
  // close its own gap — see there.)
  final picks = pinnedPicks ?? await streakStore.pinnedPicks();
  final slot = await loadDailyRun(store);
  if (slot == null) {
    // An occupied-but-unreadable slot needs the delete, but two things can
    // make this branch wrong without care: the save store swallows a
    // transient read error into null (a HEALTHY run reads as no-run), and a
    // fresh run can claim the slot between the probe and the delete. So
    // re-load right before deleting — with no await between that read and
    // the delete — and delete only if it is STILL unreadable, so a readable
    // (or newly-written) run is never destroyed.
    if (await store.exists(dailyRunSaveKey) &&
        await loadDailyRun(store) == null) {
      await store.delete(dailyRunSaveKey);
    }
    return null;
  }
  if (slot.day.compareTo(dayKey(now)) > 0) {
    return slot;
  }
  if (dailyRunCreditDay(slot.imageId, slot.day, now, pinnedPicks: picks) ==
      null) {
    await store.delete(dailyRunSaveKey);
    return null;
  }
  return slot;
}

/// Records one challenge finish — THE one credit recipe, shared by the
/// live finish (game screen) and the home-refresh retry (settle), so the
/// two paths can never drift: the win enters the played history
/// (best-effort — a lost write risks one far-future repeat, never a
/// broken streak), then the day blooms by [dailyRunCreditDay]'s rule.
/// Returns false only when a credit was due but could not be stored.
Future<bool> recordDailyFinish({
  required String imageId,
  required String? startedDay,
  required DateTime now,
  DailyStreakStore streakStore = const SharedPreferencesDailyStreakStore(),
  Map<String, String>? pinnedPicks,
}) async {
  await streakStore.markImagePlayed(imageId);
  final day = dailyRunCreditDay(
    imageId,
    startedDay,
    now,
    pinnedPicks: pinnedPicks ?? await streakStore.pinnedPicks(),
  );
  if (day == null) {
    return true;
  }
  return streakStore.markCompleted(day);
}

/// Retries the record writes of a FINISHED run left in the slot. A wedged
/// write keeps the slot as the retry vehicle (same contract as library
/// saves), but the slot has no Resume row anywhere — this, called from the
/// home refresh, is its retry surface. Returns true when the run was
/// settled (and its slot entry, if it still held that run, deleted); false
/// leaves it for the next refresh.
///
/// The streak day is re-derived by the normal credit rule (null once the
/// grace has passed — that day is honestly lost). No completion record is
/// written — a challenge win leaves no library trace (owner ruling,
/// 2026-12-02) — but the win does enter the played history, best-effort,
/// so the pick never serves this painting again.
Future<bool> settleFinishedDailyRun(
  PuzzleSaveStore saveStore,
  DailyRunSlot slot,
  DateTime now, {
  DailyStreakStore streakStore = const SharedPreferencesDailyStreakStore(),
  Map<String, String>? pinnedPicks,
}) async {
  if (!slot.isFinished) {
    return false;
  }
  // A FUTURE-dated finish must wait, exactly as the sweep spares it:
  // settling now would find no creditable day, delete the slot and burn
  // the painting into the history — destroying the credit the sparing
  // exists to preserve. Once the date catches up it settles normally.
  if (slot.day.compareTo(dayKey(now)) > 0) {
    return false;
  }
  final settled = await recordDailyFinish(
    imageId: slot.imageId,
    startedDay: slot.day,
    now: now,
    streakStore: streakStore,
    pinnedPicks: pinnedPicks,
  );
  if (settled) {
    // The record writes above are suspension points: a NEW challenge run
    // can claim the slot while they land (Begin clears and rewrites it).
    // Only the run that was just settled may be deleted — a fresh claimant
    // differs in day, painting, size, or (a same-day same-size restart)
    // finished-ness. The re-load is the last await before the delete, so no
    // other suspension point can let the slot change between the two.
    final current = await loadDailyRun(saveStore);
    if (current != null &&
        current.isFinished &&
        current.day == slot.day &&
        current.imageId == slot.imageId &&
        current.size.pieceCount == slot.size.pieceCount) {
      await saveStore.delete(dailyRunSaveKey);
    }
  }
  return settled;
}

/// Resolves [now]'s challenge painting: the already-pinned pick while it
/// is today's and still in the catalog; otherwise the first fresh painting
/// by the seeded walk — skipping [finishedIds] (gallery finishes),
/// [inProgressIds] (half-done library runs and a stale slot run), and
/// every past challenge win — pinned for the rest of the day so the card
/// never changes under the player.
///
/// Exhaustion policy (owner ruling, 2026-12-03): once the player has
/// touched EVERYTHING, the challenge repeats finished or already-won
/// paintings — a repeat is still a playable challenge — but never serves
/// a half-done one, which would read as resuming a run it is not.
Future<PuzzleImage> resolveDailyPuzzle(
  DateTime now, {
  required DailyStreakStore streakStore,
  Set<String> finishedIds = const {},
  Set<String> inProgressIds = const {},
  String? activeRunImageId,
  List<PuzzleImage> catalog = puzzleCatalog,
  Map<String, String>? pinnedPicks,
}) async {
  final today = dayKey(now);
  final byId = {for (final image in catalog) image.id: image};
  // Prefer the caller's one refresh-wide snapshot so the sweep, the settle
  // and this resolver read the same picks (the home refresh passes it);
  // fall back to a fresh read for standalone callers.
  final pinned = (pinnedPicks ?? await streakStore.pinnedPicks())[today];
  if (pinned != null && byId.containsKey(pinned)) {
    return byId[pinned]!;
  }
  // No pin, but TODAY's challenge run exists ([activeRunImageId]): that
  // run IS the day's pick by construction — it was launched from the
  // card. Re-pin and serve it; walking past it (e.g. because a library
  // run of the same painting marks it in-progress) would strand it.
  if (activeRunImageId != null && byId.containsKey(activeRunImageId)) {
    await streakStore.pinPick(today, activeRunImageId);
    return byId[activeRunImageId]!;
  }
  final touched = {
    ...finishedIds,
    ...inProgressIds,
    ...await streakStore.playedImageIds(),
  };
  var pick = dailyPuzzleFor(now, catalog: catalog, excludedIds: touched);
  if (touched.contains(pick.id)) {
    // Every painting is touched (the walk fell back): serve the least-bad
    // repeat — a finished or already-won painting, never a half-done one.
    pick = dailyPuzzleFor(now, catalog: catalog, excludedIds: inProgressIds);
  }
  // Best-effort: an unpinned pick re-resolves next refresh — it may then
  // shift if the exclusions grew, but it can never crash the card. The
  // Begin flow writes the pin a second time as a safety net.
  await streakStore.pinPick(today, pick.id);
  return pick;
}
