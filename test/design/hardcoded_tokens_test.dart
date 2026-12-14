import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/check_hardcoded.dart';

void main() {
  group(
    'Hard-coded design token guard (tool/check_hardcoded.dart / TAS2-88)',
    () {
      test('repository lib/ has zero hard-coded Color(0x or fontFamily outside lib/core/design/', () {
        final violations = scanHardcodedTokens(Directory('lib'));
        expect(
          violations,
          isEmpty,
          reason: violations.map((v) => v.toString()).join('\n'),
        );
      });

      test('fails when Color(0x appears outside lib/core/design/', () {
        final tmp = Directory.systemTemp.createTempSync(
          'tashil_hardcoded_color_',
        );
        addTearDown(() => tmp.deleteSync(recursive: true));

        final featureDir = Directory('${tmp.path}/features/pos')
          ..createSync(recursive: true);
        File('${featureDir.path}/bad_widget.dart').writeAsStringSync('''
import 'package:material_ui/material_ui.dart';
final bad = Container(color: const Color(0xFF123456));
''');

        final violations = scanHardcodedTokens(tmp);
        expect(violations, hasLength(1));
        expect(violations.single.rule, 'no-hardcoded-color');
        expect(violations.single.lineNumber, 2);
      });

      test('catches Color.fromARGB/fromRGBO and does not hide violations after URL strings', () {
        final tmp = Directory.systemTemp.createTempSync(
          'tashil_hardcoded_argb_url_',
        );
        addTearDown(() => tmp.deleteSync(recursive: true));

        final featureDir = Directory('${tmp.path}/features/pos')
          ..createSync(recursive: true);
        File('${featureDir.path}/tricky.dart').writeAsStringSync('''
const docsUrl = 'https://example.com'; final a = Color(0xFF112233);
final b = Color.fromARGB(255, 10, 20, 30);
final c = Color.fromRGBO(10, 20, 30, 1);
''');

        final violations = scanHardcodedTokens(tmp);
        expect(violations, hasLength(3));
        expect(violations.map((v) => v.lineNumber), equals([1, 2, 3]));
      });

      test(
        'fails when TextStyle(fontFamily appears outside lib/core/design/',
        () {
          final tmp = Directory.systemTemp.createTempSync(
            'tashil_hardcoded_font_',
          );
          addTearDown(() => tmp.deleteSync(recursive: true));

          final featureDir = Directory('${tmp.path}/features/pos')
            ..createSync(recursive: true);
          File('${featureDir.path}/bad_font.dart').writeAsStringSync('''
import 'package:material_ui/material_ui.dart';
const style = TextStyle(fontFamily: 'Roboto');
''');

          final violations = scanHardcodedTokens(tmp);
          expect(violations, hasLength(1));
          expect(violations.single.rule, 'no-hardcoded-font-family');
          expect(violations.single.lineNumber, 2);
        },
      );

      test('permits Color(0x and fontFamily inside lib/core/design/ and ignores comments', () {
        final tmp = Directory.systemTemp.createTempSync(
          'tashil_design_allowed_',
        );
        addTearDown(() => tmp.deleteSync(recursive: true));

        final designDir = Directory('${tmp.path}/core/design')
          ..createSync(recursive: true);
        File('${designDir.path}/tokens.dart').writeAsStringSync('''
const seed = Color(0xFF0B6E4F);
const style = TextStyle(fontFamily: 'Cairo');
''');

        final featureDir = Directory('${tmp.path}/features/pos')
          ..createSync(recursive: true);
        File('${featureDir.path}/good_widget.dart').writeAsStringSync('''
// Never use Color(0xFF000000) or TextStyle(fontFamily: 'Arial') here.
const ok = 'clean';
''');

        expect(scanHardcodedTokens(tmp), isEmpty);
      });
    },
  );
}
