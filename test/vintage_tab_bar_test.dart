// Pins the VintageTabBar behaviors the NavigationBar used to guarantee —
// the xhigh review caught all four regressing in the first text-pill cut:
// a >=48dp tap target, the 'Tab N of 4' screen-reader context, labels that
// honor the user's text scale, and ink feedback painting on a real
// Material under the pills (an opaque Container would hide every ripple).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:jigsaw_puzzle/home_shell.dart';
import 'package:jigsaw_puzzle/studio_theme.dart';

void main() {
  const items = [
    VintageTabItem(label: 'Gallery', tooltip: 'Gallery tab'),
    VintageTabItem(label: 'Story', tooltip: 'Story tab'),
    VintageTabItem(label: 'My Puzzles', tooltip: 'My Puzzles tab'),
    VintageTabItem(label: 'Settings', tooltip: 'Settings tab'),
  ];

  Future<void> pumpBar(WidgetTester tester, {int selected = 0}) {
    return tester.pumpWidget(
      MaterialApp(
        theme: studioTheme(),
        home: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: VintageTabBar(
            selectedIndex: selected,
            onSelected: (_) {},
            items: items,
          ),
        ),
      ),
    );
  }

  testWidgets('every pill keeps a >=48dp tap target', (tester) async {
    await pumpBar(tester);
    final wells = tester.widgetList(
      find.descendant(
        of: find.byType(VintageTabBar),
        matching: find.byType(InkWell),
      ),
    );
    expect(wells.length, items.length);
    for (final element in find
        .descendant(
          of: find.byType(VintageTabBar),
          matching: find.byType(InkWell),
        )
        .evaluate()) {
      expect(element.size!.height, greaterThanOrEqualTo(48));
    }
  });

  testWidgets('pills announce their tab position like the old nav bar', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpBar(tester);
    final node = tester.getSemantics(
      find.ancestor(of: find.text('Story'), matching: find.byType(Semantics)).first,
    );
    expect(node.getSemanticsData().label, contains('Tab 2 of 4'));
    semantics.dispose();
  });

  testWidgets('labels grow with the user text scale (pill grows, no shrink)', (
    tester,
  ) async {
    await pumpBar(tester);
    final normalHeight = tester.getSize(find.text('Story')).height;

    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpBar(tester);
    await tester.pump();
    final scaledHeight = tester.getSize(find.text('Story')).height;
    // The old fixed 36px pill shrank scaled labels back to ~1x via its
    // FittedBox; the pill must grow instead (the valve stays width-only).
    expect(scaledHeight, greaterThan(normalHeight * 1.8));
  });

  testWidgets('pills ripple on a real Material under the cream fill', (
    tester,
  ) async {
    await pumpBar(tester);
    // The cream must be a Material surface (not a painted Container) so
    // the pills' ink features render above it instead of invisibly below.
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(VintageTabBar),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.color, StudioColors.card);
  });
}
