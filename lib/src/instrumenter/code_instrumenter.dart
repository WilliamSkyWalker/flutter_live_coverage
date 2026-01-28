import 'dart_parser.dart';

/// Code instrumenter that inserts coverage recording calls before each executable line
class CodeInstrumenter {
  final String fileId;
  final String packageName;

  CodeInstrumenter(this.fileId, {this.packageName = 'flutter_live_coverage'});

  /// Instrument source code by inserting coverage tracking calls
  String instrument(String sourceCode, ParseResult parseResult) {
    final lines = sourceCode.split('\n');
    final executableLines = parseResult.executableLines.toSet();

    final buffer = StringBuffer();

    // Add coverage import at the top of file
    // Need to add after library/part directives
    bool importAdded = false;

    for (int i = 0; i < lines.length; i++) {
      final lineNumber = i + 1;
      final line = lines[i];
      final trimmedLine = line.trim();

      // Check if this is a library or part directive, which must come before imports
      if (trimmedLine.startsWith('library ') ||
          trimmedLine.startsWith('part of ') ||
          trimmedLine.startsWith('part \'') ||
          trimmedLine.startsWith('part "')) {
        buffer.writeln(line);
        continue;
      }

      // Add import before first non-empty, non-comment, non-directive line
      if (!importAdded && !_isIgnorableLine(trimmedLine)) {
        _addCoverageImport(buffer);
        importAdded = true;
      }

      // If this line is executable, insert coverage call before it
      if (executableLines.contains(lineNumber)) {
        // Get line indentation
        final indent = _getIndent(line);
        // Insert coverage hit call
        buffer.writeln('${indent}CoverageCollector.hit(\'$fileId\', $lineNumber);');
      }

      buffer.writeln(line);
    }

    // If import wasn't added (possibly empty file), add it now
    if (!importAdded) {
      final importStatement =
          "import 'package:$packageName/src/coverage_collector.dart';\n\n";
      return importStatement + buffer.toString();
    }

    return buffer.toString();
  }

  /// Add coverage collector import
  void _addCoverageImport(StringBuffer buffer) {
    buffer.writeln(
        "import 'package:$packageName/src/coverage_collector.dart';");
    buffer.writeln();
  }

  /// Check if line is ignorable (comment, empty, directive, etc.)
  bool _isIgnorableLine(String trimmedLine) {
    if (trimmedLine.isEmpty) return true;
    if (trimmedLine.startsWith('//')) return true;
    if (trimmedLine.startsWith('/*')) return true;
    if (trimmedLine.startsWith('*')) return true;
    if (trimmedLine.startsWith('import ')) return true;
    if (trimmedLine.startsWith('export ')) return true;
    if (trimmedLine.startsWith('library ')) return true;
    if (trimmedLine.startsWith('part ')) return true;
    return false;
  }

  /// Get line indentation
  String _getIndent(String line) {
    final match = RegExp(r'^(\s*)').firstMatch(line);
    return match?.group(1) ?? '';
  }

  /// Generate unique file ID from path
  static String generateFileId(String projectRoot, String filePath) {
    // Create short unique ID based on relative path
    String relativePath = filePath;
    if (filePath.startsWith(projectRoot)) {
      relativePath = filePath.substring(projectRoot.length);
      if (relativePath.startsWith('/') || relativePath.startsWith('\\')) {
        relativePath = relativePath.substring(1);
      }
    }
    // Use hashCode converted to base36 string as short ID
    return relativePath.hashCode.abs().toRadixString(36);
  }

  /// Generate initialization code for registering source map in project
  static String generateInitCode(String sourceMapJson, {String packageName = 'flutter_live_coverage'}) {
    // Escape special characters in JSON string
    final escapedJson = sourceMapJson
        .replaceAll('\\', '\\\\')
        .replaceAll("'", "\\'")
        .replaceAll('\n', '\\n')
        .replaceAll('\r', '\\r');

    return '''
// Auto-generated coverage initialization file
// Do not edit manually
import 'package:$packageName/src/coverage_collector.dart';

const String _coverageSourceMap = '$escapedJson';

/// Initialize coverage collection
/// Should be called at app startup
void initCoverage() {
  CoverageCollector.instance.loadSourceMap(_coverageSourceMap);
}
''';
  }
}

/// Instrumenter configuration
class InstrumenterConfig {
  /// Glob patterns to include
  final List<String> includePatterns;

  /// Glob patterns to exclude
  final List<String> excludePatterns;

  /// Package name (for import statements)
  final String packageName;

  /// Whether to backup original files
  final bool backup;

  /// Output directory (null means in-place modification)
  final String? outputDir;

  InstrumenterConfig({
    this.includePatterns = const ['lib/**/*.dart'],
    this.excludePatterns = const [
      '**/*.g.dart',
      '**/*.freezed.dart',
      '**/*.mocks.dart',
      '**/generated/**',
    ],
    this.packageName = 'flutter_live_coverage',
    this.backup = false,
    this.outputDir,
  });
}
