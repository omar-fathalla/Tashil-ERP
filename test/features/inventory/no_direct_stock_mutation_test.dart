import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Architecture invariant test (`Step 09 AC #3`, `AGENTS.md` Rule #8):
/// "No code path changes stock without a document."
///
/// Scans every non-generated Dart file under `lib/` and verifies:
/// 1. Only `lib/core/database/document_committer.dart` inserts into
///    `localStockMovements` (and only `lib/core/sync/pull_worker.dart` compacts
///    folded rows).
/// 2. Only `lib/core/sync/pull_worker.dart` writes to `stockSnapshot`.
/// 3. No `currentStock` column/identifier exists on the `Products` table.
void main() {
  group('Step 09 AC #3: No direct stock mutation without a document', () {
    final libDir = Directory('lib');

    Iterable<File> dartSourceFiles() {
      return libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where(
            (f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'),
          );
    }

    test('only DocumentCommitter inserts into local_stock_movements', () {
      final writePattern = RegExp(
        r'(\.into\([^)]*localStockMovements|\.update\([^)]*localStockMovements|INSERT\s+INTO\s+local_stock_movements|UPDATE\s+local_stock_movements)',
        caseSensitive: false,
      );
      final violations = <String>[];

      for (final file in dartSourceFiles()) {
        final normalizedPath = file.path.replaceAll(r'\', '/');
        if (normalizedPath == 'lib/core/database/document_committer.dart') {
          continue;
        }
        final content = file.readAsStringSync();
        if (writePattern.hasMatch(content)) {
          violations.add(normalizedPath);
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Only DocumentCommitter may insert into local_stock_movements '
            '(AGENTS.md Rule #8, Step 09 AC #3). Violations: $violations',
      );
    });

    test('only PullWorker writes to stock_snapshot', () {
      final writePattern = RegExp(
        r'(\.into\([^)]*stockSnapshot|\.update\([^)]*stockSnapshot|\.delete\([^)]*stockSnapshot|INSERT\s+INTO\s+stock_snapshot|UPDATE\s+stock_snapshot)',
        caseSensitive: false,
      );
      final violations = <String>[];

      for (final file in dartSourceFiles()) {
        final normalizedPath = file.path.replaceAll(r'\', '/');
        if (normalizedPath == 'lib/core/sync/pull_worker.dart') {
          continue;
        }
        final content = file.readAsStringSync();
        if (writePattern.hasMatch(content)) {
          violations.add(normalizedPath);
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Only PullWorker may write server-projected stock_snapshot rows. '
            'Violations: $violations',
      );
    });

    test('Products table has no currentStock column', () {
      final productsTable = File(
        'lib/core/database/tables/products_tables.dart',
      ).readAsStringSync();
      expect(
        RegExp(r'\bcurrentStock\b|\bcurrent_stock\b').hasMatch(productsTable),
        isFalse,
        reason: 'Products must never carry a mutable currentStock column.',
      );
    });
  });
}
