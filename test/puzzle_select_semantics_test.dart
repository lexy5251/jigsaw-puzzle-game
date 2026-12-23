import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/daily_puzzle.dart';
import 'package:jigsaw_puzzle/daily_run.dart';
import 'package:jigsaw_puzzle/puzzle_catalog.dart';
import 'package:jigsaw_puzzle/puzzle_save.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_helpers.dart';

void main() {
  for (final easyInProgress in [false, true]) {
    testWidgets('Maestro selectors distinguish catalog and size status '
        'when the ${easyInProgress ? 'easy' : 'medium'} daily is in progress', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // An Alpine daily under the current 80-image catalog.
      DateTime fixedNow() => DateTime(2027, 2, 21, 14);
      final daily = dailyPuzzleFor(fixedNow());
      expect(daily.id, 'alpine-lakes-panorama');
      final savedSize = puzzleSizes[easyInProgress ? 0 : 1];
      SharedPreferences.setMockInitialValues({
        // Today's challenge run in its slot: the daily card's Continue.
        dailyRunSaveKey: fullTraySave(
          savedSize.pieceCount,
          startedDay: '2027-02-21',
          imageId: daily.id,
          boardWidth: catalogImageWidth,
        ).toJsonString(),
        // A library run of the same painting: the size sheet's status row.
        puzzleSaveKey(
          imageId: daily.id,
          columns: savedSize.columns,
          rows: savedSize.rows,
        ): fullTraySave(
          savedSize.pieceCount,
          startedDay: '2027-02-21',
        ).toJsonString(),
      });
      await pumpSelectScreen(tester, clock: fixedNow);
      await tester.pumpAndSettle();

      // The daily card marks its run with the Continue button (no visible
      // status text since 11-26), so nothing on home may satisfy the size
      // picker's progress selector.
      expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
      expect(find.text('In progress'), findsNothing);
      final easyStatus = find.bySemanticsIdentifier(
        'puzzle-in-progress-alpine-lakes-panorama-5x5',
      );
      expect(easyStatus, findsNothing);

      // Filter to Landscapes through its chip — the same identifier the
      // Maestro flow uses (the chips inherited it from the old cards).
      final landscapesChip = find.bySemanticsIdentifier('category-landscapes');
      await scrollSelectScreenTo(tester, landscapesChip, delta: 150);
      await tester.tap(landscapesChip);
      await tester.pumpAndSettle();

      final catalogTitle = catalogPuzzleCard('alpine-lakes-panorama');
      await scrollSelectScreenTo(tester, catalogTitle, delta: 150);
      expect(catalogTitle, findsOneWidget);
      expect(tester.getSemantics(catalogTitle).label, 'Alpine Lake Morning');
      await tester.tap(catalogTitle);
      await tester.pumpAndSettle();

      final easyOption = find.bySemanticsIdentifier(
        'puzzle-size-alpine-lakes-panorama-5x5',
      );
      expect(easyOption.hitTestable(), findsOneWidget);
      expect(
        tester.getSemantics(easyOption).label,
        '25 pieces, ${easyInProgress ? 'Resume' : 'Start'}',
      );
      expect(easyStatus, easyInProgress ? findsOneWidget : findsNothing);
      if (easyInProgress) {
        expect(tester.getSemantics(easyStatus).label, 'In progress');
      }

      // Screen-reader activation: the labeled row node must own the tap
      // action, so a semantics tap (TalkBack/VoiceOver double-tap) launches
      // that size — the InkWell's separate node is not what's focused.
      final otherOption = find.bySemanticsIdentifier(
        'puzzle-size-alpine-lakes-panorama-'
        '${easyInProgress ? '10x10' : '5x5'}',
      );
      final otherNode = tester.getSemantics(otherOption);
      expect(
        otherNode.getSemanticsData().hasAction(SemanticsAction.tap),
        isTrue,
      );
      tester.binding.performSemanticsAction(
        SemanticsActionEvent(
          type: SemanticsAction.tap,
          viewId: tester.view.viewId,
          nodeId: otherNode.id,
        ),
      );
      await tester.runAsync(() => settleLaunchedGame(tester));
      expect(find.byType(BottomSheet), findsNothing);
      expect(currentGame(tester).columns, easyInProgress ? 10 : 5);
      expect(tester.takeException(), isNull);
    });
  }
}
