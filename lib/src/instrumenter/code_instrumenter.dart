import 'dart_parser.dart';

/// Code instrumenter that inserts coverage recording calls before each executable line
class CodeInstrumenter {
  final String fileId;
  final String packageName;

  /// Marker written into every instrumented file so the CLI can refuse to
  /// instrument the same file twice (which would corrupt the source map)
  static const String instrumentationMarker =
      '// @flutter-live-coverage-instrumented';

  CodeInstrumenter(this.fileId, {this.packageName = 'flutter_live_coverage'});

  /// Whether [content] was already instrumented by this tool
  static bool isInstrumented(String content) =>
      content.contains(instrumentationMarker);

  /// Instrument source code by inserting coverage tracking calls
  String instrument(String sourceCode, ParseResult parseResult) {
    // Inline edits are newline-free and use original offsets, so they must be
    // applied first; original line numbers stay valid for the line-based pass
    final editedSource = _applyInlineEdits(sourceCode, parseResult.inlineEdits);
    final lines = editedSource.split('\n');
    final executableLines = parseResult.executableLines.toSet();

    final buffer = StringBuffer();
    buffer.writeln(instrumentationMarker);

    // If this is a part file, do NOT add import statement
    // Part files share imports with their parent library file
    final shouldAddImport = !parseResult.isPartFile;
    bool importAdded = false;

    // Track if we've passed the library directive (if any)
    final libraryLine = parseResult.libraryDirectiveLine;
    bool passedLibraryDirective = libraryLine == null;

    // Use AST-based lastImportLine if available for accurate multi-line import handling
    int importInsertLine = -1;
    if (shouldAddImport) {
      if (parseResult.lastImportLine != null) {
        // Insert after the last import (handles multi-line imports correctly)
        importInsertLine = parseResult.lastImportLine!;
      } else {
        // Fallback: scan for import position
        for (int i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trim();
          // Skip library directive
          if (trimmed.startsWith('library ') || trimmed.startsWith('library;')) {
            continue;
          }
          // Skip comments and empty lines
          if (trimmed.isEmpty || trimmed.startsWith('//') || trimmed.startsWith('/*') || trimmed.startsWith('*')) {
            continue;
          }
          // Skip import/export directives
          if (trimmed.startsWith('import ') || trimmed.startsWith('export ')) {
            importInsertLine = i + 1; // Insert after this line
            continue;
          }
          // If we hit a part directive, insert before it
          if (trimmed.startsWith('part \'') || trimmed.startsWith('part "')) {
            if (importInsertLine == -1) {
              importInsertLine = i; // Insert before part directive
            }
            break;
          }
          // Any other code - insert before it if not already set
          if (importInsertLine == -1) {
            importInsertLine = i;
          }
          break;
        }
      }
    }

    for (int i = 0; i < lines.length; i++) {
      final lineNumber = i + 1;
      final line = lines[i];
      final trimmedLine = line.trim();

      // Check if this line contains the library directive
      if (!passedLibraryDirective && lineNumber == libraryLine) {
        buffer.writeln(line);
        passedLibraryDirective = true;
        continue;
      }

      // Check if this is a part-of directive (for part files)
      if (trimmedLine.startsWith('part of ')) {
        buffer.writeln(line);
        continue;
      }

      // Add import at the calculated position
      if (shouldAddImport && !importAdded && i == importInsertLine) {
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

    // If import wasn't added and should be added (possibly empty file), add it now
    if (shouldAddImport && !importAdded) {
      final importStatement =
          "import 'package:$packageName/src/coverage_collector.dart';\n\n";
      return importStatement + buffer.toString();
    }

    return buffer.toString();
  }

  /// Apply inline edits (sorted by offset; at equal offsets the tiebreak puts
  /// inner closers before outer ones) and substitute the file ID placeholder
  String _applyInlineEdits(String source, List<InlineEdit> edits) {
    if (edits.isEmpty) return source;

    final sorted = [...edits]..sort((a, b) {
        final byOffset = a.start.compareTo(b.start);
        if (byOffset != 0) return byOffset;
        return a.tiebreak.compareTo(b.tiebreak);
      });

    final buffer = StringBuffer();
    var position = 0;
    for (final edit in sorted) {
      buffer.write(source.substring(position, edit.start));
      buffer.write(edit.text.replaceAll(fileIdPlaceholder, fileId));
      position = edit.end;
    }
    buffer.write(source.substring(position));
    return buffer.toString();
  }

  /// Add coverage collector import
  void _addCoverageImport(StringBuffer buffer) {
    buffer.writeln(
        "import 'package:$packageName/src/coverage_collector.dart';");
    buffer.writeln();
  }

  /// Get line indentation
  String _getIndent(String line) {
    final match = RegExp(r'^(\s*)').firstMatch(line);
    return match?.group(1) ?? '';
  }

  /// Generate file ID from path (may collide; use [FileIdAllocator] to
  /// guarantee uniqueness across a project)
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

/// Allocates project-wide unique file IDs.
///
/// [CodeInstrumenter.generateFileId] is hash-based and two different paths can
/// collide, which would silently merge their coverage data. This allocator
/// detects collisions and appends a suffix to keep IDs unique.
class FileIdAllocator {
  final Map<String, String> _pathToId = {};
  final Map<String, String> _idToPath = {};

  /// Get (or create) the unique ID for [filePath]
  String idFor(String projectRoot, String filePath) {
    final existing = _pathToId[filePath];
    if (existing != null) return existing;

    final base = CodeInstrumenter.generateFileId(projectRoot, filePath);
    var id = base;
    var suffix = 1;
    while (_idToPath.containsKey(id)) {
      id = '$base-${suffix++}';
    }
    _pathToId[filePath] = id;
    _idToPath[id] = filePath;
    return id;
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
    // 'lib/**.dart' (not 'lib/**/*.dart'): in package:glob the latter does
    // not match files directly under lib/, silently skipping lib/main.dart
    this.includePatterns = const ['lib/**.dart'],
    this.excludePatterns = const [
      '**.g.dart',
      '**.freezed.dart',
      '**.mocks.dart',
      '**/generated/**',
    ],
    this.packageName = 'flutter_live_coverage',
    this.backup = false,
    this.outputDir,
  });
}
