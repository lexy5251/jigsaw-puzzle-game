// The one-time celebration rules: what plays when, and how storage
// failures degrade (replays, never lost progress).

import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/story_celebration.dart';

void main() {
  group('revealToPlay', () {
    test('a fresh reader gets no fanfare — there is nothing to arrive', () {
      expect(
        revealToPlay(const StoryCelebrations(), finished: 0, total: 8),
        StoryReveal.none,
      );
    });

    test('an unseen unlock plays once, then goes quiet', () {
      const beforeSeen = StoryCelebrations(arrivals: 1);
      expect(
        revealToPlay(beforeSeen, finished: 1, total: 8),
        StoryReveal.unlock,
      );
      final afterSeen = beforeSeen.copyWith(arrivals: 2);
      expect(revealToPlay(afterSeen, finished: 1, total: 8), StoryReveal.none);
    });

    test('several scenes finished in one game session celebrate once', () {
      // Chained next-puzzle runs can finish scenes 2 AND 3 before the tab
      // is looked at again — one arrival for the furthest stop.
      const seen = StoryCelebrations(arrivals: 2);
      expect(revealToPlay(seen, finished: 3, total: 8), StoryReveal.unlock);
      expect(
        revealToPlay(seen.copyWith(arrivals: 4), finished: 3, total: 8),
        StoryReveal.none,
      );
    });

    test('the finale plays once when every scene is read', () {
      const seen = StoryCelebrations(arrivals: 8);
      expect(revealToPlay(seen, finished: 8, total: 8), StoryReveal.finale);
      expect(
        revealToPlay(seen.copyWith(finaleShown: true), finished: 8, total: 8),
        StoryReveal.none,
      );
    });
  });

  group('StoryCelebrations json', () {
    test('round-trips', () {
      const value = StoryCelebrations(arrivals: 5, finaleShown: true);
      expect(
        StoryCelebrations.fromJson('{"arrivals":5,"finaleShown":true}'),
        value,
      );
    });

    test('a record from before the parcel was retired still reads', () {
      // Older installs persisted an "opened" parcel counter; it must be
      // ignored, not rejected.
      expect(
        StoryCelebrations.fromJson(
          '{"arrivals":5,"opened":4,'
          '"finaleShown":true}',
        ),
        const StoryCelebrations(arrivals: 5, finaleShown: true),
      );
    });

    test('missing or malformed data reads as nothing celebrated', () {
      expect(StoryCelebrations.fromJson(null), const StoryCelebrations());
      expect(StoryCelebrations.fromJson('not json'), const StoryCelebrations());
      expect(StoryCelebrations.fromJson('[]'), const StoryCelebrations());
      expect(
        StoryCelebrations.fromJson('{"arrivals":"x","finaleShown":3}'),
        const StoryCelebrations(),
      );
    });
  });

  test('the in-memory store round-trips for suites', () async {
    final store = InMemoryStoryCelebrationStore();
    expect(await store.read(), const StoryCelebrations());
    const value = StoryCelebrations(arrivals: 3);
    await store.write(value);
    expect(await store.read(), value);
  });
}
