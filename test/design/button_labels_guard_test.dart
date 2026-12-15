import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tashil_erp/core/design/app_localizations.dart';
import 'package:tashil_erp/core/design/app_theme.dart';
import 'package:tashil_erp/core/design/tokens.dart';
import 'package:tashil_erp/core/design/widgets/button_group.dart';
import 'package:tashil_erp/features/inventory/presentation/inventory_operations_screen.dart';
import 'package:tashil_erp/features/inventory/presentation/stock_alerts_provider.dart';

const _buttonWidgets = <String>{
  'FilledButton',
  'ElevatedButton',
  'OutlinedButton',
  'TextButton',
  'FloatingActionButton',
  'ButtonSegment',
  'ButtonGroupItem',
  'SnackBarAction',
  'AdaptiveFab',
};

Future<void> _loadBundledCairo() async {
  final loader = FontLoader('Cairo')
    ..addFont(rootBundle.load('assets/fonts/cairo/Cairo-Variable.ttf'));
  await loader.load();
}

int _findBalancedEnd(String source, int openIndex) {
  var depth = 0;
  var inSingle = false;
  var inDouble = false;
  var escaped = false;
  for (var i = openIndex; i < source.length; i++) {
    final ch = source[i];
    if (escaped) {
      escaped = false;
    } else if (ch == r'\' && (inSingle || inDouble)) {
      escaped = true;
    } else if (inSingle) {
      if (ch == "'") inSingle = false;
    } else if (inDouble) {
      if (ch == '"') inDouble = false;
    } else {
      if (ch == "'") {
        inSingle = true;
      } else if (ch == '"') {
        inDouble = true;
      } else if (ch == '(') {
        depth++;
      } else if (ch == ')') {
        depth--;
        if (depth == 0) return i;
      }
    }
  }
  return -1;
}

String _splitFirstArg(String source) {
  var depth = 0;
  var inSingle = false;
  var inDouble = false;
  var escaped = false;
  for (var i = 0; i < source.length; i++) {
    final ch = source[i];
    if (escaped) {
      escaped = false;
    } else if (ch == r'\' && (inSingle || inDouble)) {
      escaped = true;
    } else if (inSingle) {
      if (ch == "'") inSingle = false;
    } else if (inDouble) {
      if (ch == '"') inDouble = false;
    } else {
      if (ch == "'") {
        inSingle = true;
      } else if (ch == '"') {
        inDouble = true;
      } else if (ch == '(' || ch == '[' || ch == '{') {
        depth++;
      } else if (ch == ')' || ch == ']' || ch == '}') {
        depth--;
      } else if (ch == ',' && depth == 0) {
        return source.substring(0, i);
      }
    }
  }
  return source;
}

String? _extractNamedArg(String args, String name) {
  var depth = 0;
  var inSingle = false;
  var inDouble = false;
  var escaped = false;
  final prefix = '$name:';
  for (var i = 0; i < args.length; i++) {
    final ch = args[i];
    if (escaped) {
      escaped = false;
    } else if (ch == r'\' && (inSingle || inDouble)) {
      escaped = true;
    } else if (inSingle) {
      if (ch == "'") inSingle = false;
    } else if (inDouble) {
      if (ch == '"') inDouble = false;
    } else {
      if (ch == "'") {
        inSingle = true;
      } else if (ch == '"') {
        inDouble = true;
      } else if (ch == '(' || ch == '[' || ch == '{') {
        depth++;
      } else if (ch == ')' || ch == ']' || ch == '}') {
        depth--;
      } else if (depth == 0 && args.startsWith(prefix, i)) {
        final prevOk = i == 0 || !RegExp('[A-Za-z0-9_]').hasMatch(args[i - 1]);
        if (prevOk) {
          return _splitFirstArg(args.substring(i + prefix.length));
        }
      }
    }
  }
  return null;
}

List<String> _extractLiteralBranches(String expr) {
  final stripped = expr.replaceAll(RegExp(r'//[^\n]*'), '');
  final runRegex = RegExp(
    r'''(?:'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*")(?:\s*(?:'(?:\\.|[^'\\])*'|"(?:\\.|[^"\\])*"))*''',
  );
  final pieceRegex = RegExp(r'''(?:'((?:\\.|[^'\\])*)'|"((?:\\.|[^"\\])*)")''');
  final results = <String>[];
  for (final match in runRegex.allMatches(stripped)) {
    final buffer = StringBuffer();
    for (final piece in pieceRegex.allMatches(match.group(0)!)) {
      buffer.write(piece.group(1) ?? piece.group(2) ?? '');
    }
    final joined = buffer.toString();
    if (joined.isNotEmpty) results.add(joined);
  }
  return results;
}

int _wordCount(String raw) {
  final normalized = raw
      .replaceAll(RegExp(r'\$\{[^}]+\}|\$[A-Za-z_]\w*'), 'X')
      .replaceAll(RegExp(r'\{\{[^}]+\}\}'), 'X')
      .trim();
  if (normalized.isEmpty) return 0;
  return normalized.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).length;
}

bool _hasNewline(String raw) => raw.contains(r'\n') || raw.contains('\n');

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadBundledCairo();
  });

  group('Button label UI rule guard (TAS2-115)', () {
    test('every Flutter button label across lib/ is 1-2 words and single-line', () {
      final libDir = Directory('lib');
      expect(libDir.existsSync(), isTrue);

      final widgetCallRegex = RegExp(
        r'\b('
        '${_buttonWidgets.join('|')}'
        r')(?:\.(\w+))?(?:\s*<[^>]+>)?\s*\(',
      );
      final textCallRegex = RegExp(r'\bText\s*\(');
      final helperActionRegex = RegExp(
        r'\b(showChoiceDialog|showTashilSnackBar)(?:\s*<[^>]+>)?\s*\(',
      );

      final violations = <String>[];

      final files =
          libDir
              .listSync(recursive: true)
              .whereType<File>()
              .where(
                (f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'),
              )
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));

      for (final file in files) {
        final content = file.readAsStringSync();

        for (final match in widgetCallRegex.allMatches(content)) {
          final widget = match.group(1)!;
          final ctor = match.group(2);
          if (widget == 'FloatingActionButton' && ctor != 'extended') {
            continue;
          }
          if (ctor == 'styleFrom') continue;

          final end = _findBalancedEnd(content, match.end - 1);
          if (end == -1) continue;
          final args = content.substring(match.end, end);
          final labelExpr =
              _extractNamedArg(args, 'label') ??
              _extractNamedArg(args, 'child');
          if (labelExpr == null) continue;

          final labels = <String>[];
          if (widget == 'ButtonGroupItem' ||
              widget == 'SnackBarAction' ||
              widget == 'AdaptiveFab') {
            labels.addAll(_extractLiteralBranches(labelExpr));
          } else if (textCallRegex.hasMatch(labelExpr)) {
            for (final tm in textCallRegex.allMatches(labelExpr)) {
              final tEnd = _findBalancedEnd(labelExpr, tm.end - 1);
              if (tEnd != -1) {
                final firstArg = _splitFirstArg(
                  labelExpr.substring(tm.end, tEnd),
                );
                labels.addAll(_extractLiteralBranches(firstArg));
              }
            }
          }

          final lineNo =
              '\n'.allMatches(content.substring(0, match.start)).length + 1;
          for (final label in labels) {
            final words = _wordCount(label);
            if (_hasNewline(label) || words > 2) {
              violations.add(
                '${file.path}:$lineNo [$widget] (${words}w): "$label"',
              );
            }
          }
        }

        for (final match in helperActionRegex.allMatches(content)) {
          final helper = match.group(1)!;
          final end = _findBalancedEnd(content, match.end - 1);
          if (end == -1) continue;
          final args = content.substring(match.end, end);
          final argName = helper == 'showChoiceDialog'
              ? 'confirmLabel'
              : 'actionLabel';
          final expr = _extractNamedArg(args, argName);
          if (expr == null) continue;
          final lineNo =
              '\n'.allMatches(content.substring(0, match.start)).length + 1;
          for (final label in _extractLiteralBranches(expr)) {
            final words = _wordCount(label);
            if (_hasNewline(label) || words > 2) {
              violations.add(
                '${file.path}:$lineNo [$helper.$argName] (${words}w): "$label"',
              );
            }
          }
        }
      }

      // Also check enum labels rendered inside ButtonGroup tabs.
      for (final tab in InventoryOpsTab.values) {
        expect(
          _wordCount(tab.labelAr),
          lessThanOrEqualTo(2),
          reason: 'InventoryOpsTab.${tab.name}: "${tab.labelAr}"',
        );
      }
      for (final tab in StockAlertsTab.values) {
        // Rendered as "${tab.labelAr} (N)" -> tab label itself must be 1 word.
        expect(
          _wordCount('${tab.labelAr} (99)'),
          lessThanOrEqualTo(2),
          reason:
              'StockAlertsTab.${tab.name} with count: "${tab.labelAr} (99)"',
        );
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Button labels must be 1-2 words with no newlines:\n'
            '${violations.join('\n')}',
      );
    });

    test('every Angular Material button label in admin/src/ is 1-2 words and '
        'single-line', () {
      final adminSrc = Directory('admin/src');
      if (!adminSrc.existsSync()) return;

      final buttonTagRegex = RegExp(
        r'<(button|a)\b([^>]*)>([\s\S]*?)</\1>',
        multiLine: true,
      );
      final matBtnAttrRegex = RegExp(
        'mat-(?:flat-|raised-|stroked-|fab|extended-fab|mini-fab)?button'
        '|matButton',
      );
      final violations = <String>[];

      final htmlFiles =
          adminSrc
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.html'))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));

      for (final file in htmlFiles) {
        final content = file.readAsStringSync();
        for (final match in buttonTagRegex.allMatches(content)) {
          final attrs = match.group(2)!;
          final body = match.group(3)!;
          if (!matBtnAttrRegex.hasMatch(attrs)) continue;
          if (attrs.contains('mat-icon-button')) continue;

          final lineNo =
              '\n'.allMatches(content.substring(0, match.start)).length + 1;
          final cleaned = body
              .replaceAll(RegExp(r'<mat-icon\b[^>]*>[\s\S]*?</mat-icon>'), '')
              .replaceAll(
                RegExp(r'<mat-spinner\b[^>]*>[\s\S]*?</mat-spinner>'),
                '',
              )
              .replaceAll(RegExp(r'<mat-spinner\b[^>]*/>'), '');

          final branches = cleaned.split(
            RegExp(r'@[a-z]+\s*(?:\([^)]*(?:\([^)]*\)[^)]*)*\))?\s*\{|\}'),
          );
          for (final branch in branches) {
            final textOnly = branch.replaceAll(RegExp('<[^>]+>'), ' ');
            if (textOnly.contains('{{') && textOnly.contains("'")) {
              // Inspect each string literal option inside ternary expressions.
              final normalizedExpr = textOnly.replaceAll(
                RegExp(r"\+\s*[^?:'}]+\s*\+\s*'\)'"),
                'X)',
              );
              for (final strMatch in RegExp(
                "'([^']+)'",
              ).allMatches(normalizedExpr)) {
                final candidate = strMatch.group(1)!.trim();
                final words = _wordCount(candidate);
                if (words > 2) {
                  violations.add(
                    '${file.path}:$lineNo (${words}w): "$candidate"',
                  );
                }
              }
            } else {
              final collapsed = textOnly
                  .replaceAll(RegExp(r'\{\{[^}]+\}\}'), 'X')
                  .replaceAll(RegExp(r'\s+'), ' ')
                  .trim();
              if (collapsed.isEmpty) continue;
              final words = _wordCount(collapsed);
              if (words > 2) {
                violations.add(
                  '${file.path}:$lineNo (${words}w): "$collapsed"',
                );
              }
            }
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Admin button labels must be 1-2 words:\n${violations.join('\n')}',
      );
    });

    testWidgets(
      'TashilTheme enforces single-line non-wrapping labels on all Material '
      'buttons at 720x1600 (360dp RTL)',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        const longStressText =
            'نص طويل جداً لاختبار عدم الالتفاف على سطرين أبداً داخل الأزرار';

        await tester.pumpWidget(
          MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(TashilSpacing.page),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.sm,
                  children: [
                    FilledButton(
                      onPressed: () {},
                      child: const Text(longStressText),
                    ),
                    ElevatedButton(
                      onPressed: () {},
                      child: const Text(longStressText),
                    ),
                    OutlinedButton(
                      onPressed: () {},
                      child: const Text(longStressText),
                    ),
                    TextButton(
                      onPressed: () {},
                      child: const Text(longStressText),
                    ),
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment(
                          value: 0,
                          label: Text(
                            longStressText,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: Text(
                            'خيار',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      selected: const {0},
                      onSelectionChanged: (_) {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final labelTexts = find.text(longStressText);
        expect(labelTexts, findsNWidgets(5));
        for (final element in labelTexts.evaluate()) {
          final rp = tester.renderObject<RenderParagraph>(
            find.descendant(
              of: find.byElementPredicate((e) => e == element),
              matching: find.byType(RichText),
            ),
          );
          expect(rp.maxLines, equals(1));
          expect(rp.softWrap, isFalse);
          expect(rp.overflow, equals(TextOverflow.ellipsis));
          expect(rp.size.height, lessThan(32));
        }
      },
    );

    testWidgets(
      'InventoryOperations and SyncInspector ButtonGroup tabs render on a '
      'single line without ellipsis truncation at 720x1600 (360dp RTL)',
      (tester) async {
        tester.view.physicalSize = const Size(720, 1600);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MaterialApp(
            locale: TashilLocale.arabic,
            supportedLocales: TashilLocale.supported,
            localizationsDelegates: TashilLocale.delegates,
            theme: TashilTheme.light(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(TashilSpacing.page),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: TashilSpacing.md,
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ButtonGroup<InventoryOpsTab>(
                        key: const Key('check_inventory_tabs'),
                        variant: ButtonGroupVariant.connected,
                        size: ButtonGroupSize.xs,
                        selected: const {InventoryOpsTab.opening},
                        onSelectionChanged: (_) {},
                        items: [
                          for (final tab in InventoryOpsTab.values)
                            ButtonGroupItem<InventoryOpsTab>(
                              value: tab,
                              label: tab.labelAr,
                            ),
                        ],
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ButtonGroup<int>(
                        key: const Key('check_sync_tabs'),
                        variant: ButtonGroupVariant.connected,
                        size: ButtonGroupSize.xs,
                        selected: const {3},
                        onSelectionChanged: (_) {},
                        items: const [
                          ButtonGroupItem(value: 0, label: 'الكل (12)'),
                          ButtonGroupItem(value: 1, label: 'معلق (3)'),
                          ButtonGroupItem(value: 2, label: 'تمت (8)'),
                          ButtonGroupItem(value: 3, label: 'موقوف (1)'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        for (final groupKey in const [
          Key('check_inventory_tabs'),
          Key('check_sync_tabs'),
        ]) {
          final texts = find.descendant(
            of: find.byKey(groupKey),
            matching: find.byType(Text),
          );
          for (final element in texts.evaluate()) {
            final rp = tester.renderObject<RenderParagraph>(
              find.descendant(
                of: find.byElementPredicate((e) => e == element),
                matching: find.byType(RichText),
              ),
            );
            expect(
              rp.didExceedMaxLines,
              isFalse,
              reason:
                  'Tab label truncated with ellipsis at 360dp: '
                  '"${rp.text.toPlainText()}"',
            );
          }
        }
      },
    );
  });
}
