import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/daily_puzzle.dart';
import 'package:jigsaw_puzzle/jigsaw_game.dart';

import 'test_helpers.dart';

/// Covers the Begin flow's second-chance pin write. Lives in its own file:
/// it drives storage failures through [MockSharedPreferences], which
/// `SharedPreferences.setMockInitialValues` (used by the sibling card
/// tests) silently bypasses by swapping the platform store.
void main() {
  DateTime fixedNow() => DateTime(2026, 11, 6, 14);
  final daily = dailyPuzzleFor(fixedNow());

  testWidgets('Begin re-pins the day when the resolve-time write failed', (
    tester,
  ) async {
    // The pin is best-effort at resolve time; it is what keeps the day's
    // pick — and so this run's Continue — stable across refreshes. Without
    // it the resolver must lean on its active-run rescue, so Begin writes
    // it a second time.
    final prefs = MockSharedPreferences()..install();
    prefs.onWrite = (key) => key != 'flutter.daily.pick';
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();
    expect(prefs.storage.containsKey('flutter.daily.pick'), isFalse);

    // Storage recovers before the player commits.
    prefs.onWrite = null;
    await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsIdentifier('puzzle-start'));
    late JigsawGame game;
    await tester.runAsync(() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      game = currentGame(tester);
      await game.loaded;
    });
    await tester.pump();

    expect(game.placedCount.value, 0);
    expect(prefs.storage['flutter.daily.pick'], contains(daily.id));
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
