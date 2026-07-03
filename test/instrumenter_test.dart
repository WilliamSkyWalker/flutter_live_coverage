import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_live_coverage/src/instrumenter/dart_parser.dart';
import 'package:flutter_live_coverage/src/instrumenter/code_instrumenter.dart';
import 'package:flutter_live_coverage/src/instrumenter/project_instrumenter.dart';

/// Instrument [source] and return the parse result plus instrumented output
({ParseResult parse, String output}) instrumentSource(String source,
    {String fileId = 'fid'}) {
  final parse = DartFileParser.parseFile('test.dart', source);
  final output = CodeInstrumenter(fileId).instrument(source, parse);
  return (parse: parse, output: output);
}

void main() {
  group('ExecutableLineVisitor - braceless control flow bodies', () {
    test('braceless while body is wrapped in braces, not line-inserted', () {
      // Regression: inserting a hit line before the if made the hit call the
      // loop body -> infinite loop. Now the body is wrapped inline instead.
      final r = instrumentSource('''
void f(List<int> xs) {
  var i = 0;
  while (i < xs.length)
    if (xs[i] % 2 == 0) i++;
}
''');
      expect(r.parse.executableLines, contains(2));
      expect(r.parse.executableLines, contains(3));
      // Line 4 covered via wrap edit, not via line insertion
      expect(r.parse.executableLines, isNot(contains(4)));
      expect(r.parse.allCoveredLines, contains(4));
      expect(r.output, contains("{ CoverageCollector.hit('fid', 4); if"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('braceless else body (for loop) is wrapped in braces', () {
      // Regression: the hit line became the else branch and the for loop ran
      // unconditionally
      final r = instrumentSource('''
void f(bool c) {
  if (c) {
    print('a');
  } else
    for (var i = 0; i < 3; i++) print(i);
}
''');
      expect(r.parse.executableLines, contains(2));
      expect(r.parse.executableLines, contains(3));
      expect(r.parse.executableLines, isNot(contains(5)));
      expect(r.parse.allCoveredLines, contains(5));
      expect(r.output, contains("{ CoverageCollector.hit('fid', 5); for"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('braceless if body (break on its own line) is wrapped in braces', () {
      // Regression: the hit line became the then-branch and break ran
      // unconditionally
      final r = instrumentSource('''
void f(List<int> xs) {
  for (final x in xs) {
    if (x > 3)
      break;
  }
}
''');
      expect(r.parse.executableLines, contains(2));
      expect(r.parse.executableLines, contains(3));
      expect(r.parse.executableLines, isNot(contains(4)));
      expect(r.parse.allCoveredLines, contains(4));
      expect(r.output, contains("{ CoverageCollector.hit('fid', 4); break; }"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('multi-line braceless body preserves line count', () {
      final source = '''
void f(bool c) {
  if (c)
    g(
      1,
    );
}

void g(int x) {}
''';
      final r = instrumentSource(source);
      expect(r.parse.allCoveredLines, contains(3));
      expect(DartFileParser.isValidDart(r.output), true);
      // marker(1) + import(2) + one line-based hit for line 2 = 4 extra lines,
      // plus 1 trailing newline added by the line writer (pre-existing behavior)
      expect('\n'.allMatches(r.output).length,
          '\n'.allMatches(source).length + 5);
    });
  });

  group('ExecutableLineVisitor - switch and catch', () {
    test('switch with default as first member stays valid', () {
      // Regression: a hit inserted between "{" and "default:" was a syntax error
      final r = instrumentSource('''
void f(int x) {
  switch (x) {
    default:
      print('other');
  }
}
''');
      expect(r.parse.executableLines, contains(2));
      expect(r.parse.executableLines, isNot(contains(3)));
      expect(r.parse.executableLines, contains(4));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('does not record case/default labels, records their bodies', () {
      // Regression: a hit inserted before "default:" landed after "break;" as
      // dead code, so the default line could never be marked covered
      final r = instrumentSource('''
void f(int x) {
  switch (x) {
    case 1:
      print('one');
      break;
    default:
      print('other');
  }
}
''');
      expect(r.parse.executableLines, contains(2));
      expect(r.parse.executableLines, isNot(contains(3)));
      expect(r.parse.executableLines, contains(4));
      expect(r.parse.executableLines, contains(5));
      expect(r.parse.executableLines, isNot(contains(6)));
      expect(r.parse.executableLines, contains(7));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('catch clause hit is injected inside the catch block', () {
      // Regression: the hit for "} catch (e) {" was inserted inside the try
      // block, marking the catch as covered whenever no exception was thrown.
      // Now it becomes the first statement of the catch body.
      final r = instrumentSource('''
void f() {
  try {
    print('x');
  } catch (e) {
    print(e);
  }
}
''');
      expect(r.parse.executableLines, contains(2));
      expect(r.parse.executableLines, contains(3));
      expect(r.parse.executableLines, isNot(contains(4)));
      expect(r.parse.allCoveredLines, contains(4));
      expect(r.parse.executableLines, contains(5));
      expect(r.output, contains("} catch (e) { CoverageCollector.hit('fid', 4);"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('on-clauses with and without catch get hits inside their blocks', () {
      final r = instrumentSource('''
void f() {
  try {
    print('x');
  } on FormatException {
    print('fmt');
  } on Exception catch (e) {
    print(e);
  }
}
''');
      expect(r.parse.allCoveredLines, contains(4));
      expect(r.parse.allCoveredLines, contains(6));
      expect(r.output,
          contains("} on FormatException { CoverageCollector.hit('fid', 4);"));
      expect(r.output,
          contains("} on Exception catch (e) { CoverageCollector.hit('fid', 6);"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('else-if chain stays valid (1.1.0 regression)', () {
      final r = instrumentSource('''
void f(int x) {
  if (x == 1) {
    print('1');
  } else if (x == 2) {
    print('2');
  } else {
    print('other');
  }
}
''');
      expect(r.parse.executableLines, isNot(contains(4)));
      expect(DartFileParser.isValidDart(r.output), true);
    });
  });

  group('ExecutableLineVisitor - expression function bodies', () {
    test('typed function: => rewritten to block with return', () {
      final r = instrumentSource('''
int f() => 42;
''');
      expect(r.parse.allCoveredLines, contains(1));
      expect(r.output,
          contains("int f() { CoverageCollector.hit('fid', 1); return ( 42); }"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('void function: statement form without return', () {
      final r = instrumentSource('''
void f() => print('x');
''');
      expect(r.parse.allCoveredLines, contains(1));
      expect(r.output,
          contains("void f() { CoverageCollector.hit('fid', 1); ( print('x')); }"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('setter: statement form', () {
      final r = instrumentSource('''
class C {
  int _v = 0;
  set v(int n) => _v = n;
  int get v => _v;
}
''');
      expect(r.parse.allCoveredLines, contains(3));
      expect(r.parse.allCoveredLines, contains(4));
      expect(r.output,
          contains("set v(int n) { CoverageCollector.hit('fid', 3); ( _v = n); }"));
      expect(r.output,
          contains("int get v { CoverageCollector.hit('fid', 4); return ( _v); }"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('lambda argument without semicolon: return form', () {
      final r = instrumentSource('''
List<int> f(List<int> xs) {
  return xs.map((e) => e * 2).toList();
}
''');
      expect(r.output, contains('(e) { CoverageCollector.hit'));
      expect(r.output, contains('return ( e * 2); }'));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('multi-line arrow body preserves line count', () {
      final source = '''
class W {
  W make() =>
      W(
        1,
      );
  W(int x);
}
''';
      final r = instrumentSource(source);
      expect(r.parse.allCoveredLines, contains(3));
      expect(DartFileParser.isValidDart(r.output), true);
      // marker(1) + import(2) + trailing newline(1); no line-based hits
      expect('\n'.allMatches(r.output).length,
          '\n'.allMatches(source).length + 4);
    });

    test('named function without written return type is skipped', () {
      // An override may inherit `void`, which is invisible without resolution,
      // so `return (e);` could be a compile error - safest to skip
      final r = instrumentSource('''
f() => print('x');
''');
      expect(r.parse.allCoveredLines, isNot(contains(1)));
      expect(r.output, isNot(contains('return (')));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('nested lambdas rewrite correctly (shared end offset)', () {
      final r = instrumentSource('''
final g = (int x) => (int y) => x + y;
''');
      expect(r.output, contains('return ( (int y) { CoverageCollector.hit'));
      expect(r.output, contains('return ( x + y); }); }'));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('factory constructor arrow: return form', () {
      final r = instrumentSource('''
class C {
  C._();
  factory C.create() => C._();
}
''');
      expect(r.parse.allCoveredLines, contains(3));
      expect(r.output, contains('return ( C._()); }'));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('async arrow keeps async keyword before block', () {
      final r = instrumentSource('''
Future<int> f() async => 1;
''');
      expect(r.output, contains(
          "Future<int> f() async { CoverageCollector.hit('fid', 1); return ( 1); }"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('void arrow with map-literal expression: parentheses prevent block parse', () {
      final r = instrumentSource('''
void f() => {'a': 1}.clear();
''');
      expect(r.output, contains("( {'a': 1}.clear()); }"));
      expect(DartFileParser.isValidDart(r.output), true);
    });
  });

  group('CodeInstrumenter', () {
    test('adds instrumentation marker, detected by isInstrumented', () {
      const src = '''
void f() {
  print('hello');
}
''';
      expect(CodeInstrumenter.isInstrumented(src), false);
      final r = instrumentSource(src);
      expect(r.output, contains(CodeInstrumenter.instrumentationMarker));
      expect(CodeInstrumenter.isInstrumented(r.output), true);
    });

    test('adds coverage import after existing imports', () {
      final r = instrumentSource('''
import 'dart:math';

int f() {
  var r = Random().nextInt(10);
  return r;
}
''');
      expect(
          r.output,
          contains(
              "import 'package:flutter_live_coverage/src/coverage_collector.dart';"));
      expect(r.output, contains("CoverageCollector.hit('fid', 4);"));
      expect(DartFileParser.isValidDart(r.output), true);
    });

    test('part files get hits but no import', () {
      final r = instrumentSource('''
part of 'lib_file.dart';

void helper() {
  print('helper');
}
''');
      expect(r.parse.isPartFile, true);
      expect(r.output, isNot(contains('import ')));
      expect(r.output, contains("CoverageCollector.hit('fid', 4);"));
      expect(r.output, contains(CodeInstrumenter.instrumentationMarker));
    });
  });

  group('FileIdAllocator', () {
    test('stable per path, unique across paths', () {
      final allocator = FileIdAllocator();
      final a1 = allocator.idFor('/p', '/p/lib/a.dart');
      final a2 = allocator.idFor('/p', '/p/lib/a.dart');
      final b = allocator.idFor('/p', '/p/lib/b.dart');

      expect(a1, a2);
      expect(a1, isNot(b));
    });
  });

  group('ProjectInstrumenter', () {
    late Directory tempDir;

    ProjectInstrumenter makeInstrumenter(String root,
        {List<String> exclude = const []}) {
      return ProjectInstrumenter(
        projectRoot: root,
        outputDir: null,
        includePatterns: ['lib/**.dart'],
        excludePatterns: exclude,
        packageName: 'flutter_live_coverage',
        backup: false,
        verbose: false,
      );
    }

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('flc_test_');
      final libDir = Directory('${tempDir.path}/lib');
      await libDir.create(recursive: true);
      await File('${libDir.path}/lib_file.dart').writeAsString('''
library mylib;

part 'part_file.dart';
''');
      await File('${libDir.path}/part_file.dart').writeAsString('''
part of 'lib_file.dart';

void helper() {
  print('h');
}
''');
    });

    tearDown(() async {
      await tempDir.delete(recursive: true);
    });

    test('library of an instrumented part file gets the import even with no executable lines',
        () async {
      // Regression: the library was skipped ("no executable lines"), so the
      // part file's hit calls did not compile
      await makeInstrumenter(tempDir.path).instrument();

      final libContent =
          await File('${tempDir.path}/lib/lib_file.dart').readAsString();
      final partContent =
          await File('${tempDir.path}/lib/part_file.dart').readAsString();

      expect(
          libContent,
          contains(
              "import 'package:flutter_live_coverage/src/coverage_collector.dart';"));
      expect(partContent, contains('CoverageCollector.hit('));
      expect(partContent, isNot(contains('import ')));
      expect(DartFileParser.isValidDart(libContent), true);
      expect(DartFileParser.isValidDart(partContent), true);
      expect(await File('${tempDir.path}/coverage_source_map.json').exists(), true);
      expect(await File('${tempDir.path}/lib/coverage_init.dart').exists(), true);
    });

    test('excluded library of an instrumented part file still gets the import',
        () async {
      await makeInstrumenter(tempDir.path, exclude: ['**lib_file.dart'])
          .instrument();

      final libContent =
          await File('${tempDir.path}/lib/lib_file.dart').readAsString();
      expect(
          libContent,
          contains(
              "import 'package:flutter_live_coverage/src/coverage_collector.dart';"));
      // Import only - the excluded library must not get hit calls
      expect(libContent, isNot(contains('CoverageCollector.hit(')));
    });

    test('refuses to instrument twice', () async {
      await makeInstrumenter(tempDir.path).instrument();
      expect(
        () => makeInstrumenter(tempDir.path).instrument(),
        throwsStateError,
      );
    });
  });
}
