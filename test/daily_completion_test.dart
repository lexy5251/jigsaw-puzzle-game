import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/daily_puzzle.dart';
import 'package:jigsaw_puzzle/daily_run.dart';
import 'package:jigsaw_puzzle/jigsaw_game.dart';
import 'package:jigsaw_puzzle/puzzle_catalog.dart';
import 'package:jigsaw_puzzle/puzzle_completion.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

/// Covers the game screen marking the daily streak on completion.
void main() {
  // A fixed clock pins which catalog image is "today's daily"; the test
  // images borrow that ID but render the small test photo.
  DateTime fixedNow() => DateTime(2026, 11, 6, 14);
  final dailyImage = PuzzleImage(
    id: dailyPuzzleFor(fixedNow()).id,
    title: 'Daily test puzzle',
    categoryId: 'test',
    fileName: 'test_photo.jpg',
  );
  const notTheDailyImage = PuzzleImage(
    id: 'not-the-daily',
    title: 'Other test puzzle',
    categoryId: 'test',
    fileName: 'test_photo.jpg',
  );
  const dailyDaysKey = 'flutter.daily.days';
  const slotKey = 'flutter.$dailyRunSaveKey';
  late MockSharedPreferences prefs;

  setUp(() {
    prefs = MockSharedPreferences()..install();
  });

  Future<JigsawGame> boot(
    WidgetTester tester,
    PuzzleImage image, {
    DateTime Function()? clock,
    String? savedStartedDay,
  }) {
    // Seed the challenge's slot with the single piece loose on the board,
    // so completing the puzzle is one settle() call instead of a tray
    // drag. The stamps say which day the run began — the day a finish
    // credits — and which painting it belongs to.
    prefs.storage[slotKey] = singleLoosePieceSave(
      startedDay: savedStartedDay ?? dayKey((clock ?? fixedNow)()),
      imageId: image.id,
    ).toJsonString();

    return bootGameScreen(
      tester,
      image: image,
      size: singlePieceSize,
      clock: clock ?? fixedNow,
      isDailyChallenge: true,
    );
  }

  testWidgets('the very first daily completion records the day', (
    tester,
  ) async {
    // Clean install: no 'daily.days' key at all.
    final game = await boot(tester, dailyImage);
    await completePuzzle(tester, game);

    expect(prefs.storage[dailyDaysKey], contains('2026-11-06'));
    // The card stays celebration-free (UI-4): the bloom only shows on the
    // home windowsill.
    expect(find.textContaining('pot bloomed'), findsNothing);
    expect(find.text('FINISHED'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a replay of an already-credited day keeps it', (tester) async {
    prefs.storage[dailyDaysKey] = '["2026-11-06"]';
    final game = await boot(tester, dailyImage);
    await completePuzzle(tester, game);

    expect(prefs.storage[dailyDaysKey], contains('2026-11-06'));
    expect(find.text('FINISHED'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("finishing today's daily image marks the day", (tester) async {
    // Yesterday is already done, so today's credit continues the streak.
    prefs.storage[dailyDaysKey] = '["2026-11-05"]';
    final game = await boot(tester, dailyImage);
    await completePuzzle(tester, game);

    expect(prefs.storage[dailyDaysKey], contains('2026-11-06'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("finishing yesterday's challenge past midnight blooms its pot", (
    tester,
  ) async {
    // The 2026-11-06 challenge was left open that night and finished at
    // 00:05 on 11-07; the slot's start-day stamp still blooms 11-06's pot.
    DateTime justPastMidnight() => DateTime(2026, 11, 7, 0, 5);

    final game = await boot(
      tester,
      dailyImage,
      clock: justPastMidnight,
      savedStartedDay: '2026-11-06',
    );
    await completePuzzle(tester, game);

    // The credit goes to the day the run belonged to, not the clock's day.
    expect(prefs.storage[dailyDaysKey], contains('2026-11-06'));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a slot abandoned past the grace credits nothing', (
    tester,
  ) async {
    // A leftover run the sweep has not caught yet: its stamp is weeks old,
    // so finishing it must not bloom any pot.
    final game = await boot(tester, dailyImage, savedStartedDay: '2026-10-01');
    await completePuzzle(tester, game);

    expect(prefs.storage.containsKey(dailyDaysKey), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a library run of the same painting leaves the streak alone', (
    tester,
  ) async {
    // The owner's strict rule (2026-12-02): only the challenge's own slot
    // earns the streak. Finishing today's painting through the grid — a
    // normal library save, same image, same day — credits nothing.
    prefs.storage[saveKeyFor(dailyImage)] = singleLoosePieceSave(
      startedDay: dayKey(fixedNow()),
      imageId: dailyImage.id,
    ).toJsonString();
    final game = await bootGameScreen(
      tester,
      image: dailyImage,
      size: singlePieceSize,
      clock: fixedNow,
    );
    await completePuzzle(tester, game);

    expect(prefs.storage.containsKey(dailyDaysKey), isFalse);
    // The finish itself still counts: the library records it normally.
    expect(
      prefs.storage.keys.where((key) => key.startsWith('flutter.done.')),
      isNotEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets("a challenge run of a NON-daily painting credits nothing", (
    tester,
  ) async {
    // The stale-card launch: a pre-midnight card hands the daily flow
    // yesterday's painting with today's stamp, while today's real pick
    // stands pinned (the card's resolve pinned it). The credit rule's
    // image check must refuse — today's pot belongs to the pinned
    // painting. (Without a pin the run's own stamp is trusted instead:
    // see dailyRunCreditDay.)
    prefs.storage['flutter.daily.pick'] =
        '{"${dayKey(fixedNow())}": "${dailyImage.id}"}';
    final game = await boot(tester, notTheDailyImage);
    await completePuzzle(tester, game);

    expect(prefs.storage.containsKey(dailyDaysKey), isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a failed streak write keeps the progress save for a retry', (
    tester,
  ) async {
    prefs.onWrite = (key) => key != dailyDaysKey;
    final game = await boot(tester, dailyImage);
    await completePuzzle(tester, game);

    // The day did not land, so the slot save must survive as the retry
    // vehicle. A challenge writes no completion record at all — the kept
    // save exists purely for the streak's sake.
    expect(prefs.storage[dailyDaysKey], isNull);
    expect(
      prefs.storage.keys.where((key) => key.startsWith('flutter.done.')),
      isEmpty,
    );
    expect(prefs.storage.containsKey(slotKey), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('resuming the finished save retries the daily credit', (
    tester,
  ) async {
    prefs.onWrite = (key) => key != dailyDaysKey;
    final game = await boot(tester, dailyImage);
    await completePuzzle(tester, game);
    await tester.pumpWidget(const SizedBox.shrink());

    // Storage recovers; the player resumes the kept slot run (an app
    // restart in between); the retry needs no additional piece movement.
    prefs.onWrite = null;
    SharedPreferences.resetStatic();
    final resumed = await bootGameScreen(
      tester,
      image: dailyImage,
      size: singlePieceSize,
      clock: fixedNow,
      isDailyChallenge: true,
    );
    await tester.runAsync(() => resumed.completionFinished);
    expect(resumed.progress.isComplete, isTrue);
    expect(resumed.placedCount.value, 1);

    expect(prefs.storage[dailyDaysKey], contains('2026-11-06'));
    expect(prefs.storage.containsKey(slotKey), isFalse);
    // Even across the retry, the library never hears of either attempt.
    final record = await const SharedPreferencesCompletionStore().record(
      puzzleCompletionKey(imageId: dailyImage.id, columns: 1, rows: 1),
    );
    expect(record, isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a challenge win leaves no library trace', (tester) async {
    // The separation's other half (owner ruling, 2026-12-02): the painting
    // must stay fresh in the gallery — no completion record, no Finished
    // row, replayable as new — so the streak day is the whole reward.
    final game = await boot(tester, dailyImage);
    await completePuzzle(tester, game);

    expect(prefs.storage[dailyDaysKey], contains('2026-11-06'));
    expect(
      prefs.storage.keys.where((key) => key.startsWith('flutter.done.')),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('the completion card\'s daily-piece reminder', () {
    // Players expect any finish to fill today's piece; only the daily
    // challenge does, so a gallery finish says so (owner ruling, 12-04).
    Finder reminder() => find.text(
      "Friday's piece is still empty.\nOnly the daily challenge fills it.",
    );

    Future<void> finishLibraryRun(WidgetTester tester) async {
      prefs.storage[saveKeyFor(notTheDailyImage)] = singleLoosePieceSave(
        startedDay: dayKey(fixedNow()),
        imageId: notTheDailyImage.id,
      ).toJsonString();
      final game = await bootGameScreen(
        tester,
        image: notTheDailyImage,
        size: singlePieceSize,
        clock: fixedNow,
      );
      await completePuzzle(tester, game);
    }

    testWidgets('shows after a gallery finish while today is open', (
      tester,
    ) async {
      await finishLibraryRun(tester);

      expect(reminder(), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('stays hidden once today\'s daily is done', (tester) async {
      prefs.storage[dailyDaysKey] = '["2026-11-06"]';
      await finishLibraryRun(tester);

      expect(find.text('FINISHED'), findsOneWidget);
      expect(reminder(), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('never shows on the daily challenge itself', (tester) async {
      final game = await boot(tester, dailyImage);
      await completePuzzle(tester, game);

      expect(find.text('FINISHED'), findsOneWidget);
      expect(reminder(), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
