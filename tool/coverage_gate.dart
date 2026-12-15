import 'dart:io';

import 'coverage_summary.dart';

/// Blocking coverage diff gate for CI (`TAS2-97`).
///
/// Compares total line coverage from a PR LCOV file against the base branch
/// LCOV (or an explicit `--base-percent` fallback) and fails with exit code `1`
/// when coverage drops by strictly more than `--max-drop` percentage points
/// (default `0.5`).
///
/// Usage:
///   dart tool/coverage_gate.dart \
///     --label Flutter \
///     --current coverage/lcov.info \
///     --base base/lcov.info \
///     [--max-drop 0.5] \
///     [--filter-generated]
const double kDefaultMaxDropPoints = 0.5;
const double _kFloatEpsilon = 1e-9;

class LcovTotals {
  const new({
    required this.files,
    required this.linesFound,
    required this.linesHit,
    required this.filteredOutCount,
  });

  final int files;
  final int linesFound;
  final int linesHit;
  final int filteredOutCount;

  double get percent {
    if (linesFound == 0) {
      throw const FormatException(
        'LCOV contains 0 coverable lines (linesFound == 0).',
      );
    }
    return (linesHit / linesFound) * 100.0;
  }
}

class CoverageGateResult {
  const new({
    required this.label,
    required this.currentTotals,
    required this.baseTotals,
    required this.basePercent,
    required this.maxDropPoints,
  });

  final String label;
  final LcovTotals currentTotals;
  final LcovTotals? baseTotals;
  final double basePercent;
  final double maxDropPoints;

  double get currentPercent => currentTotals.percent;

  /// Positive means coverage improved; negative means coverage dropped.
  double get deltaPoints => currentPercent - basePercent;

  /// Positive means coverage dropped by this many percentage points.
  double get dropPoints => basePercent - currentPercent;

  /// Fails only when the drop is strictly greater than [maxDropPoints].
  bool get passed => dropPoints <= maxDropPoints + _kFloatEpsilon;

  String toMarkdownSummary() {
    final baseDetail = baseTotals != null
        ? '${basePercent.toStringAsFixed(2)}% '
              '(${baseTotals!.linesHit}/${baseTotals!.linesFound})'
        : '${basePercent.toStringAsFixed(2)}% (fallback baseline)';
    final currentDetail =
        '${currentPercent.toStringAsFixed(2)}% '
        '(${currentTotals.linesHit}/${currentTotals.linesFound})';
    final deltaSign = deltaPoints >= 0 ? '+' : '';
    final deltaStr = '$deltaSign${deltaPoints.toStringAsFixed(2)} pp';
    final verdict = passed ? 'PASS' : 'FAIL';

    final row =
        '| $label | $baseDetail | $currentDetail | $deltaStr | '
        '-${maxDropPoints.toStringAsFixed(2)} pp | **$verdict** |';

    return <String>[
      '### Coverage Diff Gate — $label',
      '',
      '| Suite | Base | PR | Delta | Max Drop | Result |',
      '|---|---|---|---:|---:|---|',
      row,
      '',
    ].join('\n');
  }
}

/// Computes total lines found/hit from [lcovContent].
LcovTotals computeLcovTotals(
  String lcovContent, {
  bool filterGenerated = false,
}) {
  final records = parseLcov(lcovContent);
  var files = 0;
  var linesFound = 0;
  var linesHit = 0;
  var filteredOut = 0;

  for (final record in records) {
    if (filterGenerated && isExcludedGeneratedFile(record.sourceFile)) {
      filteredOut += 1;
      continue;
    }
    files += 1;
    linesFound += record.linesFound;
    linesHit += record.linesHit;
  }

  return LcovTotals(
    files: files,
    linesFound: linesFound,
    linesHit: linesHit,
    filteredOutCount: filteredOut,
  );
}

/// Evaluates the coverage diff gate comparing [currentLcov] against either
/// [baseLcov] or [basePercent].
CoverageGateResult evaluateCoverageGate({
  required String label,
  required String currentLcov,
  String? baseLcov,
  double? basePercent,
  double maxDropPoints = kDefaultMaxDropPoints,
  bool filterGenerated = false,
}) {
  if (baseLcov == null && basePercent == null) {
    throw ArgumentError('Either baseLcov or basePercent must be provided.');
  }
  if (maxDropPoints < 0) {
    throw ArgumentError.value(maxDropPoints, 'maxDropPoints', 'Must be >= 0');
  }

  // Validate non-empty current LCOV immediately via cascade.
  final currentTotals = computeLcovTotals(
    currentLcov,
    filterGenerated: filterGenerated,
  )..percent;

  LcovTotals? parsedBase;
  final double effectiveBasePercent;
  if (baseLcov != null) {
    parsedBase = computeLcovTotals(baseLcov, filterGenerated: filterGenerated);
    effectiveBasePercent = parsedBase.percent;
  } else {
    effectiveBasePercent = basePercent!;
  }

  return CoverageGateResult(
    label: label,
    currentTotals: currentTotals,
    baseTotals: parsedBase,
    basePercent: effectiveBasePercent,
    maxDropPoints: maxDropPoints,
  );
}

void main(List<String> args) {
  var label = 'Coverage';
  String? currentPath;
  String? basePath;
  double? basePercent;
  var maxDrop = kDefaultMaxDropPoints;
  var filterGenerated = false;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--label' && i + 1 < args.length) {
      label = args[++i];
    } else if (arg == '--current' && i + 1 < args.length) {
      currentPath = args[++i];
    } else if (arg == '--base' && i + 1 < args.length) {
      basePath = args[++i];
    } else if (arg == '--base-percent' && i + 1 < args.length) {
      basePercent = double.tryParse(args[++i]);
      if (basePercent == null) {
        stderr.writeln('Invalid numeric value for --base-percent.');
        exitCode = 2;
        return;
      }
    } else if (arg == '--max-drop' && i + 1 < args.length) {
      final parsed = double.tryParse(args[++i]);
      if (parsed == null || parsed < 0) {
        stderr.writeln('Invalid numeric value for --max-drop (must be >= 0).');
        exitCode = 2;
        return;
      }
      maxDrop = parsed;
    } else if (arg == '--filter-generated') {
      filterGenerated = true;
    } else {
      stderr.writeln('Unknown or incomplete option: $arg');
      exitCode = 2;
      return;
    }
  }

  if (currentPath == null) {
    stderr.writeln('Missing required option: --current <path/to/lcov.info>');
    exitCode = 2;
    return;
  }
  if (basePath == null && basePercent == null) {
    stderr.writeln(
      'Missing baseline: provide --base <path/to/lcov.info> or '
      '--base-percent <number>.',
    );
    exitCode = 2;
    return;
  }

  final currentFile = File(currentPath);
  if (!currentFile.existsSync()) {
    stderr.writeln('Current LCOV file not found: $currentPath');
    exitCode = 2;
    return;
  }

  String? baseContent;
  if (basePath != null) {
    final baseFile = File(basePath);
    if (!baseFile.existsSync()) {
      stderr.writeln('Base LCOV file not found: $basePath');
      exitCode = 2;
      return;
    }
    baseContent = baseFile.readAsStringSync();
  }

  final CoverageGateResult result;
  try {
    result = evaluateCoverageGate(
      label: label,
      currentLcov: currentFile.readAsStringSync(),
      baseLcov: baseContent,
      basePercent: basePercent,
      maxDropPoints: maxDrop,
      filterGenerated: filterGenerated,
    );
  } on FormatException catch (err) {
    stderr.writeln('Coverage gate error ($label): ${err.message}');
    exitCode = 2;
    return;
  }

  final markdown = result.toMarkdownSummary();
  stdout.write(markdown);

  final stepSummary = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (stepSummary != null && stepSummary.isNotEmpty) {
    File(stepSummary).writeAsStringSync('\n$markdown', mode: FileMode.append);
  }

  if (!result.passed) {
    stderr.writeln(
      'COVERAGE GATE FAILED ($label): coverage dropped by '
      '${result.dropPoints.toStringAsFixed(2)} percentage points '
      '(base ${result.basePercent.toStringAsFixed(2)}% -> '
      'PR ${result.currentPercent.toStringAsFixed(2)}%, '
      'max allowed drop ${result.maxDropPoints.toStringAsFixed(2)} pp).',
    );
    exitCode = 1;
  }
}
