import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/completion_card.dart';
import 'package:jigsaw_puzzle/daily_puzzle.dart';
import 'package:jigsaw_puzzle/daily_streak.dart';
import 'package:jigsaw_puzzle/game_screen.dart';
import 'package:jigsaw_puzzle/jigsaw_game.dart';
import 'package:jigsaw_puzzle/puzzle_catalog.dart';
import 'package:jigsaw_puzzle/puzzle_launcher.dart';
import 'package:jigsaw_puzzle/puzzle_save.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

/// Covers the select → size picker → game screen navigation flow.
void main() {
  test('every catalog size keeps columns == rows so pieces stay square', () {
    // Catalog images are square (the 2026-11 1:1 regeneration); any other
    // grid ratio stretches the pieces (the 2026-11-05 phone-test finding).
    for (final size in puzzleSizes) {
      expect(size.columns, size.rows, reason: '${size.columns}x${size.rows}');
    }
  });

  test('the sheet opens on a resumable run, else the smallest unfinished', () {
    Set<PuzzleSize> at(List<int> indexes) => {
      for (final i in indexes) puzzleSizes[i],
    };
    // Fresh puzzle: the smallest size.
    expect(
      initialSheetSize(inProgress: at([]), completed: at([])),
      puzzleSizes[0],
    );
    // A saved run wins, even when smaller sizes are untouched.
    expect(
      initialSheetSize(inProgress: at([2]), completed: at([0])),
      puzzleSizes[2],
    );
    // No run: the first size not finished yet.
    expect(
      initialSheetSize(inProgress: at([]), completed: at([0, 1])),
      puzzleSizes[2],
    );
    // Everything finished: back to the smallest.
    expect(
      initialSheetSize(inProgress: at([]), completed: at([0, 1, 2, 3])),
      puzzleSizes[0],
    );
  });

  setUp(() {
    // Backs shared_preferences with an in-memory map; without it the real
    // plugin is missing in tests and storage lookups never complete.
    SharedPreferences.setMockInitialValues({});
  });

  for (final dailyMatchesCatalog in [false, true]) {
    testWidgets('catalog selection and completion use the fixed date when the daily image '
        '${dailyMatchesCatalog ? 'matches' : 'differs'}', (tester) async {
      // Pinned to the current 80-image catalog: an Alpine day vs not.
      final now = dailyMatchesCatalog
          ? DateTime(2027, 2, 21, 14)
          : DateTime(2026, 11, 2, 14);
      // Pin both cases so the duplicate-title regression is always exercised.
      expect(
        dailyPuzzleFor(now).title == 'Alpine Lake Morning',
        dailyMatchesCatalog,
      );
      await pumpSelectScreen(tester, clock: () => now);

      // Filter to Landscapes through its chip (layout B: the chips narrow
      // the home grid in place — no pushed category page anymore).
      final landscapesChip = find.text('Landscapes');
      await scrollSelectScreenTo(tester, landscapesChip);
      await tester.tap(landscapesChip);
      await tester.pumpAndSettle();

      // Cards carry no visible title; the semantics identifier is the hook.
      final firstImage = catalogPuzzleCard('alpine-lakes-panorama');
      // The tile may start below the fold. Bring it fully on-screen before
      // tapping, even if it has already been built by the grid.
      await scrollSelectScreenTo(tester, firstImage);
      await tester.tap(firstImage);
      await tester.pumpAndSettle();

      // All four size chips, plus the launch button on the fresh default
      // (smallest size pre-selected).
      for (final size in puzzleSizes) {
        expect(
          find.bySemanticsIdentifier(
            'puzzle-size-alpine-lakes-panorama-${size.columns}x${size.rows}',
          ),
          findsOneWidget,
        );
      }
      expect(find.text('Start · 25 pieces'), findsOneWidget);

      await tester.tap(find.bySemanticsIdentifier('puzzle-start'));
      // runAsync lets the real photo load + decode finish while the sheet-close
      // and route animations play. pumpAndSettle would hang here: Flame's game
      // loop keeps scheduling frames forever once the GameWidget mounts.
      late JigsawGame game;
      await tester.runAsync(() async {
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 60));
        }
        game = currentGame(tester);
        await game.loaded;
      });
      await tester.pump();

      expect(find.byType(GameScreen), findsOneWidget);
      expect(find.text('Test Photo · 25 pieces'), findsNothing);

      // Simulate Flame's completion notification after navigating from the
      // catalog. A GRID launch is plain library play: even on a day when
      // this painting IS the challenge, it credits no streak day — only
      // the daily card's own slot run does (owner ruling, 2026-12-02).
      expect(await game.onCompleted!(), isTrue);
      await tester.pump(GameScreen.completionRevealDelay);
      await tester.pump(CompletionCard.fadeDuration);
      // Extra frame: the fade tween must land on 1 before the card's
      // buttons accept taps (its IgnorePointer guards the fade).
      await tester.pump();
      expect(
        await const SharedPreferencesDailyStreakStore().completedDays(),
        isEmpty,
      );

      // The completion card covers the app bar, so the exit is its own
      // "Back to gallery" button, not the page-back arrow. The card's
      // piece-waiting line can push it below the fold of the card scroll.
      await tester.ensureVisible(find.text('Back to gallery'));
      await tester.tap(find.text('Back to gallery'));
      await tester.pumpAndSettle();

      expect(find.byType(GameScreen), findsNothing);
      expect(firstImage, findsOneWidget);
    });
  }

  testWidgets(
    'catalog size list scrolls in a short window on an Alpine daily',
    (tester) async {
      tester.view.physicalSize = const Size(800, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // An Alpine daily under the current 80-image catalog.
      final now = DateTime(2027, 2, 21, 14);
      expect(dailyPuzzleFor(now).title, 'Alpine Lake Morning');
      await pumpSelectScreen(tester, clock: () => now);

      final landscapesChip = find.text('Landscapes');
      await scrollSelectScreenTo(tester, landscapesChip);
      await tester.tap(landscapesChip);
      await tester.pumpAndSettle();

      final catalogImage = catalogPuzzleCard('alpine-lakes-panorama');
      await scrollSelectScreenTo(tester, catalogImage);
      await tester.tap(catalogImage);
      await tester.pumpAndSettle();

      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      expect(
        find.descendant(of: sheet, matching: find.text('Alpine Lake Morning')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // The launch button is pinned below the list, so it stays tappable
      // in a short window while the size rows scroll to fit.
      final startButton = find.descendant(
        of: sheet,
        matching: find.bySemanticsIdentifier('puzzle-start'),
      );
      expect(startButton.hitTestable(), findsOneWidget);

      // The last size starts below the list's fold and scrolls into reach.
      final lastOption = find.descendant(
        of: sheet,
        matching: find.bySemanticsIdentifier(
          'puzzle-size-alpine-lakes-panorama-15x15',
        ),
      );
      expect(lastOption.hitTestable(), findsNothing);
      await tester.scrollUntilVisible(
        lastOption,
        80,
        scrollable: find.descendant(
          of: sheet,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(lastOption.hitTestable(), findsOneWidget);
    },
  );

  testWidgets('the pre-selected saved size is revealed in a short window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final now = DateTime(2027, 2, 21, 14);
    // A save on the last size — the row deepest below the list's fold.
    final saved = puzzleSizes.last;
    SharedPreferences.setMockInitialValues({
      puzzleSaveKey(
        imageId: 'alpine-lakes-panorama',
        columns: saved.columns,
        rows: saved.rows,
      ): fullTraySave(
        saved.pieceCount,
        startedDay: '2027-02-21',
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: () => now);

    final landscapesChip = find.text('Landscapes');
    await scrollSelectScreenTo(tester, landscapesChip);
    await tester.tap(landscapesChip);
    await tester.pumpAndSettle();

    final catalogImage = catalogPuzzleCard('alpine-lakes-panorama');
    await scrollSelectScreenTo(tester, catalogImage);
    await tester.tap(catalogImage);
    await tester.pumpAndSettle();

    // The sheet must open with the resumable row scrolled into view —
    // not hidden below the fold while the button already names it.
    expect(find.text('Resume · ${saved.pieceCount} pieces'), findsOneWidget);
    final savedRow = find.bySemanticsIdentifier(
      'puzzle-size-alpine-lakes-panorama-'
      '${saved.columns}x${saved.rows}',
    );
    expect(savedRow.hitTestable(), findsOneWidget);
  });
}
