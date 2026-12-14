import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';

import 'harness.dart';

/// Supplies a managed [WidgetStatesController] initialized with [states] so
/// pressed and focused M3 button states render deterministically in goldens.
class _ButtonStateWrapper extends StatefulWidget {
  const _ButtonStateWrapper({required this.states, required this.builder});

  final Set<WidgetState> states;
  final Widget Function(WidgetStatesController controller) builder;

  @override
  State<_ButtonStateWrapper> createState() => _ButtonStateWrapperState();
}

class _ButtonStateWrapperState extends State<_ButtonStateWrapper> {
  late final WidgetStatesController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WidgetStatesController(widget.states);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_controller);
}

void main() {
  group('Buttons & ButtonGroup goldens (SUNMI V3, TAS2-87)', () {
    tashilBrightnessGoldenTests(
      description: 'M3 Buttons & ButtonGroup RTL/LTR states',
      fileNamePrefix: 'buttons',
      builder: (_) => GoldenTestGroup(
        columns: 2,
        children: [
          tashilScenario(
            name: 'RTL enabled',
            child: Wrap(
              spacing: TashilSpacing.sm,
              runSpacing: TashilSpacing.sm,
              children: [
                FilledButton(
                  onPressed: () {},
                  child: const Text('حفظ الفاتورة'),
                ),
                FilledButton.tonal(
                  onPressed: () {},
                  child: const Text('مسودة'),
                ),
                OutlinedButton(onPressed: () {}, child: const Text('طباعة')),
                TextButton(onPressed: () {}, child: const Text('إلغاء')),
              ],
            ),
          ),
          tashilScenario(
            name: 'RTL disabled',
            child: const Wrap(
              spacing: TashilSpacing.sm,
              runSpacing: TashilSpacing.sm,
              children: [
                FilledButton(onPressed: null, child: Text('حفظ الفاتورة')),
                FilledButton.tonal(onPressed: null, child: Text('مسودة')),
                OutlinedButton(onPressed: null, child: Text('طباعة')),
                TextButton(onPressed: null, child: Text('إلغاء')),
              ],
            ),
          ),
          tashilScenario(
            name: 'RTL pressed & focused',
            child: Wrap(
              spacing: TashilSpacing.sm,
              runSpacing: TashilSpacing.sm,
              children: [
                _ButtonStateWrapper(
                  states: const {WidgetState.pressed},
                  builder: (c) => FilledButton(
                    statesController: c,
                    onPressed: () {},
                    child: const Text('مضغوط'),
                  ),
                ),
                _ButtonStateWrapper(
                  states: const {WidgetState.focused},
                  builder: (c) => OutlinedButton(
                    statesController: c,
                    onPressed: () {},
                    child: const Text('مُركّز'),
                  ),
                ),
                _ButtonStateWrapper(
                  states: const {WidgetState.pressed},
                  builder: (c) => FilledButton.tonal(
                    statesController: c,
                    onPressed: () {},
                    child: const Text('مسودة'),
                  ),
                ),
              ],
            ),
          ),
          tashilScenario(
            name: 'RTL ButtonGroup connected (selected)',
            child: ButtonGroup<String>(
              size: ButtonGroupSize.m,
              variant: ButtonGroupVariant.connected,
              selected: const {'cash'},
              onSelectionChanged: (_) {},
              expand: true,
              items: const [
                ButtonGroupItem(value: 'cash', label: 'نقدي'),
                ButtonGroupItem(value: 'card', label: 'بطاقة'),
                ButtonGroupItem(value: 'credit', label: 'آجل'),
              ],
            ),
          ),
          tashilScenario(
            name: 'RTL ButtonGroup standard (multi-select)',
            child: ButtonGroup<String>(
              size: ButtonGroupSize.s,
              variant: ButtonGroupVariant.standard,
              multiSelect: true,
              selected: const {'vat', 'print'},
              onSelectionChanged: (_) {},
              items: const [
                ButtonGroupItem(value: 'vat', label: 'ضريبة'),
                ButtonGroupItem(value: 'print', label: 'طباعة'),
                ButtonGroupItem(value: 'discount', label: 'خصم'),
              ],
            ),
          ),
          tashilScenario(
            name: 'LTR counterpart (buttons + ButtonGroup)',
            textDirection: TextDirection.ltr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  spacing: TashilSpacing.sm,
                  runSpacing: TashilSpacing.sm,
                  children: [
                    FilledButton(onPressed: () {}, child: const Text('Save')),
                    OutlinedButton(
                      onPressed: () {},
                      child: const Text('Print'),
                    ),
                    const FilledButton(
                      onPressed: null,
                      child: Text('Disabled'),
                    ),
                  ],
                ),
                const SizedBox(height: TashilSpacing.md),
                ButtonGroup<String>(
                  size: ButtonGroupSize.m,
                  variant: ButtonGroupVariant.connected,
                  selected: const {'cash'},
                  onSelectionChanged: (_) {},
                  expand: true,
                  items: const [
                    ButtonGroupItem(value: 'cash', label: 'Cash'),
                    ButtonGroupItem(value: 'card', label: 'Card'),
                    ButtonGroupItem(value: 'credit', label: 'Credit'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  });
}
