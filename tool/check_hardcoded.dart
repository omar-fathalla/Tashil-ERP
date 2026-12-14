import 'dart:io';

/// Hard-coded design token guard (`AGENTS.md` rule 13 / `TAS2-88`).
///
/// Scans `lib/` recursively (excluding `lib/core/design/` and generated
/// `*.g.dart` files) and fails with exit code 1 if any raw `Color(0x...)` or
/// `TextStyle(...fontFamily: ...)` / `fontFamily:` override appears outside the
/// design-system layer.
///
/// Usage:
///   dart run tool/check_hardcoded.dart [path-to-lib-dir]
final RegExp hardcodedColorPattern = RegExp(
  r'\bColor\s*\(\s*0[xX]|\bColor\.from(?:ARGB|RGBO)\s*\(',
);
final RegExp hardcodedFontFamilyPattern = RegExp(
  r'\bTextStyle\s*\([^)]*\bfontFamily\s*:|\bfontFamily\s*:',
);

class HardcodedTokenViolation {
  const HardcodedTokenViolation({
    required this.filePath,
    required this.lineNumber,
    required this.rule,
    required this.lineText,
  });

  final String filePath;
  final int lineNumber;
  final String rule;
  final String lineText;

  @override
  String toString() => '$filePath:$lineNumber: [$rule] ${lineText.trim()}';
}

/// Scans [libDir] for hard-coded color literals and font-family overrides
/// outside `<libDir>/core/design/`.
List<HardcodedTokenViolation> scanHardcodedTokens(Directory libDir) {
  if (!libDir.existsSync()) return const [];

  final rootPath = _normalizePath(libDir.absolute.path);
  final designPrefix = '$rootPath/core/design/';
  final violations = <HardcodedTokenViolation>[];

  final files =
      libDir
          .listSync(recursive: true, followLinks: false)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  for (final file in files) {
    final absPath = _normalizePath(file.absolute.path);
    if (absPath.startsWith(designPrefix)) continue;

    final relative = absPath.startsWith('$rootPath/')
        ? 'lib/${absPath.substring(rootPath.length + 1)}'
        : absPath;

    final lines = file.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final codeOnly = _stripLineComment(line);
      if (codeOnly.trim().isEmpty) continue;

      if (hardcodedColorPattern.hasMatch(codeOnly)) {
        violations.add(
          HardcodedTokenViolation(
            filePath: relative,
            lineNumber: i + 1,
            rule: 'no-hardcoded-color',
            lineText: line,
          ),
        );
      }
      if (hardcodedFontFamilyPattern.hasMatch(codeOnly)) {
        violations.add(
          HardcodedTokenViolation(
            filePath: relative,
            lineNumber: i + 1,
            rule: 'no-hardcoded-font-family',
            lineText: line,
          ),
        );
      }
    }
  }

  return violations;
}

String _normalizePath(String path) => path.replaceAll(r'\', '/');

String _stripLineComment(String line) {
  String? quote;
  var escaped = false;
  for (var i = 0; i < line.length; i++) {
    final ch = line[i];
    if (quote != null) {
      if (escaped) {
        escaped = false;
      } else if (ch == r'\') {
        escaped = true;
      } else if (ch == quote) {
        quote = null;
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
    } else if (ch == '/' && i + 1 < line.length && line[i + 1] == '/') {
      return line.substring(0, i);
    }
  }
  return line;
}

void main(List<String> args) {
  final targetPath = args.isNotEmpty ? args.first : 'lib';
  final targetDir = Directory(targetPath);
  if (!targetDir.existsSync()) {
    stderr.writeln('Directory not found: $targetPath');
    exitCode = 2;
    return;
  }

  final violations = scanHardcodedTokens(targetDir);
  if (violations.isEmpty) {
    stdout.writeln(
      'check_hardcoded: 0 violations found outside lib/core/design/.',
    );
    return;
  }

  stderr.writeln(
    'check_hardcoded: found ${violations.length} violation(s) outside '
    'lib/core/design/ (AGENTS.md rule 13):',
  );
  for (final v in violations) {
    stderr.writeln('  $v');
  }
  exitCode = 1;
}
