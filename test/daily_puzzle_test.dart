import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/daily_puzzle.dart';
import 'package:jigsaw_puzzle/puzzle_catalog.dart';

void main() {
  const testCatalog = [
    PuzzleImage(id: 'a', title: 'A', categoryId: 't', fileName: 'a.jpg'),
    PuzzleImage(id: 'b', title: 'B', categoryId: 't', fileName: 'b.jpg'),
    PuzzleImage(id: 'c', title: 'C', categoryId: 't', fileName: 'c.jpg'),
    PuzzleImage(id: 'd', title: 'D', categoryId: 't', fileName: 'd.jpg'),
    PuzzleImage(id: 'e', title: 'E', categoryId: 't', fileName: 'e.jpg'),
  ];

  group('dayKey', () {
    test('zero-pads month and day', () {
      expect(dayKey(DateTime(2026, 1, 5)), '2026-01-05');
      expect(dayKey(DateTime(2026, 11, 2)), '2026-11-02');
    });

    test('ignores the time of day', () {
      expect(dayKey(DateTime(2026, 11, 2, 23, 59)), '2026-11-02');
    });
  });

  group('utcMidnight', () {
    test('drops the time of day and pins UTC', () {
      final midnight = utcMidnight(DateTime(2026, 11, 2, 23, 59));
      expect(midnight, DateTime.utc(2026, 11, 2));
      expect(midnight.isUtc, isTrue);
    });
  });

  group('dailyPuzzleFor', () {
    test('is pinned to the date, not the time of day', () {
      final morning = dailyPuzzleFor(
        DateTime(2026, 11, 2, 0, 1),
        catalog: testCatalog,
      );
      final night = dailyPuzzleFor(
        DateTime(2026, 11, 2, 23, 59),
        catalog: testCatalog,
      );
      expect(morning.id, night.id);
    });

    test('matches the pinned picks', () {
      // Golden values: changing the seed string or hash would switch every
      // player's daily puzzle mid-day.
      expect(
        dailyPuzzleFor(DateTime(2026, 11, 2), catalog: testCatalog).id,
        'd',
      );
      expect(
        dailyPuzzleFor(DateTime(2026, 11, 3), catalog: testCatalog).id,
        'c',
      );
      expect(
        dailyPuzzleFor(DateTime(2026, 12, 25), catalog: testCatalog).id,
        'a',
      );
    });

    test('varies across days', () {
      final ids = <String>{
        for (var i = 0; i < 30; i++)
          dailyPuzzleFor(DateTime(2026, 11, 1 + i), catalog: testCatalog).id,
      };
      expect(ids.length, greaterThan(1));
    });

    test('uses the real catalog by default', () {
      final pick = dailyPuzzleFor(DateTime(2026, 11, 2));
      expect(puzzleCatalog.map((image) => image.id), contains(pick.id));
    });

    test('walks forward past excluded paintings', () {
      // 11-02's seeded pick is 'd'; excluding it serves the next fresh
      // candidate in ring order.
      expect(
        dailyPuzzleFor(
          DateTime(2026, 11, 2),
          catalog: testCatalog,
          excludedIds: {'d'},
        ).id,
        'e',
      );
      // The walk wraps past the end of the catalog.
      expect(
        dailyPuzzleFor(
          DateTime(2026, 11, 2),
          catalog: testCatalog,
          excludedIds: {'d', 'e'},
        ).id,
        'a',
      );
    });

    test('a fully-excluded catalog falls back to the seeded pick', () {
      expect(
        dailyPuzzleFor(
          DateTime(2026, 11, 2),
          catalog: testCatalog,
          excludedIds: {'a', 'b', 'c', 'd', 'e'},
        ).id,
        'd',
      );
    });
  });

  group('dailyRunCreditDay', () {
    // Pinned picks for testCatalog: 11-02 → 'd', 11-03 → 'c', 11-04 → 'c'
    // (same image two days running, a real 1-in-catalog case).

    test('credits the day the challenge run began', () {
      expect(
        dailyRunCreditDay(
          'd',
          '2026-11-02',
          DateTime(2026, 11, 2, 15),
          catalog: testCatalog,
        ),
        '2026-11-02',
      );
    });

    test('a run finished the day after it began keeps its own pot', () {
      // Started 11-02 at 23:50 and finished 00:05 on 11-03 — live across
      // midnight, or reopened and finished next morning. Same inputs.
      expect(
        dailyRunCreditDay(
          'd',
          '2026-11-02',
          DateTime(2026, 11, 3, 0, 5),
          catalog: testCatalog,
        ),
        '2026-11-02',
      );
    });

    test("credits nothing for an image that was not its day's daily", () {
      // The stale-card launch: yesterday's painting stamped with today's
      // day must not bloom a day whose actual challenge was different.
      expect(
        dailyRunCreditDay(
          'b',
          '2026-11-02',
          DateTime(2026, 11, 2, 15),
          catalog: testCatalog,
        ),
        isNull,
      );
    });

    test('same daily two days running: each run credits its own day', () {
      expect(
        dailyRunCreditDay(
          'c',
          '2026-11-03',
          DateTime(2026, 11, 4, 9),
          catalog: testCatalog,
        ),
        '2026-11-03',
      );
      expect(
        dailyRunCreditDay(
          'c',
          '2026-11-04',
          DateTime(2026, 11, 4, 9),
          catalog: testCatalog,
        ),
        '2026-11-04',
      );
    });

    test('credits nothing when finished more than a day late', () {
      expect(
        dailyRunCreditDay(
          'd',
          '2026-11-02',
          DateTime(2026, 11, 4, 15),
          catalog: testCatalog,
        ),
        isNull,
      );
    });

    test('a save without a stamp (pre-upgrade) credits nothing', () {
      expect(
        dailyRunCreditDay(
          'd',
          null,
          DateTime(2026, 11, 2, 15),
          catalog: testCatalog,
        ),
        isNull,
      );
    });

    test('a malformed or normalizable stamp credits nothing', () {
      // DateTime.tryParse would roll '2026-11-31' over to December 1; the
      // round-trip check must reject it rather than credit a ghost day.
      for (final bad in ['garbage', '2026-11-31', '20261102']) {
        expect(
          dailyRunCreditDay(
            'd',
            bad,
            DateTime(2026, 11, 2, 15),
            catalog: testCatalog,
          ),
          isNull,
          reason: 'startedDay "$bad" must not credit',
        );
      }
    });

    test('a clock that ran backwards credits nothing', () {
      expect(
        dailyRunCreditDay(
          'd',
          '2026-11-02',
          DateTime(2026, 11, 1, 23),
          catalog: testCatalog,
        ),
        isNull,
      );
    });

    test("replaying yesterday's image today repairs nothing", () {
      // Missed-day repair attempt: 11-02's painting 'd' begun FRESH on
      // 11-03 (today's stamp, yesterday's image) must not bloom either
      // day's pot.
      expect(
        dailyRunCreditDay(
          'd',
          '2026-11-03',
          DateTime(2026, 11, 3, 15),
          catalog: testCatalog,
        ),
        isNull,
      );
    });

    test('a pinned pick outranks the seeded fallback', () {
      // The never-redo walk pinned 'b' for 11-02 (the seeded 'd' was
      // touched): the pinned painting credits...
      expect(
        dailyRunCreditDay(
          'b',
          '2026-11-02',
          DateTime(2026, 11, 2, 15),
          catalog: testCatalog,
          pinnedPicks: const {'2026-11-02': 'b'},
        ),
        '2026-11-02',
      );
      // ...and the raw seeded painting no longer does: the pin IS the
      // day's challenge.
      expect(
        dailyRunCreditDay(
          'd',
          '2026-11-02',
          DateTime(2026, 11, 2, 15),
          catalog: testCatalog,
          pinnedPicks: const {'2026-11-02': 'b'},
        ),
        isNull,
      );
    });

    test('a day without a pin falls back to the seeded pick', () {
      // Pre-pinning saves: the map may hold other days without covering
      // the run's own.
      expect(
        dailyRunCreditDay(
          'd',
          '2026-11-02',
          DateTime(2026, 11, 2, 15),
          catalog: testCatalog,
          pinnedPicks: const {'2026-11-03': 'b'},
        ),
        '2026-11-02',
      );
    });
  });

  group('isValidDayKey', () {
    test('accepts canonical real days and rejects everything else', () {
      expect(isValidDayKey('2026-11-02'), isTrue);
      for (final bad in ['garbage', '2026-11-31', '20261102', '2026-1-5']) {
        expect(isValidDayKey(bad), isFalse, reason: bad);
      }
    });
  });

  group('currentStreak', () {
    final today = DateTime(2026, 11, 2, 15, 30);

    test('is zero with no completed days', () {
      expect(currentStreak({}, today), 0);
    });

    test('counts a run ending today', () {
      final days = {'2026-11-02', '2026-11-01', '2026-10-31'};
      expect(currentStreak(days, today), 3);
    });

    test('stays alive while today is not played yet', () {
      final days = {'2026-11-01', '2026-10-31'};
      expect(currentStreak(days, today), 2);
    });

    test('breaks after a fully missed day', () {
      final days = {'2026-10-31', '2026-10-30'};
      expect(currentStreak(days, today), 0);
    });

    test('ignores runs on the far side of a gap', () {
      final days = {'2026-11-02', '2026-10-30', '2026-10-29'};
      expect(currentStreak(days, today), 1);
    });

    test('crosses month and year boundaries', () {
      final days = {'2026-01-01', '2025-12-31'};
      expect(currentStreak(days, DateTime(2026, 1, 1)), 2);
    });
  });
}
