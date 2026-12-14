import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/color_schemes.dart';
import 'package:tashil_erp/features/playground/playground_screen.dart';

import '../harness.dart';

class _PlaygroundPageGoldenHost extends StatefulWidget {
  const _PlaygroundPageGoldenHost({required this.page});

  final PlaygroundPage page;

  @override
  State<_PlaygroundPageGoldenHost> createState() =>
      _PlaygroundPageGoldenHostState();
}

class _PlaygroundPageGoldenHostState extends State<_PlaygroundPageGoldenHost> {
  final _colors = TashilColorController();

  @override
  void dispose() {
    _colors.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TashilColorScope(
      controller: _colors,
      builder: (context, _) => ScaffoldMessenger(
        child: Scaffold(
          appBar: AppBar(title: Text(widget.page.label)),
          body: widget.page.builder(),
        ),
      ),
    );
  }
}

void main() {
  if (runPlatformGoldens) {
    setUpAll(loadCairoFont);
  }

  group('Playground golden gallery (SUNMI V3, TAS2-89)', () {
    for (final page in PlaygroundScreen.pages) {
      tashilBrightnessGoldenTests(
        description: 'Playground ${page.id}',
        fileNamePrefix: 'playground_${page.id}',
        // Bounded pump: playground sections include indeterminate progress
        // indicators and transitions that never settle under pumpAndSettle.
        pumpBeforeTest: pumpNTimes(12, const Duration(milliseconds: 50)),
        builder: (_) => GoldenTestGroup(
          columns: 1,
          children: [
            tashilScenario(
              name: '${page.id} (RTL, SUNMI V3)',
              padding: EdgeInsets.zero,
              height: GoldenDevice.sunmiV3.size.height,
              child: _PlaygroundPageGoldenHost(page: page),
            ),
          ],
        ),
      );
    }
  });
}
