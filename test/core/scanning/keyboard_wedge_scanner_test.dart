import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_erp/core/scanning/keyboard_wedge_scanner.dart';
import 'package:tashil_erp/core/scanning/scale_barcode_parser.dart';
import 'package:tashil_erp/core/scanning/scanner_input.dart';

KeyDownEvent _charKey(
  String char, {
  LogicalKeyboardKey? logicalKey,
  PhysicalKeyboardKey? physicalKey,
}) {
  return KeyDownEvent(
    physicalKey: physicalKey ?? PhysicalKeyboardKey.keyA,
    logicalKey: logicalKey ?? LogicalKeyboardKey.keyA,
    character: char,
    timeStamp: Duration.zero,
  );
}

KeyDownEvent _enterKey({bool numpad = false}) {
  return KeyDownEvent(
    physicalKey: numpad
        ? PhysicalKeyboardKey.numpadEnter
        : PhysicalKeyboardKey.enter,
    logicalKey: numpad
        ? LogicalKeyboardKey.numpadEnter
        : LogicalKeyboardKey.enter,
    timeStamp: Duration.zero,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('KeyboardWedgeScanner (TAS2-11, Step 07 Task 4)', () {
    test(
      'captures rapid USB OTG EAN-13 burst + Enter and parses scale barcodes',
      () async {
        var nowMs = 10000;
        final rawCommitted = <String>[];
        final scanner = KeyboardWedgeScanner(
          nowMs: () => nowMs,
          onRawScanCommitted: rawCommitted.add,
        );
        addTearDown(scanner.dispose);

        expect(scanner.source, ScanSource.keyboardWedge);

        final received = <ScanEvent>[];
        final sub = scanner.scans.listen(received.add);
        addTearDown(sub.cancel);

        // 1. Standard Egyptian EAN-13 at 10 ms/key (typical USB OTG speed).
        for (final ch in '6221000777888'.split('')) {
          expect(scanner.handleKeyEvent(_charKey(ch)), isFalse);
          nowMs += 10;
        }
        expect(scanner.handleKeyEvent(_enterKey()), isTrue);

        // 2. Scale barcode `2012345015008` at 25 ms/key (Bluetooth HID speed).
        nowMs += 500;
        for (final ch in '2012345015008'.split('')) {
          expect(scanner.handleKeyEvent(_charKey(ch)), isFalse);
          nowMs += 25;
        }
        expect(scanner.handleKeyEvent(_enterKey(numpad: true)), isTrue);

        await Future<void>.delayed(Duration.zero);
        expect(received, hasLength(2));
        expect(rawCommitted, ['6221000777888', '2012345015008']);

        expect(received[0].normalizedCode, '6221000777888');
        expect(received[0].format, ScanFormat.ean13);
        expect(received[0].source, ScanSource.keyboardWedge);

        expect(received[1].lookupBarcode, '2012345');
        expect(received[1].parsedScale?.weightMilli, 1500);
        expect(received[1].parsedScale?.valueType, ScaleValueType.weight);
      },
    );

    test('ignores passive Shift/CapsLock modifiers mid-burst for Code128 uppercase', () async {
      var nowMs = 20000;
      final scanner = KeyboardWedgeScanner(nowMs: () => nowMs);
      addTearDown(scanner.dispose);

      final received = <ScanEvent>[];
      final sub = scanner.scans.listen(received.add);
      addTearDown(sub.cancel);

      // Simulate Bluetooth HID sending ShiftDown before uppercase letters
      // and KeyUp events between characters.
      for (final ch in 'TSH-128'.split('')) {
        scanner
          ..handleKeyEvent(
            const KeyDownEvent(
              physicalKey: PhysicalKeyboardKey.shiftLeft,
              logicalKey: LogicalKeyboardKey.shiftLeft,
              timeStamp: Duration.zero,
            ),
          )
          ..handleKeyEvent(_charKey(ch))
          ..handleKeyEvent(
            const KeyUpEvent(
              physicalKey: PhysicalKeyboardKey.shiftLeft,
              logicalKey: LogicalKeyboardKey.shiftLeft,
              timeStamp: Duration.zero,
            ),
          );
        nowMs += 20;
      }
      expect(scanner.handleKeyEvent(_enterKey()), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(1));
      expect(received.single.normalizedCode, 'TSH-128');
      expect(received.single.format, ScanFormat.code128);
    });

    test('distinguishes human cashier typing (> maxInterKeyGapMs and slow '
        'average) from hardware scanner bursts', () async {
      var nowMs = 30000;
      final scanner = KeyboardWedgeScanner(nowMs: () => nowMs);
      addTearDown(scanner.dispose);

      final received = <ScanEvent>[];
      final sub = scanner.scans.listen(received.add);
      addTearDown(sub.cancel);

      // 1. Normal cashier typing: 140 ms per key -> rejected, Enter NOT stolen.
      for (final ch in '6221000777888'.split('')) {
        expect(scanner.handleKeyEvent(_charKey(ch)), isFalse);
        nowMs += 140;
      }
      expect(scanner.handleKeyEvent(_enterKey()), isFalse);

      // 2. Fast human typing: each gap 75 ms (<= 80 ms) so average is 75 ms
      //    (> 60 ms maxAverageInterKeyMs) -> rejected.
      nowMs += 500;
      for (final ch in '6221000777888'.split('')) {
        expect(scanner.handleKeyEvent(_charKey(ch)), isFalse);
        nowMs += 75;
      }
      expect(scanner.handleKeyEvent(_enterKey()), isFalse);

      // 3. Human prefix followed by a pause (> 80 ms) then rapid scanner
      //    burst -> human prefix is discarded and only the scanner burst
      //    commits.
      nowMs += 500;
      scanner.handleKeyEvent(_charKey('a'));
      nowMs += 200;
      scanner.handleKeyEvent(_charKey('b'));
      nowMs += 300;
      for (final ch in '12345670'.split('')) {
        scanner.handleKeyEvent(_charKey(ch));
        nowMs += 15;
      }
      expect(scanner.handleKeyEvent(_enterKey()), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(1));
      expect(received.single.normalizedCode, '12345670');
      expect(received.single.format, ScanFormat.ean8);
    });

    test('handles Arabic-Indic digits, Numpad fallback keys, Tab terminator, '
        'short/control rejection, and optional deduplicator', () async {
      var nowMs = 40000;
      final scanner = KeyboardWedgeScanner(
        config: const KeyboardWedgeConfig(acceptTabTerminator: true),
        deduplicator: ScanDeduplicator(nowMs: () => nowMs),
        nowMs: () => nowMs,
      );
      addTearDown(scanner.dispose);

      final received = <ScanEvent>[];
      final sub = scanner.scans.listen(received.add);
      addTearDown(sub.cancel);

      // Too short (3 chars < minLength 4) -> rejected.
      for (final ch in '123'.split('')) {
        scanner.handleKeyEvent(_charKey(ch));
        nowMs += 10;
      }
      expect(scanner.handleKeyEvent(_enterKey()), isFalse);

      // Non-printable Backspace clears buffer.
      nowMs += 200;
      for (final ch in '6221'.split('')) {
        scanner.handleKeyEvent(_charKey(ch));
        nowMs += 10;
      }
      scanner.handleKeyEvent(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.backspace,
          logicalKey: LogicalKeyboardKey.backspace,
          timeStamp: Duration.zero,
        ),
      );
      expect(scanner.handleKeyEvent(_enterKey()), isFalse);

      // Command modifier (Control) clears buffer.
      nowMs += 200;
      for (final ch in '6221'.split('')) {
        scanner.handleKeyEvent(_charKey(ch));
        nowMs += 10;
      }
      scanner.handleKeyEvent(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.controlLeft,
          logicalKey: LogicalKeyboardKey.controlLeft,
          timeStamp: Duration.zero,
        ),
      );
      expect(scanner.handleKeyEvent(_enterKey()), isFalse);

      // Arabic-Indic digits terminated with Tab -> normalized to Western.
      nowMs += 200;
      for (final ch in '٦٢٢١٠٠٠١٢٣٤٥٦'.split('')) {
        scanner.handleKeyEvent(_charKey(ch));
        nowMs += 15;
      }
      expect(
        scanner.handleKeyEvent(
          const KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.tab,
            logicalKey: LogicalKeyboardKey.tab,
            timeStamp: Duration.zero,
          ),
        ),
        isTrue,
      );

      // Immediate duplicate suppressed by optional deduplicator (still
      // consumes Enter).
      nowMs += 100;
      for (final ch in '6221000123456'.split('')) {
        scanner.handleKeyEvent(_charKey(ch));
        nowMs += 15;
      }
      expect(scanner.handleKeyEvent(_enterKey()), isTrue);

      // Numpad keys with null `character` fallback.
      nowMs += 300;
      const numpadKeys = <LogicalKeyboardKey>[
        LogicalKeyboardKey.numpad1,
        LogicalKeyboardKey.numpad2,
        LogicalKeyboardKey.numpad3,
        LogicalKeyboardKey.numpad4,
        LogicalKeyboardKey.numpad5,
        LogicalKeyboardKey.numpad6,
        LogicalKeyboardKey.numpad7,
        LogicalKeyboardKey.numpad8,
      ];
      for (final k in numpadKeys) {
        scanner.handleKeyEvent(
          KeyDownEvent(
            physicalKey: PhysicalKeyboardKey.numpad1,
            logicalKey: k,
            timeStamp: Duration.zero,
          ),
        );
        nowMs += 12;
      }
      expect(scanner.handleKeyEvent(_enterKey()), isTrue);

      await Future<void>.delayed(Duration.zero);
      expect(received, hasLength(2));
      expect(received[0].normalizedCode, '6221000123456');
      expect(received[1].normalizedCode, '12345678');
      expect(inferKeyboardWedgeFormat(''), ScanFormat.other);

      // Attach/detach/dispose lifecycle safety.
      scanner
        ..attachToHardwareKeyboard()
        ..detachFromHardwareKeyboard();
      await scanner.dispose();
      expect(scanner.handleKeyEvent(_enterKey()), isFalse);
    });
  });
}
