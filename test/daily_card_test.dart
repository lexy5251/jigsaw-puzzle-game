import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/bonus_track.dart';
import 'package:jigsaw_puzzle/daily_puzzle.dart';
import 'package:jigsaw_puzzle/daily_puzzle_card.dart';
import 'package:jigsaw_puzzle/daily_run.dart';
import 'package:jigsaw_puzzle/jigsaw_game.dart';
import 'package:jigsaw_puzzle/puzzle_catalog.dart';
import 'package:jigsaw_puzzle/puzzle_completion.dart';
import 'package:jigsaw_puzzle/puzzle_save.dart';
import 'package:jigsaw_puzzle/riso_markers.dart';
import 'package:jigsaw_puzzle/studio_surfaces.dart';
import 'package:jigsaw_puzzle/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

/// Covers the "Today's painting" card on the selection screen.
void main() {
  // A fixed mid-day moment makes the daily pick and streak deterministic.
  DateTime fixedNow() => DateTime(2026, 11, 6, 14);
  final daily = dailyPuzzleFor(fixedNow());

  // Scoped to the streak strip: a done day's piece is the tomato-filled
  // family piece (the pots retired with the riso chrome).
  Finder clickedPieces() => find.descendant(
    of: find.byType(DailyStreakRow),
    matching: find.byWidgetPredicate(
      (widget) => widget is FamilyPiece && widget.fill == StudioColors.tomato,
    ),
  );

  // Which painting the card shows, now that the visible title is gone:
  // probe the framed thumbnail's asset.
  Finder cardShows(PuzzleImage image) => find.descendant(
    of: find.byType(DailyPuzzleCard),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is FramedThumbnail && widget.assetPath == image.assetPath,
    ),
  );

  // The card's done marker: the catalog's own done sticker (owner ruling,
  // 11-26 — the plant-era cactus retired). Tests probe the done state here.
  Finder doneMarker() => find.descendant(
    of: find.byType(DailyPuzzleCard),
    matching: find.byType(DonePieceSticker),
  );

  testWidgets('shows a live streak that today has not broken yet', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'daily.days': '["2026-11-04", "2026-11-05"]',
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.text("TODAY'S CHALLENGE"), findsOneWidget);
    // The card shows no visible title (owner's v23 "three info" ruling);
    // the photo speaks and the name lives in semantics.
    expect(
      find.descendant(
        of: find.byType(DailyPuzzleCard),
        matching: find.text(daily.title),
      ),
      findsNothing,
    );
    // No visible status text in any state — the Begin button IS the
    // not-started state (owner ruling, 11-26).
    expect(find.text('Not started'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
    expect(find.text('Finish this puzzle to fill Friday.'), findsOneWidget);
    // Journey still locked (no finishes seeded): the line is the bold
    // streak alone — no bonus-piece talk before the player has seen the
    // board (owner ruling, 11-26).
    expect(find.text('2-day streak'), findsOneWidget);
    expect(find.textContaining('bonus piece'), findsNothing);
    // Two clicked-in pieces on the strip.
    expect(clickedPieces(), findsNWidgets(2));
  });

  testWidgets('the streak strip reads day states to screen readers', (
    tester,
  ) async {
    // 2026-11-06 is a Friday; Wednesday and Thursday are done. The strip
    // sits outside the tap target now, so each day announces itself.
    final semantics = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({
      'daily.days': '["2026-11-04", "2026-11-05"]',
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('Monday: not done'), findsOneWidget);
    expect(find.bySemanticsLabel('Wednesday: done'), findsOneWidget);
    expect(find.bySemanticsLabel('Thursday: done'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Friday: today, not done yet'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Saturday: upcoming'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('the bonus-piece hook appears once the journey is open', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'daily.days': '["2026-11-04", "2026-11-05"]',
      // Five first finishes anywhere in the catalog open the journey —
      // only then may the line name the reward it feeds.
      for (var i = 0; i < journeyUnlockFinishes; i++)
        puzzleCompletionKey(
          imageId: 'seed-$i',
          columns: 5,
          rows: 5,
        ): completionOn(DateTime(2026, 11, 1))
            .toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.text('2-day streak · 1 day to a bonus piece'), findsOneWidget);
  });

  testWidgets('the hook retires once every gift is earned', (tester) async {
    SharedPreferences.setMockInitialValues({
      'daily.days': '["2026-11-04", "2026-11-05"]',
      // Enough first finishes to fill every gift board: further pieces
      // fund nothing, so a countdown would lie.
      for (var i = 0; i < bonusPuzzleCatalog.length * bonusBoardPieces; i++)
        puzzleCompletionKey(
          imageId: 'seed-$i',
          columns: 5,
          rows: 5,
        ): completionOn(DateTime(2026, 11, 1))
            .toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.text('2-day streak'), findsOneWidget);
    expect(find.textContaining('bonus piece'), findsNothing);
  });

  testWidgets('starts gently with no streak at all', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(
      find.text('One challenge a day builds your streak.'),
      findsOneWidget,
    );
    expect(find.textContaining('bonus piece'), findsNothing);
    expect(clickedPieces(), findsNothing);
  });

  testWidgets('shows the done state after finishing today', (tester) async {
    SharedPreferences.setMockInitialValues({'daily.days': '["2026-11-06"]'});
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.text('1-day streak'), findsOneWidget);
    // The done marker is the done sticker plus the rule line's promise
    // fulfilled in words (owner feedback 11-26: a mark alone read unclear)
    // — never the old stock Material check.
    expect(doneMarker(), findsOneWidget);
    expect(find.text("Friday's piece clicked in."), findsOneWidget);
    expect(find.text('In progress'), findsNothing);
    expect(find.text('Not started'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(DailyPuzzleCard),
        matching: find.byIcon(Icons.check_circle),
      ),
      findsNothing,
    );
    // Done for the day: no action button, no rule line to follow. (Scoped:
    // other screen areas may legitimately grow FilledButtons later.)
    expect(
      find.descendant(
        of: find.byType(DailyPuzzleCard),
        matching: find.byType(FilledButton),
      ),
      findsNothing,
    );
    expect(find.text('Finish this puzzle to fill Friday.'), findsNothing);
  });

  testWidgets('the card is one screen-reader stop, not a card plus a button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    // Everything announces through the card's single merged node — the
    // status has no visible text anymore, so the merged label is the one
    // place screen readers still hear it...
    // Searched in the real semantics tree: getSemantics on a merged-away
    // child reads a stale node, not the one screen readers hear.
    final card = find.semantics
        .byLabel(RegExp("TODAY'S CHALLENGE"))
        .evaluate()
        .single;
    expect(
      card.label,
      stringContainsInOrder([
        "TODAY'S CHALLENGE",
        daily.title,
        'Not started',
        'Finish this puzzle to fill Friday.',
      ]),
    );
    // ...and the visual Begin button adds no second, redundant stop.
    expect(find.bySemanticsLabel('Begin'), findsNothing);
    semantics.dispose();
  });

  testWidgets('the card carries a stable id for the Maestro flows', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    // daily_in_progress.yaml taps the card and reads its status by this
    // id, so the id must ride on the card's ONE merged node — the one that
    // holds the status text and the tap — not on a nameless sibling.
    final node = find.semantics
        .byPredicate((node) => node.identifier == 'daily-card')
        .evaluate()
        .single;
    expect(
      node.label,
      stringContainsInOrder(["TODAY'S CHALLENGE", 'Not started']),
    );
    expect(node.flagsCollection.isButton, isTrue);

    await tester.tap(find.bySemanticsIdentifier('daily-card'));
    await tester.pumpAndSettle();
    expect(sizeSheetRow(), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('enlarged text stacks the action instead of overflowing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({});
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull); // no RenderFlex overflow
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
  });

  testWidgets('an unfinished challenge offers Continue and keeps the promise', (
    tester,
  ) async {
    // Direct card pump: Continue always resumes today's own slot run, so
    // the rule line stays true and stays shown (the slot model retired
    // the old "blooms yesterday" state).
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyPuzzleCard(
            image: daily,
            now: fixedNow(),
            completedDays: const {},
            inProgress: true,
            showBonusHook: false,
            onPlay: () {},
          ),
        ),
      ),
    );
    // The Continue button is the in-progress state; no status text.
    expect(find.text('In progress'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
    expect(find.text('Finish this puzzle to fill Friday.'), findsOneWidget);
  });

  testWidgets('a library save of the same painting still offers Begin', (
    tester,
  ) async {
    // Even a consistent library save of today's image begun TODAY is plain
    // play: the challenge lives in its own slot, so the card must not
    // claim the daily is in progress (owner ruling, 2026-12-02).
    final size = puzzleSizes.first;
    SharedPreferences.setMockInitialValues({
      seedSaveKey(daily, size): fullTraySave(
        size.pieceCount,
        startedDay: '2026-11-06',
        boardWidth: catalogImageWidth,
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Continue'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
  });

  testWidgets('the Begin button opens the size picker too', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(daily.title),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the daily sheet shows no library statuses', (tester) async {
    // The challenge is its own world: a library save AND a past completion
    // of the same painting must not surface in its sheet — every row is a
    // plain fresh Start, opening on the smallest size.
    final size = puzzleSizes.first;
    SharedPreferences.setMockInitialValues({
      seedSaveKey(daily, size): fullTraySave(
        size.pieceCount,
        startedDay: '2026-11-06',
        boardWidth: catalogImageWidth,
      ).toJsonString(),
      puzzleCompletionKey(
        imageId: daily.id,
        columns: puzzleSizes[1].columns,
        rows: puzzleSizes[1].rows,
      ): completionJson(
        DateTime(2026, 11, 1),
      ),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('In progress'),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Completed'),
      ),
      findsNothing,
    );
    expect(
      find.bySemanticsLabel('${size.pieceCount} pieces, Start'),
      findsOneWidget,
    );
  });

  testWidgets('tapping the card opens the size picker for the daily image', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    await tester.tap(find.text("TODAY'S CHALLENGE"));
    await tester.pumpAndSettle();

    expect(sizeSheetRow(), findsOneWidget);
    // The sheet repeats the daily image's title above the preview.
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(daily.title),
      ),
      findsOneWidget,
    );
  });

  testWidgets('an invalid slot save does not show daily progress', (
    tester,
  ) async {
    // A corrupt slot (here: matching no size's piece count) reads as "no
    // run" — the card offers Begin, never a Continue it cannot honor.
    SharedPreferences.setMockInitialValues({
      dailyRunSaveKey: const PuzzleSaveState(
        trayPieceIndexes: [],
        lockedPieceIndexes: [],
        loosePiecePositions: {},
        startedDay: '2026-11-06',
        boardWidth: catalogImageWidth,
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Continue'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
  });

  testWidgets("today's slot run offers Continue", (tester) async {
    final size = puzzleSizes.first;
    SharedPreferences.setMockInitialValues({
      dailyRunSaveKey: fullTraySave(
        size.pieceCount,
        startedDay: '2026-11-06',
        imageId: daily.id,
        boardWidth: catalogImageWidth,
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
    expect(find.text('Finish this puzzle to fill Friday.'), findsOneWidget);
  });

  testWidgets("a slot run of another painting offers Begin", (tester) async {
    // A catalog update reshuffled today's pick out from under the run: the
    // card must not promise a Continue the launcher would refuse.
    final size = puzzleSizes.first;
    SharedPreferences.setMockInitialValues({
      dailyRunSaveKey: fullTraySave(
        size.pieceCount,
        startedDay: '2026-11-06',
        imageId: 'some-retired-painting',
        boardWidth: catalogImageWidth,
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Continue'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
  });

  testWidgets("yesterday's slot run shows Begin but survives the sweep", (
    tester,
  ) async {
    // The day is over, so the card opens the new challenge fresh — but the
    // save itself is spared through the credit grace: a game still open
    // across midnight finishes against it and credits its own day.
    final size = puzzleSizes.first;
    SharedPreferences.setMockInitialValues({
      dailyRunSaveKey: fullTraySave(
        size.pieceCount,
        startedDay: '2026-11-05',
        imageId: dailyPuzzleFor(DateTime(2026, 11, 5)).id,
        boardWidth: catalogImageWidth,
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Continue'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(dailyRunSaveKey), isTrue);
  });

  testWidgets('a slot older than yesterday is swept on refresh', (
    tester,
  ) async {
    final size = puzzleSizes.first;
    SharedPreferences.setMockInitialValues({
      dailyRunSaveKey: fullTraySave(
        size.pieceCount,
        startedDay: '2026-11-03',
        imageId: dailyPuzzleFor(DateTime(2026, 11, 3)).id,
        boardWidth: catalogImageWidth,
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey(dailyRunSaveKey), isFalse);
  });

  testWidgets('the card walks past a painting the challenge already served', (
    tester,
  ) async {
    // The never-redo seam end to end: stored exclusions → resolver walk →
    // the card's framed photo (owner ruling, 2026-12-02).
    SharedPreferences.setMockInitialValues({
      'daily.playedImages': '["${daily.id}"]',
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    final walked = dailyPuzzleFor(fixedNow(), excludedIds: {daily.id});
    expect(cardShows(walked), findsOneWidget);
    expect(cardShows(daily), findsNothing);
    // The walked pick is pinned so the card holds steady all day.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('daily.pick'), contains(walked.id));
  });

  testWidgets(
    'a painting finished in the gallery never becomes the challenge',
    (tester) async {
      SharedPreferences.setMockInitialValues(const {});
      await const SharedPreferencesCompletionStore().markCompleted(
        puzzleCompletionKey(imageId: daily.id, columns: 5, rows: 5),
      );
      await pumpSelectScreen(tester, clock: fixedNow);
      await tester.pumpAndSettle();

      expect(
        cardShows(dailyPuzzleFor(fixedNow(), excludedIds: {daily.id})),
        findsOneWidget,
      );
      expect(cardShows(daily), findsNothing);
    },
  );

  testWidgets('Begin after an abandoned day starts fresh, never resumes', (
    tester,
  ) async {
    // The slot-resume regression: yesterday's spared run sits at the
    // sheet's default size, so a "Start" that loads whatever is in the
    // slot would silently reopen it under today's painting and credit
    // yesterday. The launcher must clear the slot the moment the player
    // commits to a fresh challenge.
    final size = puzzleSizes.first;
    SharedPreferences.setMockInitialValues({
      dailyRunSaveKey: partiallyPlacedSave(
        size.pieceCount,
        placed: 7,
        startedDay: '2026-11-05',
        imageId: dailyPuzzleFor(DateTime(2026, 11, 5)).id,
        boardWidth: catalogImageWidth,
      ).toJsonString(),
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Begin'));
    await tester.pumpAndSettle();
    await tester.tap(sizeSheetRow());
    late JigsawGame game;
    await tester.runAsync(() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      game = currentGame(tester);
      await game.loaded;
    });
    await tester.pump();

    // A fresh board: none of yesterday's 7 locked pieces came back, and
    // the slot now belongs to today.
    expect(game.placedCount.value, 0);
    final prefs = await SharedPreferences.getInstance();
    final slotSave = PuzzleSaveState.fromJsonString(
      prefs.getString(dailyRunSaveKey)!,
    );
    expect(slotSave!.startedDay, '2026-11-06');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('refreshes the daily card at each local midnight', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 8, 23, 59, 59);
    final monday = DateTime(2026, 11, 9);
    final mondayImage = dailyPuzzleFor(monday);
    SharedPreferences.setMockInitialValues({
      'daily.days': '["2026-11-07", "2026-11-08"]',
    });
    await pumpSelectScreen(tester, clock: () => now);
    await tester.pumpAndSettle();

    expect(doneMarker(), findsOneWidget);
    expect(clickedPieces(), findsNWidgets(2));

    now = monday;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(cardShows(mondayImage), findsOneWidget);
    expect(doneMarker(), findsNothing);
    // A new day always opens fresh — the challenge's run dies with its day.
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
    expect(find.text('2-day streak'), findsOneWidget);
    expect(clickedPieces(), findsNothing);

    // A second rollover checks that the timer was rearmed.
    now = DateTime(2026, 11, 10);
    final tuesdayImage = dailyPuzzleFor(now);
    expect(tuesdayImage.id, isNot(mondayImage.id));
    await tester.pump(const Duration(days: 1));
    await tester.pumpAndSettle();

    expect(cardShows(tuesdayImage), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Continue'), findsNothing);
    // Streak broken, but the history stays as one gentle line.
    expect(find.text('The pieces wait, no pressure.'), findsOneWidget);

    await tester.tap(find.text("TODAY'S CHALLENGE"));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(tuesdayImage.title),
      ),
      findsOneWidget,
    );
  });

  testWidgets('refreshes after resuming on a later day', (tester) async {
    var now = DateTime(2026, 11, 6, 14);
    SharedPreferences.setMockInitialValues({'daily.days': '["2026-11-06"]'});
    await pumpSelectScreen(tester, clock: () => now);
    await tester.pumpAndSettle();
    expect(doneMarker(), findsOneWidget);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime(2026, 11, 8, 14);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    // No elapsed timer time: resuming must refresh even when the OS has
    // suspended timers while the app was in the background.
    await tester.pumpAndSettle();

    expect(cardShows(dailyPuzzleFor(now)), findsOneWidget);
    expect(doneMarker(), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Begin'), findsOneWidget);
    expect(find.text('The pieces wait, no pressure.'), findsOneWidget);
  });

  testWidgets('the week row lives inside the card and marks each day apart', (
    tester,
  ) async {
    // 2026-11-06 is a Friday: Mon + Tue missed, Wed + Thu done, Fri
    // open, Sat + Sun still to come.
    SharedPreferences.setMockInitialValues({
      'daily.days': '["2026-11-04", "2026-11-05"]',
    });
    await pumpSelectScreen(tester, clock: fixedNow);
    await tester.pumpAndSettle();

    // One card: the row moved inside so the streak reads as the
    // challenge's own (owner ruling, 12-04).
    expect(
      find.descendant(
        of: find.byType(DailyPuzzleCard),
        matching: find.byType(DailyStreakRow),
      ),
      findsOneWidget,
    );
    expect(find.text('TODAY'), findsOneWidget);
    // The tag wears today's slot colour so the two read as one marker.
    expect(
      tester.widget<Text>(find.text('TODAY')).style?.color,
      StudioColors.tomato,
    );

    List<FamilyPiece> pieces(bool Function(FamilyPiece) test) => tester
        .widgetList<FamilyPiece>(
          find.descendant(
            of: find.byType(DailyStreakRow),
            matching: find.byType(FamilyPiece),
          ),
        )
        .where(test)
        .toList();
    // Today: a dashed flame outline, the slot this card fills.
    expect(
      pieces((p) => p.stroke == StudioColors.tomato && p.dashes != null),
      hasLength(1),
    );
    // Missed days stay solid; days to come are dotted, so they differ.
    final outlines = pieces((p) => p.stroke == StudioColors.structureInk);
    expect(outlines.where((p) => p.dashes == null), hasLength(2));
    expect(outlines.where((p) => p.dashes != null), hasLength(2));
  });
}
