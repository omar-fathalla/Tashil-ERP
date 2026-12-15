import 'package:flutter_test/flutter_test.dart';

import '../../tool/coverage_summary.dart';

void main() {
  group('coverage_summary (TAS2-96)', () {
    test('excludes *.g.dart and *.freezed.dart files from LCOV output', () {
      const sampleLcov = '''
SF:lib/core/money/money_math.dart
DA:1,5
DA:2,0
LF:2
LH:1
end_of_record
SF:lib/core/database/app_database.g.dart
DA:10,0
DA:11,0
LF:2
LH:0
end_of_record
SF:lib/features/sales/domain/sale.freezed.dart
DA:1,1
LF:1
LH:1
end_of_record
SF:lib/core/database/app_database.dart
DA:1,3
DA:2,3
LF:2
LH:2
end_of_record
''';

      final report = buildCoverageReport(sampleLcov);

      expect(report.filteredOutCount, 2);
      expect(report.keptRecords.map((r) => r.sourceFile).toList(), [
        'lib/core/money/money_math.dart',
        'lib/core/database/app_database.dart',
      ]);

      final filteredLcov = report.toFilteredLcov();
      expect(filteredLcov, contains('SF:lib/core/money/money_math.dart'));
      expect(filteredLcov, contains('SF:lib/core/database/app_database.dart'));
      expect(filteredLcov, isNot(contains('.g.dart')));
      expect(filteredLcov, isNot(contains('.freezed.dart')));
    });

    test('computes per-folder breakdown including empty tracked folders', () {
      const sampleLcov = '''
SF:/Users/dev/Tashil-ERP/lib/core/money/money_math.dart
DA:1,4
DA:2,4
LF:2
LH:2
end_of_record
SF:lib/core/design/tokens.dart
DA:1,2
DA:2,0
DA:3,0
DA:4,2
LF:4
LH:2
end_of_record
SF:lib/features/sales/data/sales_service.dart
DA:1,1
DA:2,1
DA:3,0
LF:3
LH:2
end_of_record
SF:lib/main.dart
DA:1,0
LF:1
LH:0
end_of_record
''';

      final report = buildCoverageReport(sampleLcov);
      final byFolder = {for (final s in report.folderStats) s.folder: s};

      expect(byFolder['lib/core/money']?.linesHit, 2);
      expect(byFolder['lib/core/money']?.linesFound, 2);
      expect(byFolder['lib/core/money']?.formattedPercent, '100.0%');

      expect(byFolder['lib/core/sync']?.files, 0);
      expect(byFolder['lib/core/sync']?.formattedPercent, 'n/a');

      expect(byFolder['lib/core/database']?.files, 0);
      expect(byFolder['lib/core/database']?.formattedPercent, 'n/a');

      expect(byFolder['lib/features']?.linesHit, 2);
      expect(byFolder['lib/features']?.linesFound, 3);
      expect(byFolder['lib/features']?.formattedPercent, '66.7%');

      expect(byFolder['lib/core/design']?.linesHit, 2);
      expect(byFolder['lib/core/design']?.linesFound, 4);
      expect(byFolder['lib/core/design']?.formattedPercent, '50.0%');

      expect(report.otherStat.files, 1);
      expect(report.otherStat.linesFound, 1);
      expect(report.otherStat.linesHit, 0);

      expect(report.totalStat.files, 4);
      expect(report.totalStat.linesHit, 6);
      expect(report.totalStat.linesFound, 10);
      expect(report.totalStat.formattedPercent, '60.0%');

      final md = report.toMarkdownSummary();
      expect(md, contains('`lib/core/money`'));
      expect(md, contains('`lib/core/sync`'));
      expect(md, contains('`lib/core/database`'));
      expect(md, contains('`lib/features`'));
      expect(md, contains('`lib/core/design`'));
      expect(md, contains('**60.0%**'));
    });

    test('falls back to counting DA lines when LF/LH headers are absent', () {
      const sampleLcov = r'''
SF:lib\core\sync\outbox.dart
DA:10,3
DA:11,0
DA:12,1
end_of_record
''';

      final report = buildCoverageReport(sampleLcov);
      final syncStat = report.folderStats.firstWhere(
        (s) => s.folder == 'lib/core/sync',
      );
      expect(syncStat.files, 1);
      expect(syncStat.linesFound, 3);
      expect(syncStat.linesHit, 2);
      expect(syncStat.formattedPercent, '66.7%');
    });

    test('matches last /lib/ segment when checkout path contains /lib/', () {
      const sampleLcov = '''
SF:/home/lib/workspace/Tashil-ERP/lib/core/money/money_math.dart
DA:1,1
LF:1
LH:1
end_of_record
''';

      final report = buildCoverageReport(sampleLcov);
      final moneyStat = report.folderStats.firstWhere(
        (s) => s.folder == 'lib/core/money',
      );
      expect(moneyStat.files, 1);
      expect(moneyStat.linesHit, 1);
      expect(moneyStat.linesFound, 1);
      expect(report.otherStat.files, 0);
    });
  });
}
