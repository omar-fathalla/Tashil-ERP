import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/features/playground/playground_screen.dart';
import 'package:tashil_erp/features/playground/sections/tashil.dart';
import 'package:tashil_erp/main_playground.dart';

/// SUNMI V3: 720 px wide at ~2x density -> 360 dp compact window.
const sunmiV3 = Size(360, 780);

void main() {
  test('PlaygroundScreen.pages registry has unique ids and matches tabs', () {
    final ids = PlaygroundScreen.pages.map((p) => p.id).toList();
    expect(ids.toSet(), hasLength(PlaygroundScreen.pages.length));
    expect(PlaygroundScreen.tabs, hasLength(PlaygroundScreen.pages.length));
  });

  for (final brightness in Brightness.values) {
    testWidgets('every playground registry page renders on SUNMI V3 '
        '(${brightness.name}, RTL) without overflow', (tester) async {
      tester.view.physicalSize = sunmiV3 * 2;
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      await tester.pumpWidget(const PlaygroundApp());
      await tester.pumpAndSettle();

      final topTabBarFinder = find.byWidgetPredicate(
        (w) => w is TabBar && w.tabs.length == PlaygroundScreen.pages.length,
      );
      expect(Theme.of(tester.element(topTabBarFinder)).brightness, brightness);
      expect(
        Directionality.of(tester.element(topTabBarFinder)),
        TextDirection.rtl,
      );

      final testedPageIds = <String>[];
      final topTabBar = tester.widget<TabBar>(topTabBarFinder);
      for (var i = 0; i < PlaygroundScreen.pages.length; i++) {
        final page = PlaygroundScreen.pages[i];
        expect((topTabBar.tabs[i] as Tab).text, page.label);

        DefaultTabController.of(tester.element(find.byType(TabBarView).first))
            .animateTo(i);
        await _settle(tester);
        // Scroll the whole tab so every section is built and laid out.
        // The section list of the tab that is on screen.
        final lists = find
            .descendant(
              of: find.byType(TabBarView).first,
              matching: find.byType(ListView),
            )
            .evaluate()
            .where((e) {
              final box = e.renderObject! as RenderBox;
              return box.localToGlobal(Offset.zero).dx.abs() < 1;
            })
            .toList();
        expect(lists, isNotEmpty, reason: 'page ${page.id} has a section list');
        expect(
          DefaultTabController.of(tester.element(find.byType(TabBarView).first))
              .index,
          i,
        );
        final position = tester
            .state<ScrollableState>(
              find
                  .descendant(
                    of: find.byElementPredicate((e) => e == lists.first),
                    matching: find.byType(Scrollable),
                  )
                  .first,
            )
            .position;
        // Jump rather than drag: nested demo lists would swallow drags.
        for (var s = 0; s < 60 && position.extentAfter > 0; s++) {
          position.jumpTo(
            (position.pixels + 400).clamp(0, position.maxScrollExtent),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          position.extentAfter,
          0,
          reason: 'page ${page.id} fully scrolled',
        );
        await _settle(tester);
        expect(tester.takeException(), isNull, reason: 'page ${page.id}');
        testedPageIds.add(page.id);
      }

      expect(testedPageIds, hasLength(PlaygroundScreen.pages.length));
      expect(
        testedPageIds,
        equals([for (final page in PlaygroundScreen.pages) page.id]),
      );
    });
  }

  test(
    'TashilSection.demoLineTotal rounds half away from zero without truncation',
    () {
      // 333 piastres * 0.500 kg = 166.5 -> 167 (~/ 1000 would truncate to 166).
      expect(TashilSection.demoLineTotal(333, 500), 167);
      // 333 piastres * 1.500 kg = 499.5 -> 500 (~/ 1000 would truncate to 499).
      expect(TashilSection.demoLineTotal(333, 1500), 500);
      // Negative half away from zero (returns mirror sales).
      expect(TashilSection.demoLineTotal(-333, 500), -167);
      // Whole quantities remain exact.
      expect(TashilSection.demoLineTotal(4550, 2000), 9100);
    },
  );

  test('semantic colours exist for both brightnesses', () {
    for (final b in Brightness.values) {
      final c = TashilSemanticColors.forBrightness(b);
      expect(c.success, isNot(c.warning));
    }
  });
}

/// Like pumpAndSettle, but bounded: indeterminate progress indicators in the
/// playground animate forever, so pumpAndSettle would time out.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}
