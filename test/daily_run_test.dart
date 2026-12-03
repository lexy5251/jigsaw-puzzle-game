import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/daily_puzzle.dart';
import 'package:jigsaw_puzzle/daily_run.dart';
import 'package:jigsaw_puzzle/daily_streak.dart';
import 'package:jigsaw_puzzle/puzzle_catalog.dart';
import 'package:jigsaw_puzzle/puzzle_completion.dart';
import 'package:jigsaw_puzzle/puzzle_save.dart';

import 'test_helpers.dart';

/// Covers the daily challenge's private save slot.
void main() {
  final now = DateTime(2026, 11, 6, 14);

  /// The real catalog's pick for [day] — slots are stamped with their
  /// day's actual painting, so credit-dependent cases must match it.
  String pickFor(String day) =>
      dailyPuzzleFor(DateTime.parse('${day}T12:00:00')).id;

  PuzzleSaveState slotSave({
    required String? day,
    String? imageId = 'x',
    int pieceCount = 25,
    int placed = 0,
  }) => partiallyPlacedSave(
    pieceCount,
    placed: placed,
    startedDay: day,
    imageId: imageId,
    boardWidth: catalogImageWidth,
  );

  test('the slot key stays outside every other storage namespace', () {
    // The library-invisibility contract is "by construction": these pins
    // keep a rename from silently pulling the slot into the save scans,
    // the completion scans, or a streak-store wipe.
    expect(dailyRunSaveKey.startsWith(puzzleSaveKeyPrefix), isFalse);
    expect(dailyRunSaveKey.startsWith(puzzleCompletionKeyPrefix), isFalse);
    // The streak store's one entry (daily_streak.dart).
    expect(dailyRunSaveKey, isNot('daily.days'));
  });

  group('loadDailyRun', () {
    test('an empty slot reads as no run', () async {
      expect(await loadDailyRun(InMemorySaveStore()), isNull);
    });

    test('identifies the size by the snapshot piece count', () async {
      final store = InMemorySaveStore();
      final size = puzzleSizes[1];
      await store.save(
        dailyRunSaveKey,
        slotSave(day: '2026-11-06', pieceCount: size.pieceCount),
      );
      final slot = await loadDailyRun(store);
      expect(slot!.size, size);
      expect(slot.day, '2026-11-06');
      expect(slot.imageId, 'x');
    });

    test(
      'a snapshot without a day or painting stamp reads as no run',
      () async {
        for (final save in [
          slotSave(day: null),
          slotSave(day: '2026-11-06', imageId: null),
        ]) {
          final store = InMemorySaveStore();
          await store.save(dailyRunSaveKey, save);
          expect(await loadDailyRun(store), isNull);
        }
      },
    );

    test('a malformed day stamp reads as no run', () async {
      final store = InMemorySaveStore();
      await store.save(dailyRunSaveKey, slotSave(day: 'garbage'));
      expect(await loadDailyRun(store), isNull);
    });

    test('a snapshot matching no offered size reads as no run', () async {
      final store = InMemorySaveStore();
      await store.save(
        dailyRunSaveKey,
        slotSave(day: '2026-11-06', pieceCount: 3),
      );
      expect(await loadDailyRun(store), isNull);
    });
  });

  group('dailyRunResumable', () {
    DailyRunSlot slotOf({
      required String day,
      String imageId = 'x',
      int? boardWidth = catalogImageWidth,
    }) => DailyRunSlot(
      save: fullTraySave(
        puzzleSizes.first.pieceCount,
        startedDay: day,
        imageId: imageId,
        boardWidth: boardWidth,
      ),
      size: puzzleSizes.first,
    );

    test("today's run of today's painting resumes", () {
      expect(dailyRunResumable(slotOf(day: '2026-11-06'), now, 'x'), isTrue);
    });

    test("yesterday's run does not — its day is over", () {
      expect(dailyRunResumable(slotOf(day: '2026-11-05'), now, 'x'), isFalse);
    });

    test('a run of ANOTHER painting does not (reshuffled pick)', () {
      // An app update can reshuffle today's pick; the old run's snapshot
      // must not reopen under the new painting's art.
      expect(dailyRunResumable(slotOf(day: '2026-11-06'), now, 'y'), isFalse);
    });

    test('a width-mismatched (or pre-stamp) run does not', () {
      expect(
        dailyRunResumable(
          slotOf(day: '2026-11-06', boardWidth: 9999),
          now,
          'x',
        ),
        isFalse,
      );
      expect(
        dailyRunResumable(
          slotOf(day: '2026-11-06', boardWidth: null),
          now,
          'x',
        ),
        isFalse,
      );
    });
  });

  group('sweepDailyRun', () {
    Future<InMemorySaveStore> storeWithSlot(PuzzleSaveState save) async {
      final store = InMemorySaveStore();
      await store.save(dailyRunSaveKey, save);
      return store;
    }

    test("spares today's and yesterday's creditable runs", () async {
      for (final day in ['2026-11-06', '2026-11-05']) {
        final store = await storeWithSlot(
          slotSave(day: day, imageId: pickFor(day)),
        );
        final slot = await sweepDailyRun(store, now);
        expect(slot?.day, day, reason: 'slot of $day must survive');
        expect(await store.exists(dailyRunSaveKey), isTrue);
      }
    });

    test('spares a future-dated run (clock rolled back)', () async {
      // Begun "tomorrow", seen after a westward clock change: once the
      // date catches up it is today's creditable run again — deleting it
      // would destroy live progress.
      final store = await storeWithSlot(
        slotSave(day: '2026-11-07', imageId: pickFor('2026-11-07')),
      );
      expect((await sweepDailyRun(store, now))?.day, '2026-11-07');
      expect(await store.exists(dailyRunSaveKey), isTrue);
    });

    test('deletes runs older than the credit grace', () async {
      final store = await storeWithSlot(
        slotSave(day: '2026-11-04', imageId: pickFor('2026-11-04')),
      );
      expect(await sweepDailyRun(store, now), isNull);
      expect(await store.exists(dailyRunSaveKey), isFalse);
    });

    test('deletes an unreadable slot', () async {
      // A day-less snapshot can never credit or resume; leaving it would
      // park garbage in the slot forever.
      final store = await storeWithSlot(slotSave(day: null));
      expect(await sweepDailyRun(store, now), isNull);
      expect(await store.exists(dailyRunSaveKey), isFalse);
    });

    test('is a no-op on an empty slot', () async {
      final store = InMemorySaveStore();
      expect(await sweepDailyRun(store, now), isNull);
      expect(await store.exists(dailyRunSaveKey), isFalse);
    });

    test('a PINNED pick diverging from the seeded one still survives', () async {
      // The never-redo walk can pin a painting the raw date seed would not
      // choose; the sweep must consult the pin or it would delete today's
      // own active run as "wrong painting".
      final streak = InMemoryDailyStreakStore();
      await streak.pinPick('2026-11-06', 'pinned-not-seeded');
      final store = await storeWithSlot(
        slotSave(day: '2026-11-06', imageId: 'pinned-not-seeded'),
      );
      final slot = await sweepDailyRun(store, now, streakStore: streak);
      expect(slot?.imageId, 'pinned-not-seeded');
      expect(await store.exists(dailyRunSaveKey), isTrue);
    });
  });

  group('settleFinishedDailyRun', () {
    final day = dayKey(now);
    final image = pickFor(day);
    final size = puzzleSizes.first;

    Future<
      ({
        InMemorySaveStore saves,
        InMemoryDailyStreakStore streak,
        DailyRunSlot slot,
      })
    >
    fixture({required int placed, String? slotDay}) async {
      final saves = InMemorySaveStore();
      await saves.save(
        dailyRunSaveKey,
        slotSave(day: slotDay ?? day, imageId: image, placed: placed),
      );
      return (
        saves: saves,
        streak: InMemoryDailyStreakStore(),
        slot: (await loadDailyRun(saves))!,
      );
    }

    test('an unfinished run is left alone', () async {
      final f = await fixture(placed: 3);
      expect(
        await settleFinishedDailyRun(
          f.saves,
          f.slot,
          now,
          streakStore: f.streak,
        ),
        isFalse,
      );
      expect(await f.saves.exists(dailyRunSaveKey), isTrue);
      expect(await f.streak.completedDays(), isEmpty);
      // Not played either: only a WIN enters the never-redo history.
      expect(await f.streak.playedImageIds(), isEmpty);
    });

    test(
      'a finished run credits the day, enters the history, leaves no '
      'library trace, and clears the slot',
      () async {
        final f = await fixture(placed: size.pieceCount);
        final completions = InMemoryCompletionStore();
        expect(
          await settleFinishedDailyRun(
            f.saves,
            f.slot,
            now,
            streakStore: f.streak,
          ),
          isTrue,
        );
        expect(await f.streak.completedDays(), {day});
        expect(await f.streak.playedImageIds(), {image});
        // The separation ruling (2026-12-02): the settle writes no
        // completion record — the painting stays fresh in the gallery.
        expect(
          await completions.isCompletedForGrid(
            imageId: image,
            columns: size.columns,
            rows: size.rows,
          ),
          isFalse,
        );
        expect(await f.saves.exists(dailyRunSaveKey), isFalse);
      },
    );

    test(
      'past the grace the day is lost but the win still enters the history',
      () async {
        final staleDay = '2026-11-01';
        final saves = InMemorySaveStore();
        await saves.save(
          dailyRunSaveKey,
          slotSave(
            day: staleDay,
            imageId: pickFor(staleDay),
            placed: size.pieceCount,
          ),
        );
        final streak = InMemoryDailyStreakStore();
        final slot = (await loadDailyRun(saves))!;
        expect(
          await settleFinishedDailyRun(saves, slot, now, streakStore: streak),
          isTrue,
        );
        expect(await streak.completedDays(), isEmpty);
        expect(await streak.playedImageIds(), {pickFor(staleDay)});
        expect(await saves.exists(dailyRunSaveKey), isFalse);
      },
    );

    test('a failed streak write keeps the slot for the next refresh', () async {
      final f = await fixture(placed: size.pieceCount);
      final streak = _FailingStreakWriteStore();
      expect(
        await settleFinishedDailyRun(f.saves, f.slot, now, streakStore: streak),
        isFalse,
      );
      expect(await f.saves.exists(dailyRunSaveKey), isTrue);
      // The history mark is best-effort and already landed — losing it on
      // retry would risk a far-future repeat for no gain.
      expect(await streak.playedImageIds(), {image});
    });

    test('a FUTURE-dated finish waits, exactly as the sweep spares it', () async {
      // Clock-ahead finish whose credit write wedged, then a rollback:
      // settling now would delete the slot and burn the painting while
      // the day it could credit has not arrived yet.
      final f = await fixture(placed: size.pieceCount, slotDay: '2026-11-07');
      expect(
        await settleFinishedDailyRun(
          f.saves,
          f.slot,
          now,
          streakStore: f.streak,
        ),
        isFalse,
      );
      expect(await f.saves.exists(dailyRunSaveKey), isTrue);
      expect(await f.streak.playedImageIds(), isEmpty);
      expect(await f.streak.completedDays(), isEmpty);
    });
  });

  group('recordDailyFinish', () {
    final day = dayKey(now);

    test('credits the pinned painting and enters the history', () async {
      final streak = InMemoryDailyStreakStore();
      await streak.pinPick(day, 'walked-pick');
      expect(
        await recordDailyFinish(
          imageId: 'walked-pick',
          startedDay: day,
          now: now,
          streakStore: streak,
        ),
        isTrue,
      );
      expect(await streak.completedDays(), {day});
      expect(await streak.playedImageIds(), {'walked-pick'});
    });

    test("refuses a painting that is not the day's pin", () async {
      final streak = InMemoryDailyStreakStore();
      await streak.pinPick(day, 'walked-pick');
      expect(
        await recordDailyFinish(
          imageId: 'some-other-painting',
          startedDay: day,
          now: now,
          streakStore: streak,
        ),
        isTrue, // nothing was due — refusing is not a failed write
      );
      expect(await streak.completedDays(), isEmpty);
      // Even a refused finish is played: the pick must never serve it.
      expect(await streak.playedImageIds(), {'some-other-painting'});
    });

    test('reports a failed credit write for the retry', () async {
      final streak = _FailingStreakWriteStore();
      await streak.pinPick(day, 'walked-pick');
      expect(
        await recordDailyFinish(
          imageId: 'walked-pick',
          startedDay: day,
          now: now,
          streakStore: streak,
        ),
        isFalse,
      );
    });
  });

  group('resolveDailyPuzzle', () {
    test('serves the seeded pick when nothing is excluded, and pins it', () async {
      final streak = InMemoryDailyStreakStore();
      final pick = await resolveDailyPuzzle(now, streakStore: streak);
      expect(pick.id, pickFor(dayKey(now)));
      expect(await streak.pinnedPicks(), {dayKey(now): pick.id});
    });

    test('walks past finished, in-progress and already-won paintings', () async {
      final streak = InMemoryDailyStreakStore();
      final seeded = dailyPuzzleFor(now);
      await streak.markImagePlayed(seeded.id);
      final next = dailyPuzzleFor(now, excludedIds: {seeded.id});
      final pick = await resolveDailyPuzzle(
        now,
        streakStore: streak,
        finishedIds: {next.id},
      );
      expect(pick.id, isNot(seeded.id));
      expect(pick.id, isNot(next.id));
    });

    test('an existing pin wins over grown exclusions', () async {
      // Mid-day stability: the card must not change after the player's
      // morning exclusions grow (e.g. they finish a gallery painting).
      final streak = InMemoryDailyStreakStore();
      final first = await resolveDailyPuzzle(now, streakStore: streak);
      final again = await resolveDailyPuzzle(
        now,
        streakStore: streak,
        finishedIds: {first.id},
      );
      expect(again.id, first.id);
    });

    test('a pin for a painting no longer in the catalog re-resolves', () async {
      final streak = InMemoryDailyStreakStore();
      await streak.pinPick(dayKey(now), 'removed-by-an-update');
      final pick = await resolveDailyPuzzle(now, streakStore: streak);
      expect(pick.id, isNot('removed-by-an-update'));
      expect((await streak.pinnedPicks())[dayKey(now)], pick.id);
    });

    test("yesterday's pin survives today's (credit-window prune)", () async {
      final streak = InMemoryDailyStreakStore();
      await streak.pinPick('2026-11-05', 'yesterdays-painting');
      await resolveDailyPuzzle(now, streakStore: streak);
      final picks = await streak.pinnedPicks();
      expect(picks['2026-11-05'], 'yesterdays-painting');
      expect(picks.length, 2);
    });

    test("an un-pinned ACTIVE run is re-pinned and served, never walked past", () async {
      // The lost-pin rescue: today's challenge run exists but its pin
      // write failed, and a library run of the SAME painting marks it
      // in-progress. The run is the day's pick by construction.
      final streak = InMemoryDailyStreakStore();
      final active = dailyPuzzleFor(now, excludedIds: {dailyPuzzleFor(now).id});
      final pick = await resolveDailyPuzzle(
        now,
        streakStore: streak,
        inProgressIds: {active.id},
        activeRunImageId: active.id,
      );
      expect(pick.id, active.id);
      expect((await streak.pinnedPicks())[dayKey(now)], active.id);
    });

    test(
      'a fully-touched catalog repeats a finished painting, never a '
      'half-done one',
      () async {
        // The exhaustion policy (owner ruling): once everything is
        // touched, a finished/won repeat is still a playable challenge;
        // an in-progress painting would read as resuming a run it is not.
        final streak = InMemoryDailyStreakStore();
        final allIds = {for (final image in puzzleCatalog) image.id};
        final seeded = dailyPuzzleFor(now).id;
        final pick = await resolveDailyPuzzle(
          now,
          streakStore: streak,
          // The seeded pick itself is only half-done; everything else is
          // finished.
          finishedIds: allIds.difference({seeded}),
          inProgressIds: {seeded},
        );
        expect(pick.id, isNot(seeded));
        expect(allIds, contains(pick.id));
      },
    );
  });
}

/// Streak store whose day write always fails — the settle-retry case.
class _FailingStreakWriteStore extends InMemoryDailyStreakStore {
  @override
  Future<bool> markCompleted(String dayKey) async => false;
}
