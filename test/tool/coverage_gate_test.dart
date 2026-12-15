import 'package:flutter_test/flutter_test.dart';

import '../../tool/coverage_gate.dart';

String _lcovWithCounts({
  required int hit,
  required int found,
  String file = 'lib/core/money/money_math.dart',
}) {
  return '''
SF:$file
LF:$found
LH:$hit
end_of_record
''';
}

void main() {
  group('coverage_gate (TAS2-97)', () {
    test('passes when PR coverage increases over base', () {
      final result = evaluateCoverageGate(
        label: 'Flutter',
        baseLcov: _lcovWithCounts(hit: 860, found: 1000),
        currentLcov: _lcovWithCounts(hit: 872, found: 1000),
      );

      expect(result.passed, isTrue);
      expect(result.deltaPoints, closeTo(1.2, 1e-6));
      expect(result.toMarkdownSummary(), contains('**PASS**'));
    });

    test('passes when drop is within 0.5 percentage points (-0.49 pp)', () {
      final result = evaluateCoverageGate(
        label: 'Flutter',
        baseLcov: _lcovWithCounts(hit: 8690, found: 10000),
        currentLcov: _lcovWithCounts(hit: 8641, found: 10000),
      );

      expect(result.passed, isTrue);
      expect(result.dropPoints, closeTo(0.49, 1e-6));
    });

    test('passes at exact 0.50 percentage point boundary (IEEE-754 safe)', () {
      final result = evaluateCoverageGate(
        label: 'Flutter',
        basePercent: 86.8,
        currentLcov: _lcovWithCounts(hit: 863, found: 1000),
      );

      expect(result.passed, isTrue);
      expect(result.dropPoints, closeTo(0.5, 1e-6));
    });

    test('fails when drop exceeds 0.5 percentage points (-0.51 pp)', () {
      final result = evaluateCoverageGate(
        label: 'Flutter',
        baseLcov: _lcovWithCounts(hit: 8690, found: 10000),
        currentLcov: _lcovWithCounts(hit: 8639, found: 10000),
      );

      expect(result.passed, isFalse);
      expect(result.dropPoints, closeTo(0.51, 1e-6));
      expect(result.toMarkdownSummary(), contains('**FAIL**'));
    });

    test('gates Functions Vitest LCOV with identical 0.5 pp rule', () {
      final passResult = evaluateCoverageGate(
        label: 'Functions',
        baseLcov: _lcovWithCounts(
          hit: 369,
          found: 1000,
          file: 'src/core/money.ts',
        ),
        currentLcov: _lcovWithCounts(
          hit: 365,
          found: 1000,
          file: 'src/core/money.ts',
        ),
      );
      expect(passResult.passed, isTrue);

      final failResult = evaluateCoverageGate(
        label: 'Functions',
        baseLcov: _lcovWithCounts(
          hit: 369,
          found: 1000,
          file: 'src/core/money.ts',
        ),
        currentLcov: _lcovWithCounts(
          hit: 363,
          found: 1000,
          file: 'src/core/money.ts',
        ),
      );
      expect(failResult.passed, isFalse);
    });

    test('excludes *.g.dart and *.freezed.dart when filterGenerated=true', () {
      const currentLcov = '''
SF:lib/core/money/money_math.dart
LF:100
LH:90
end_of_record
SF:lib/core/database/app_database.g.dart
LF:1000
LH:0
end_of_record
SF:lib/features/sales/domain/sale.freezed.dart
LF:500
LH:0
end_of_record
''';

      final result = evaluateCoverageGate(
        label: 'Flutter',
        basePercent: 90,
        currentLcov: currentLcov,
        filterGenerated: true,
      );

      expect(result.passed, isTrue);
      expect(result.currentTotals.filteredOutCount, 2);
      expect(result.currentTotals.linesFound, 100);
      expect(result.currentTotals.linesHit, 90);
    });

    test('throws FormatException on empty LCOV', () {
      expect(
        () => evaluateCoverageGate(
          label: 'Flutter',
          basePercent: 86.9,
          currentLcov: '',
        ),
        throwsFormatException,
      );
    });
  });
}
