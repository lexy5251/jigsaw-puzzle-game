import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/daily_streak.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

void main() {
  const store = SharedPreferencesDailyStreakStore();
  const prefsKey = 'flutter.daily.days';
  late MockSharedPreferences prefs;

  setUp(() {
    prefs = MockSharedPreferences()..install();
  });

  test('stores days and reads them back after a cold start', () async {
    expect(await store.markCompleted('2026-11-01'), isTrue);
    expect(await store.markCompleted('2026-11-02'), isTrue);
    SharedPreferences.resetStatic();
    expect(await store.completedDays(), {'2026-11-01', '2026-11-02'});
  });

  test('marking the same day twice is a successful no-op', () async {
    expect(await store.markCompleted('2026-11-02'), isTrue);
    final writesAfterFirst = prefs.writes;
    expect(await store.markCompleted('2026-11-02'), isTrue);
    expect(prefs.writes, writesAfterFirst);
    expect(await store.completedDays(), {'2026-11-02'});
  });

  test('malformed stored data reads as no days', () async {
    prefs.storage[prefsKey] = 'not json';
    expect(await store.completedDays(), isEmpty);
    SharedPreferences.resetStatic();
    prefs.storage[prefsKey] = '{"not": "a list"}';
    expect(await store.completedDays(), isEmpty);
  });

  test('non-string list entries are ignored', () async {
    prefs.storage[prefsKey] = '[1, "2026-11-02", null]';
    expect(await store.completedDays(), {'2026-11-02'});
  });

  test('reports failure when the write is rejected', () async {
    prefs.onWrite = (_) => false;
    expect(await store.markCompleted('2026-11-02'), isFalse);
  });

  test('reports failure when the write throws', () async {
    prefs.onWrite = (_) => throw PlatformException(code: 'write_failed');
    expect(await store.markCompleted('2026-11-02'), isFalse);
  });

  test('a write merges days stored outside this cache', () async {
    expect(await store.markCompleted('2026-11-01'), isTrue);
    // Another cache over the same storage (a second tab on web) persisted
    // a day this runtime has not seen; the write must not clobber it.
    prefs.storage[prefsKey] = '["2026-11-01", "2026-11-02"]';

    expect(await store.markCompleted('2026-11-03'), isTrue);
    expect(await store.completedDays(), {
      '2026-11-01',
      '2026-11-02',
      '2026-11-03',
    });
  });

  test(
    'a wrong-typed stored value is not destroyed by a failed read',
    () async {
      prefs.storage[prefsKey] = 12345; // getString throws before any write.

      expect(await store.markCompleted('2026-11-02'), isFalse);
      expect(prefs.storage[prefsKey], 12345);
    },
  );

  test('a failed write leaves no ghost day in the live cache', () async {
    await store.completedDays(); // Warm the preferences singleton first.
    prefs.onWrite = (_) => false;
    // Reads fail too: the repair must not depend on re-reading storage.
    prefs.readError = PlatformException(code: 'read_failed');

    expect(await store.markCompleted('2026-11-02'), isFalse);
    expect(await store.completedDays(), isEmpty);
  });

  test('reads as empty when storage is unavailable', () async {
    prefs.readError = PlatformException(code: 'read_failed');
    expect(await store.completedDays(), isEmpty);
  });

  group('played images', () {
    const playedKey = 'flutter.daily.playedImages';

    test('stores paintings and reads them back after a cold start', () async {
      expect(await store.markImagePlayed('lake'), isTrue);
      expect(await store.markImagePlayed('cabin'), isTrue);
      SharedPreferences.resetStatic();
      expect(await store.playedImageIds(), {'lake', 'cabin'});
    });

    test('marking the same painting twice is a no-op', () async {
      expect(await store.markImagePlayed('lake'), isTrue);
      final writesAfterFirst = prefs.writes;
      expect(await store.markImagePlayed('lake'), isTrue);
      expect(prefs.writes, writesAfterFirst);
    });

    test('malformed stored data reads as no paintings', () async {
      prefs.storage[playedKey] = 'not json';
      expect(await store.playedImageIds(), isEmpty);
    });

    test('reports failure when the write is rejected', () async {
      prefs.onWrite = (_) => false;
      expect(await store.markImagePlayed('lake'), isFalse);
    });
  });

  group('pinned picks', () {
    const pickKey = 'flutter.daily.pick';

    test('pins survive a cold start', () async {
      expect(await store.pinPick('2026-11-06', 'lake'), isTrue);
      SharedPreferences.resetStatic();
      expect(await store.pinnedPicks(), {'2026-11-06': 'lake'});
    });

    test('pinning prunes everything older than the day before', () async {
      await store.pinPick('2026-11-04', 'old');
      await store.pinPick('2026-11-05', 'yesterday');
      await store.pinPick('2026-11-06', 'today');
      // 11-05 stays (the credit grace window); 11-04 is gone.
      expect(await store.pinnedPicks(), {
        '2026-11-05': 'yesterday',
        '2026-11-06': 'today',
      });
    });

    test('malformed or wrong-shaped stored data reads as no pins', () async {
      prefs.storage[pickKey] = 'not json';
      expect(await store.pinnedPicks(), isEmpty);
      SharedPreferences.resetStatic();
      prefs.storage[pickKey] = '["a", "list"]';
      expect(await store.pinnedPicks(), isEmpty);
      SharedPreferences.resetStatic();
      // Non-string values are dropped entry-by-entry, not whole-map.
      prefs.storage[pickKey] = '{"2026-11-06": 7, "2026-11-05": "kept"}';
      expect(await store.pinnedPicks(), {'2026-11-05': 'kept'});
    });

    test('reports failure when the write is rejected', () async {
      prefs.onWrite = (_) => false;
      expect(await store.pinPick('2026-11-06', 'lake'), isFalse);
    });
  });

  test('the in-memory fake matches the contract', () async {
    final fake = InMemoryDailyStreakStore();
    expect(await fake.completedDays(), isEmpty);
    expect(await fake.markCompleted('2026-11-02'), isTrue);
    expect(await fake.markCompleted('2026-11-02'), isTrue);
    expect(await fake.completedDays(), {'2026-11-02'});
    expect(await fake.markImagePlayed('lake'), isTrue);
    expect(await fake.playedImageIds(), {'lake'});
    await fake.pinPick('2026-11-04', 'old');
    await fake.pinPick('2026-11-05', 'yesterday');
    await fake.pinPick('2026-11-06', 'today');
    // Same prune rule as the real store.
    expect(await fake.pinnedPicks(), {
      '2026-11-05': 'yesterday',
      '2026-11-06': 'today',
    });
  });
}
