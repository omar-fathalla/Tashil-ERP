import 'dart:io';

/// Filters generated Dart files (`*.g.dart`, `*.freezed.dart`) from an LCOV
/// report and prints a per-folder coverage summary (`TAS2-96`).
///
/// Report-only (no threshold gate): exits `0` on valid LCOV input and `2` on
/// missing/invalid CLI arguments.
///
/// Usage:
///   dart run tool/coverage_summary.dart [path/to/lcov.info] \
///     [--output path/to/filtered.lcov.info] \
///     [--filter-in-place] \
///     [--summary-md path/to/summary.md]
const List<String> kTrackedFolders = <String>[
  'lib/core/money',
  'lib/core/sync',
  'lib/core/database',
  'lib/features',
  'lib/core/design',
];

class LcovFileRecord {
  const new({
    required this.sourceFile,
    required this.linesFound,
    required this.linesHit,
    required this.rawLines,
  });

  final String sourceFile;
  final int linesFound;
  final int linesHit;
  final List<String> rawLines;
}

class FolderCoverageStat {
  const new({
    required this.folder,
    required this.files,
    required this.linesFound,
    required this.linesHit,
  });

  final String folder;
  final int files;
  final int linesFound;
  final int linesHit;

  double? get percent => linesFound == 0 ? null : (linesHit / linesFound) * 100;

  String get formattedPercent {
    final pct = percent;
    if (pct == null) return 'n/a';
    return '${pct.toStringAsFixed(1)}%';
  }
}

class CoverageReport {
  const new({
    required this.keptRecords,
    required this.filteredOutCount,
    required this.folderStats,
    required this.otherStat,
    required this.totalStat,
  });

  final List<LcovFileRecord> keptRecords;
  final int filteredOutCount;
  final List<FolderCoverageStat> folderStats;
  final FolderCoverageStat otherStat;
  final FolderCoverageStat totalStat;

  String toFilteredLcov() {
    if (keptRecords.isEmpty) return '';
    final buffer = StringBuffer();
    for (final record in keptRecords) {
      record.rawLines.forEach(buffer.writeln);
    }
    return buffer.toString();
  }

  String toMarkdownSummary() {
    final filesLine =
        '- **Files included:** ${keptRecords.length} '
        '(excluded $filteredOutCount generated `*.g.dart` / `*.freezed.dart` '
        'file(s))';
    final totalLine =
        '- **Total line coverage:** '
        '${totalStat.linesHit}/${totalStat.linesFound} '
        '(${totalStat.formattedPercent})';
    final otherRow =
        '| `other (lib/)` | ${otherStat.files} | ${otherStat.linesHit} | '
        '${otherStat.linesFound} | ${otherStat.formattedPercent} |';
    final totalRow =
        '| **Total** | **${totalStat.files}** | **${totalStat.linesHit}** | '
        '**${totalStat.linesFound}** | **${totalStat.formattedPercent}** |';

    String formatRow(String label, FolderCoverageStat stat) =>
        '| `$label` | ${stat.files} | ${stat.linesHit} | '
        '${stat.linesFound} | ${stat.formattedPercent} |';

    final lines = <String>[
      '## Flutter Coverage Summary',
      '',
      filesLine,
      totalLine,
      '',
      '| Folder | Files | Lines Hit | Lines Found | Coverage |',
      '|---|---:|---:|---:|---:|',
      for (final stat in folderStats) formatRow(stat.folder, stat),
      if (otherStat.files > 0) otherRow,
      totalRow,
      '',
    ];
    return lines.join('\n');
  }
}

/// Returns `true` if [sourceFile] is a generated file excluded from coverage.
bool isExcludedGeneratedFile(String sourceFile) {
  final normalized = _normalizePath(sourceFile);
  return normalized.endsWith('.g.dart') || normalized.endsWith('.freezed.dart');
}

/// Parses an LCOV text payload into per-file [LcovFileRecord] entries.
List<LcovFileRecord> parseLcov(String content) {
  final records = <LcovFileRecord>[];
  var currentLines = <String>[];
  String? currentSf;
  int? lfFromHeader;
  int? lhFromHeader;
  var daTotal = 0;
  var daHit = 0;

  void flushRecord() {
    if (currentSf == null && currentLines.isEmpty) return;
    final sf = currentSf ?? '';
    records.add(
      LcovFileRecord(
        sourceFile: _normalizePath(sf),
        linesFound: lfFromHeader ?? daTotal,
        linesHit: lhFromHeader ?? daHit,
        rawLines: List<String>.unmodifiable(currentLines),
      ),
    );
    currentLines = <String>[];
    currentSf = null;
    lfFromHeader = null;
    lhFromHeader = null;
    daTotal = 0;
    daHit = 0;
  }

  for (final rawLine in content.split('\n')) {
    final line = rawLine.endsWith('\r')
        ? rawLine.substring(0, rawLine.length - 1)
        : rawLine;
    if (line.isEmpty && currentLines.isEmpty) continue;

    currentLines.add(line);
    if (line.startsWith('SF:')) {
      currentSf = line.substring(3).trim();
    } else if (line.startsWith('DA:')) {
      final parts = line.substring(3).split(',');
      if (parts.length >= 2) {
        daTotal += 1;
        final hits = int.tryParse(parts[1].trim()) ?? 0;
        if (hits > 0) daHit += 1;
      }
    } else if (line.startsWith('LF:')) {
      lfFromHeader = int.tryParse(line.substring(3).trim());
    } else if (line.startsWith('LH:')) {
      lhFromHeader = int.tryParse(line.substring(3).trim());
    } else if (line == 'end_of_record') {
      flushRecord();
    }
  }

  if (currentSf != null) {
    flushRecord();
  }

  return records;
}

/// Filters generated files and computes per-folder stats for [folders].
CoverageReport buildCoverageReport(
  String lcovContent, {
  List<String> folders = kTrackedFolders,
}) {
  final allRecords = parseLcov(lcovContent);
  final kept = <LcovFileRecord>[];
  var excluded = 0;

  for (final record in allRecords) {
    if (isExcludedGeneratedFile(record.sourceFile)) {
      excluded += 1;
    } else {
      kept.add(record);
    }
  }

  final filesByFolder = <String, int>{for (final f in folders) f: 0};
  final foundByFolder = <String, int>{for (final f in folders) f: 0};
  final hitByFolder = <String, int>{for (final f in folders) f: 0};

  var otherFiles = 0;
  var otherFound = 0;
  var otherHit = 0;
  var totalFound = 0;
  var totalHit = 0;

  for (final record in kept) {
    totalFound += record.linesFound;
    totalHit += record.linesHit;

    final matched = _matchFolder(record.sourceFile, folders);
    if (matched != null) {
      filesByFolder[matched] = (filesByFolder[matched] ?? 0) + 1;
      foundByFolder[matched] =
          (foundByFolder[matched] ?? 0) + record.linesFound;
      hitByFolder[matched] = (hitByFolder[matched] ?? 0) + record.linesHit;
    } else {
      otherFiles += 1;
      otherFound += record.linesFound;
      otherHit += record.linesHit;
    }
  }

  final folderStats = <FolderCoverageStat>[
    for (final folder in folders)
      FolderCoverageStat(
        folder: folder,
        files: filesByFolder[folder] ?? 0,
        linesFound: foundByFolder[folder] ?? 0,
        linesHit: hitByFolder[folder] ?? 0,
      ),
  ];

  return CoverageReport(
    keptRecords: kept,
    filteredOutCount: excluded,
    folderStats: folderStats,
    otherStat: FolderCoverageStat(
      folder: 'other (lib/)',
      files: otherFiles,
      linesFound: otherFound,
      linesHit: otherHit,
    ),
    totalStat: FolderCoverageStat(
      folder: 'Total',
      files: kept.length,
      linesFound: totalFound,
      linesHit: totalHit,
    ),
  );
}

String? _matchFolder(String sourceFile, List<String> folders) {
  final normalized = _normalizePath(sourceFile);
  final String relPath;
  if (normalized.startsWith('lib/')) {
    relPath = normalized;
  } else {
    final libIdx = normalized.lastIndexOf('/lib/');
    relPath = libIdx >= 0 ? normalized.substring(libIdx + 1) : normalized;
  }

  for (final folder in folders) {
    final prefix = folder.endsWith('/') ? folder : '$folder/';
    if (relPath.startsWith(prefix)) {
      return folder;
    }
  }
  return null;
}

String _normalizePath(String path) => path.replaceAll(r'\', '/');

void main(List<String> args) {
  var inputPath = 'coverage/lcov.info';
  String? outputPath;
  String? summaryMdPath;
  var filterInPlace = false;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--filter-in-place') {
      filterInPlace = true;
    } else if (arg == '--output' && i + 1 < args.length) {
      outputPath = args[++i];
    } else if (arg == '--summary-md' && i + 1 < args.length) {
      summaryMdPath = args[++i];
    } else if (!arg.startsWith('--')) {
      inputPath = arg;
    } else {
      stderr.writeln('Unknown or incomplete option: $arg');
      exitCode = 2;
      return;
    }
  }

  final inputFile = File(inputPath);
  if (!inputFile.existsSync()) {
    stderr.writeln('LCOV file not found: $inputPath');
    exitCode = 2;
    return;
  }

  final report = buildCoverageReport(inputFile.readAsStringSync());

  final effectiveOutput = outputPath ?? (filterInPlace ? inputPath : null);
  if (effectiveOutput != null) {
    final outFile = File(effectiveOutput);
    outFile.parent.createSync(recursive: true);
    outFile.writeAsStringSync(report.toFilteredLcov());
  }

  final markdown = report.toMarkdownSummary();
  stdout.write(markdown);

  if (summaryMdPath != null) {
    final mdFile = File(summaryMdPath);
    mdFile.parent.createSync(recursive: true);
    mdFile.writeAsStringSync(markdown);
  }

  final stepSummary = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (stepSummary != null && stepSummary.isNotEmpty) {
    File(stepSummary).writeAsStringSync('\n$markdown', mode: FileMode.append);
  }
}
