import 'dart:io';

import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:path/path.dart' as path;

import 'dart_parser.dart';
import 'code_instrumenter.dart';
import 'source_map.dart';

/// Project instrumenter
class ProjectInstrumenter {
  final String projectRoot;
  final String? outputDir;
  final List<String> includePatterns;
  final List<String> excludePatterns;
  final String packageName;
  final bool backup;
  final bool verbose;
  final SourceMap sourceMap = SourceMap();
  final FileIdAllocator _fileIds = FileIdAllocator();

  /// Track library files that need coverage import (for part files)
  final Set<String> _libraryFilesNeedingImport = {};

  ProjectInstrumenter({
    required this.projectRoot,
    this.outputDir,
    required this.includePatterns,
    required this.excludePatterns,
    required this.packageName,
    required this.backup,
    required this.verbose,
  });

  Future<InstrumentationResult> instrument() async {
    // Find all matching Dart files
    final dartFiles = await _findDartFiles();

    if (dartFiles.isEmpty) {
      print('Warning: No matching Dart files found');
      return InstrumentationResult(
        processedFiles: 0,
        totalExecutableLines: 0,
        sourceMapPath: '',
        initFilePath: '',
      );
    }

    if (verbose) {
      print('Found ${dartFiles.length} Dart files');
    }

    // Create output directory if specified
    if (outputDir != null) {
      final outDir = Directory(outputDir!);
      if (await outDir.exists()) {
        if (verbose) {
          print('Cleaning output directory...');
        }
        await outDir.delete(recursive: true);
      }
      await outDir.create(recursive: true);
    }

    // First pass: read + parse everything, refuse already-instrumented input
    // (instrumenting twice would shift line numbers and corrupt the source map)
    final Map<String, String> fileContents = {};
    final Map<String, ParseResult> parseResults = {};
    final alreadyInstrumented = <String>[];

    for (final file in dartFiles) {
      final content = await file.readAsString();
      final relativePath = path.relative(file.path, from: projectRoot);

      if (CodeInstrumenter.isInstrumented(content)) {
        alreadyInstrumented.add(relativePath);
        continue;
      }

      fileContents[file.path] = content;
      final parseResult = DartFileParser.parseFile(file.path, content);
      parseResults[file.path] = parseResult;

      if (parseResult.isPartFile) {
        // Try to find the library file this part belongs to
        final libraryPath = _findLibraryFile(file.path, content);
        if (libraryPath != null) {
          _libraryFilesNeedingImport.add(libraryPath);
          if (verbose) {
            print('    Part file: $relativePath -> Library: ${path.relative(libraryPath, from: projectRoot)}');
          }
        }
      }
    }

    if (alreadyInstrumented.isNotEmpty) {
      throw StateError(
          'The following files are already instrumented (marker found):\n'
          '  ${alreadyInstrumented.join('\n  ')}\n'
          'Restore the original sources (or run against a clean checkout, '
          'e.g. with --output) before instrumenting again.');
    }

    // Process each file
    int processedCount = 0;
    final processedPaths = <String>{};
    for (final file in dartFiles) {
      await _instrumentFile(file, fileContents[file.path]!, parseResults[file.path]!);
      processedPaths.add(file.path);
      processedCount++;
      if (verbose) {
        final relativePath = path.relative(file.path, from: projectRoot);
        print('  [$processedCount/${dartFiles.length}] $relativePath');
      }
    }

    // Part files reference CoverageCollector but must not declare imports;
    // their library file has to carry the import. Handle library files that
    // were not instrumented above (excluded or not matched by the patterns).
    for (final libraryPath in _libraryFilesNeedingImport) {
      if (!processedPaths.contains(libraryPath)) {
        await _addImportOnly(libraryPath);
      }
    }

    // Determine where to save source map and init file
    final targetDir = outputDir ?? projectRoot;
    final sourceMapPath = path.join(targetDir, 'coverage_source_map.json');
    final initFilePath = path.join(targetDir, 'lib', 'coverage_init.dart');

    // Save source map
    final sourceMapFile = File(sourceMapPath);
    await sourceMapFile.writeAsString(sourceMap.toPrettyJson());

    // Generate init file
    await _generateInitFile(initFilePath);

    return InstrumentationResult(
      processedFiles: processedCount,
      totalExecutableLines: sourceMap.totalLines,
      sourceMapPath: sourceMapPath,
      initFilePath: initFilePath,
    );
  }

  /// Find the library file for a part file
  String? _findLibraryFile(String partFilePath, String content) {
    // Extract the part of directive: part of 'file.dart' or part of "file.dart"
    final partOfMatch = RegExp(r'''part\s+of\s+['"](.+?)['"]''').firstMatch(content);
    if (partOfMatch != null) {
      final partOfPath = partOfMatch.group(1)!;
      final partFileDir = path.dirname(partFilePath);
      final libraryPath = path.normalize(path.join(partFileDir, partOfPath));
      if (File(libraryPath).existsSync()) {
        return libraryPath;
      }
    }

    // Try to find by looking for 'part' directive in parent directory
    final partFileName = path.basename(partFilePath);
    final partFileDir = path.dirname(partFilePath);

    // Look for Dart files in parent directory that might contain this part
    final parentDir = Directory(partFileDir);
    if (parentDir.existsSync()) {
      for (final entity in parentDir.listSync()) {
        if (entity is File && entity.path.endsWith('.dart') && entity.path != partFilePath) {
          try {
            final potentialLibraryContent = entity.readAsStringSync();
            // Check if this file has a 'part' directive pointing to our part file
            final partDirectivePattern = RegExp(r'''part\s+['"](.+?)['"]''');
            for (final match in partDirectivePattern.allMatches(potentialLibraryContent)) {
              final partPath = match.group(1)!;
              final resolvedPartPath = path.normalize(path.join(path.dirname(entity.path), partPath));
              if (resolvedPartPath == partFilePath || path.basename(resolvedPartPath) == partFileName) {
                return entity.path;
              }
            }
          } catch (_) {
            // Ignore read errors
          }
        }
      }
    }

    return null;
  }

  Future<List<File>> _findDartFiles() async {
    final files = <File>[];
    final seenPaths = <String>{};

    for (final pattern in includePatterns) {
      final glob = Glob(pattern);
      await for (final entity in glob.list(root: projectRoot)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final relativePath = path.relative(entity.path, from: projectRoot);

          // Check if should be excluded
          if (!_shouldExclude(relativePath) && seenPaths.add(entity.path)) {
            // glob returns package:file entities; cast to dart:io File
            files.add(File(entity.path));
          }
        }
      }
    }

    return files;
  }

  bool _shouldExclude(String relativePath) {
    // Normalize path separators
    final normalizedPath = relativePath.replaceAll('\\', '/');

    for (final pattern in excludePatterns) {
      final glob = Glob(pattern);
      if (glob.matches(normalizedPath)) {
        return true;
      }
    }

    // Exclude self-generated files
    if (normalizedPath.endsWith('coverage_init.dart')) {
      return true;
    }

    return false;
  }

  Future<void> _instrumentFile(File file, String content, ParseResult parseResult) async {
    final relativePath = path.relative(file.path, from: projectRoot);
    final coveredLines = parseResult.allCoveredLines;

    if (coveredLines.isEmpty &&
        !_libraryFilesNeedingImport.contains(file.path)) {
      if (verbose) {
        print('    Skipping (no executable lines): $relativePath');
      }
      return;
    }

    // Instrument code (for a library file with no executable lines this only
    // adds the import that its part files rely on, plus the marker)
    final fileId = _fileIds.idFor(projectRoot, file.path);
    final instrumenter = CodeInstrumenter(fileId, packageName: packageName);
    final instrumentedCode = instrumenter.instrument(content, parseResult);

    await _writeInstrumented(file.path, instrumentedCode);

    // Update source map
    if (coveredLines.isNotEmpty) {
      sourceMap.addFile(fileId, relativePath, coveredLines);
    }
  }

  /// Add only the coverage import (no hit calls) to a library file whose part
  /// files are instrumented but which was itself excluded or unmatched.
  Future<void> _addImportOnly(String libraryPath) async {
    final file = File(libraryPath);
    if (!await file.exists()) return;

    final relativePath = path.relative(libraryPath, from: projectRoot);
    if (relativePath.startsWith('..')) {
      print('Warning: library $libraryPath is outside the project root; '
          'add the coverage import manually.');
      return;
    }

    final content = await file.readAsString();
    if (CodeInstrumenter.isInstrumented(content)) return;

    final parseResult =
        DartFileParser.parseFile(libraryPath, content).importOnly();
    final instrumenter = CodeInstrumenter('', packageName: packageName);
    final instrumentedCode = instrumenter.instrument(content, parseResult);

    await _writeInstrumented(libraryPath, instrumentedCode);

    if (verbose) {
      print('    Added coverage import to library: $relativePath');
    }
  }

  Future<void> _writeInstrumented(String originalPath, String instrumentedCode) async {
    final relativePath = path.relative(originalPath, from: projectRoot);
    final outputFile = outputDir != null
        ? File(path.join(outputDir!, relativePath))
        : File(originalPath);

    // Backup if needed and modifying in place
    if (backup && outputDir == null) {
      await File(originalPath).copy('$originalPath.bak');
    }

    // Ensure parent directory exists
    await outputFile.parent.create(recursive: true);

    // Write instrumented code
    await outputFile.writeAsString(instrumentedCode);
  }

  Future<void> _generateInitFile(String filePath) async {
    final initContent = CodeInstrumenter.generateInitCode(
      sourceMap.toJson(),
      packageName: packageName,
    );

    final initFile = File(filePath);
    await initFile.parent.create(recursive: true);
    await initFile.writeAsString(initContent);
  }
}

/// Instrumentation result
class InstrumentationResult {
  final int processedFiles;
  final int totalExecutableLines;
  final String sourceMapPath;
  final String initFilePath;

  InstrumentationResult({
    required this.processedFiles,
    required this.totalExecutableLines,
    required this.sourceMapPath,
    required this.initFilePath,
  });
}
