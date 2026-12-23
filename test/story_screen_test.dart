import 'dart:async';

// The Story trail's stop states, the one-time celebrations, and the reload
// triggers. Scene titles and art must stay hidden until a scene is read —
// locked slots carry a number and an era tag, nothing else.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/puzzle_completion.dart';
import 'package:jigsaw_puzzle/story_celebration.dart';
import 'package:jigsaw_puzzle/story_screen.dart';
import 'package:jigsaw_puzzle/story_track.dart';
import 'package:jigsaw_puzzle/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

void main() {
  Future<(RecordingGameSounds, RecordingGameHaptics)> pumpStory(
    WidgetTester tester, {
    bool isActive = true,
  }) async {
    final sounds = RecordingGameSounds();
    final haptics = RecordingGameHaptics();
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: StoryScreen(
          clock: previewNow,
          isActive: isActive,
          sounds: sounds,
          haptics: haptics,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (sounds, haptics);
  }

  /// [pumpStory] without settling: pumps frames only until the unlock's
  /// snap cue confirms the reveal is mid-flight.
  Future<(RecordingGameSounds, RecordingGameHaptics)> pumpStoryFrames(
    WidgetTester tester,
  ) async {
    final sounds = RecordingGameSounds();
    final haptics = RecordingGameHaptics();
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: StoryScreen(clock: previewNow, sounds: sounds, haptics: haptics),
      ),
    );
    for (var i = 0; i < 12 && sounds.snaps == 0; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    return (sounds, haptics);
  }

  Future<StoryCelebrations> storedCelebrations() async {
    final prefs = await SharedPreferences.getInstance();
    return StoryCelebrations.fromJson(prefs.getString('story.celebrations'));
  }

  testWidgets('a fresh reader sees the mystery card and the rest locked', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await pumpStory(tester);

    expect(find.text('A TRUE STORY'), findsOneWidget);
    expect(find.text('How the Jigsaw Was Born'), findsOneWidget);
    expect(find.text(storyProgressText(0, 8)), findsOneWidget);

    // Scene 1 waits as its mystery card: the invitation and PLAY show,
    // but every painting title stays unseen until the size sheet.
    expect(
      find.bySemanticsLabel('Scene 1. $storyNextHintText'),
      findsOneWidget,
    );
    expect(find.text('Scene 1'), findsOneWidget);
    expect(find.text(storyNextHintText), findsOneWidget);
    expect(find.text('PLAY'), findsOneWidget);
    for (final stop in jigsawStory.stops) {
      expect(find.textContaining(stop.image.title), findsNothing);
    }
    // Later scenes are empty missing-piece slots wearing a number and an
    // era tag; the first one explains itself.
    expect(find.bySemanticsLabel(RegExp('not found yet')), findsNWidgets(7));
    expect(find.text(storyNotFoundYetText), findsOneWidget);
    for (var number = 1; number <= 8; number++) {
      expect(find.bySemanticsIdentifier('story-stop-$number'), findsOneWidget);
    }
    // The label must be EXACTLY the announcement — without excludeSemantics
    // the tag's bare number would merge in.
    expect(find.bySemanticsLabel('Scene 3, not found yet'), findsOneWidget);
    // Era tags read as a timeline even while locked.
    expect(find.text('1766'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    // The trail-end ring must not announce a bare THE END mid-story.
    expect(
      find.bySemanticsLabel("The story's end — not reached yet"),
      findsOneWidget,
    );
  });

  testWidgets('screen readers can open the scene via the semantic action', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await pumpStory(tester);

    // The stops exclude their descendants, so the node itself must carry
    // the tap action — excludeSemantics alone strips the GestureDetector's.
    final card = tester.getSemantics(
      find.bySemanticsIdentifier('story-stop-1'),
    );
    expect(card.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);

    card.owner!.performAction(card.id, SemanticsAction.tap);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets("the next scene's card shows even within the same session", (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await pumpStory(tester);
    expect(find.text('Scene 1'), findsOneWidget);

    // Scene 1 is finished from the game's flows; the SAME State instance
    // reloads — stop 2's card must show without any extra bookkeeping.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      puzzleCompletionKey(
        imageId: jigsawStory.stops.first.image.id,
        columns: 5,
        rows: 5,
      ),
      completionJson(DateTime(2026, 11, 12)),
    );
    await pumpStory(tester, isActive: false);
    await pumpStory(tester);

    expect(
      find.bySemanticsLabel('Scene 2. $storyNextHintText'),
      findsOneWidget,
    );
    expect(find.text('Scene 2'), findsOneWidget);
    expect(find.text('PLAY'), findsOneWidget);
  });

  testWidgets('the card does not open the sheet while its arrival plays', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(finishedSceneEntries(1));
    final sounds = RecordingGameSounds();
    await tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: StoryScreen(
          clock: previewNow,
          sounds: sounds,
          haptics: RecordingGameHaptics(),
        ),
      ),
    );
    // Walk into the arrival without settling: frames until the snap cue
    // confirms the 2.3s reveal is running.
    for (var i = 0; i < 12 && sounds.snaps == 0; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(sounds.snaps, 1);

    // The card is still invisible mid-reveal: it must not read as a button
    // to screen readers, and a tap must not cover the one-time celebration
    // with the size sheet.
    expect(find.bySemanticsLabel('Scene 2. $storyNextHintText'), findsNothing);
    await tester.tap(
      find.bySemanticsIdentifier('story-stop-2'),
      warnIfMissed: false,
    );
    await tester.pump();
    expect(find.byType(BottomSheet), findsNothing);

    // Once the reveal lands, the button announces and the same tap opens
    // the sheet normally.
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(
      find.bySemanticsLabel('Scene 2. $storyNextHintText'),
      findsOneWidget,
    );
    await tester.tap(find.bySemanticsIdentifier('story-stop-2'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets("a reread bubble's Play again cannot cover the celebration", (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(finishedSceneEntries(1));
    final (sounds, _) = await pumpStoryFrames(tester);
    expect(sounds.snaps, 1);

    // Open read stop 1's lines mid-reveal (via the semantic action — the
    // celebration has scrolled the stop off-screen) and try its replay
    // offer: every sheet-opening path shares the celebration gate, not
    // just the card.
    final stop = tester.getSemantics(
      find.bySemanticsIdentifier('story-stop-1'),
    );
    stop.owner!.performAction(stop.id, SemanticsAction.tap);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.ensureVisible(find.text('Play again'));
    await tester.pump();
    await tester.tap(find.text('Play again'));
    await tester.pump();
    expect(find.byType(BottomSheet), findsNothing);

    // After the reveal lands the same offer works.
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Play again'));
    await tester.pump();
    await tester.tap(find.text('Play again'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
  });

  testWidgets('leaving the tab mid-reveal does not burn the celebration', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(finishedSceneEntries(1));
    final (sounds, _) = await pumpStoryFrames(tester);
    expect(sounds.snaps, 1);

    // Tab switches away mid-animation: the reveal aborts UNPERSISTED.
    await pumpStory(tester, isActive: false);
    expect((await storedCelebrations()).arrivals, 0);

    // The next visit replays it from the top, then records it.
    final (sounds2, _) = await pumpStory(tester);
    expect(sounds2.snaps, 1);
    expect((await storedCelebrations()).arrivals, 2);
  });

  testWidgets('an aborted reveal rewinds, so no half-faded card waits', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(finishedSceneEntries(1));
    final (sounds, _) = await pumpStoryFrames(tester);
    expect(sounds.snaps, 1);
    // Deep into the reveal: the card is fading in (it pops over the last
    // fifth of the 2.3s arrival).
    await tester.pump(const Duration(milliseconds: 2000));
    double cardOpacity() => tester
        .widget<Opacity>(
          find.descendant(
            of: find.bySemanticsIdentifier('story-stop-2'),
            matching: find.byType(Opacity),
          ),
        )
        .opacity;
    expect(cardOpacity(), inExclusiveRange(0.0, 1.0));

    // Leaving the tab parks the reveal at its start, not mid-fade: the
    // kept-alive tab must not show a half-faded card on the way back.
    await pumpStory(tester, isActive: false);
    expect(cardOpacity(), 0.0);
  });

  testWidgets('a reveal waits under a covering route, then plays on uncover', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(finishedSceneEntries(1));
    final navigator = GlobalKey<NavigatorState>();
    final sounds = RecordingGameSounds();
    Future<void> pumpTab({required bool isActive}) async {
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: studioTheme(),
          home: StoryScreen(
            clock: previewNow,
            isActive: isActive,
            sounds: sounds,
            haptics: RecordingGameHaptics(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Scene 2's arrival plays in full first, leaving the controller at its
    // end — the state that would show the NEXT stop already landed.
    await pumpTab(isActive: true);
    expect(sounds.snaps, 1);
    await pumpTab(isActive: false);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      puzzleCompletionKey(
        imageId: jigsawStory.stops[1].image.id,
        columns: 5,
        rows: 5,
      ),
      completionJson(DateTime(2026, 11, 2)),
    );

    // A sheet covers the tab (the size sheet's real shape) when the
    // reload finds scene 3's pending unlock: it must wait, unplayed and
    // unpersisted, instead of burning under the scrim…
    unawaited(
      showModalBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const SizedBox(height: 200),
      ),
    );
    await tester.pumpAndSettle();
    await pumpTab(isActive: true);
    expect(sounds.snaps, 1);
    expect((await storedCelebrations()).arrivals, 2);

    // …with the new card already parked at the reveal's start (invisible),
    // not shown landed and blanked again when the replay begins.
    final card = find.descendant(
      of: find.bySemanticsIdentifier('story-stop-3'),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(card).opacity, 0.0);

    // Closing the sheet alone plays it — no tab switch needed.
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(sounds.snaps, 2);
    expect((await storedCelebrations()).arrivals, 3);
    expect(tester.widget<Opacity>(card).opacity, 1.0);
  });

  testWidgets('tapping the scene card starts the normal size-sheet flow', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    await pumpStory(tester);
    expect(find.text(storyNextHintText), findsOneWidget);

    // Both taps land before the sheet's barrier exists — the launcher's
    // in-flight guard must swallow the second one. Count WIDGETS, not
    // semantics: a stacked sheet hides the one beneath from semantics.
    await tester.tap(find.bySemanticsIdentifier('story-stop-1'));
    await tester.tap(
      find.bySemanticsIdentifier('story-stop-1'),
      warnIfMissed: false,
    );
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsOneWidget);
    // The sheet is where the scene's painting and title first appear.
    expect(
      find.bySemanticsIdentifier(
        'puzzle-size-${jigsawStory.stops.first.image.id}-5x5',
      ),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('25 pieces, Start'), findsOneWidget);
  });

  testWidgets('a locked slot opens nothing', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpStory(tester);

    await tester.tap(find.bySemanticsIdentifier('story-stop-3'));
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('read scenes show titles on the trail, lines on tap', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(
      Map.fromEntries([
        ...finishedSceneEntries(2).entries,
        storyCelebratedEntry(2),
      ]),
    );
    await pumpStory(tester);

    expect(find.text(storyProgressText(2, 8)), findsOneWidget);
    expect(find.text("The Mapmaker's Shop"), findsOneWidget);
    expect(find.text('The First Cut'), findsOneWidget);
    // Scene lines stay tucked away until the stop is tapped.
    expect(find.textContaining('John Spilsbury'), findsNothing);

    await tester.tap(find.bySemanticsIdentifier('story-stop-1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('John Spilsbury'), findsOneWidget);
    expect(find.text("SCENE 1 · THE MAPMAKER'S SHOP"), findsOneWidget);

    // Its replay offer runs the usual size-sheet flow.
    await tester.tap(find.text('Play again'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);

    // Dismiss the sheet: the top corner is always barrier, never sheet.
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // Tapping the stop again closes the lines.
    await tester.tap(find.bySemanticsIdentifier('story-stop-1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('John Spilsbury'), findsNothing);

    // Scene 3 waits as its mystery card; scene 4 is still a locked secret.
    expect(
      find.bySemanticsLabel('Scene 3. $storyNextHintText'),
      findsOneWidget,
    );
    expect(find.textContaining(jigsawStory.stops[3].image.title), findsNothing);
    expect(find.bySemanticsLabel(RegExp('not found yet')), findsNWidgets(5));
  });

  testWidgets('a new unlock celebrates once: snap cue, then it is stored', (
    tester,
  ) async {
    // Scene 1 was finished elsewhere; this visit has not seen it arrive.
    SharedPreferences.setMockInitialValues(finishedSceneEntries(1));
    final (sounds, _) = await pumpStory(tester);

    // pumpAndSettle carried the arrival through; its snap cue played and
    // the celebration is now on record.
    expect(sounds.snaps, 1);
    expect((await storedCelebrations()).arrivals, 2);

    // The next visit plays nothing new.
    final (sounds2, _) = await pumpStory(tester);
    expect(sounds2.snaps, 0);
    expect((await storedCelebrations()).arrivals, 2);
  });

  testWidgets('reading every scene blooms the plaque, with a one-time chime', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(finishedSceneEntries(8));
    final (sounds, haptics) = await pumpStory(tester);

    // Header flips, plaque carries the closing line, the count retires.
    expect(find.text('THE END'), findsNWidgets(2));
    expect(find.text(storyEndText), findsOneWidget);
    expect(find.text(storyNextHintText), findsNothing);
    expect(find.bySemanticsLabel(RegExp('not found yet')), findsNothing);
    expect(find.text("The Mapmaker's Shop"), findsOneWidget);
    expect(find.bySemanticsIdentifier('story-progress'), findsNothing);
    expect(sounds.completes, 1);
    expect(haptics.completes, 1);
    expect((await storedCelebrations()).finaleShown, isTrue);

    // The finale never replays; the plaque simply stays.
    final (sounds2, _) = await pumpStory(tester);
    expect(find.text(storyEndText), findsOneWidget);
    expect(sounds2.completes, 0);
  });

  testWidgets('becoming the visible tab reloads progress', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpStory(tester, isActive: false);
    expect(find.text(storyProgressText(0, 8)), findsOneWidget);

    // A finish lands from another tab's flows while this one is hidden.
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      puzzleCompletionKey(
        imageId: jigsawStory.stops.first.image.id,
        columns: 5,
        rows: 5,
      ),
      completionJson(DateTime(2026, 11, 12)),
    );

    await pumpStory(tester, isActive: true);
    expect(find.text(storyProgressText(1, 8)), findsOneWidget);
  });
}
