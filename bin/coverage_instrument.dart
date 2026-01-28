import 'dart:io';

import 'package:args/args.dart';
import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:path/path.dart' as path;

import 'package:flutter_live_coverage/src/instrumenter/dart_parser.dart';
import 'package:flutter_live_coverage/src/instrumenter/code_instrumenter.dart';
import 'package:flutter_live_coverage/src/instrumenter/source_map.dart';

void main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('project',
        abbr: 'p', help: 'Flutter project root directory', defaultsTo: '.')
    ..addOption('output',
        abbr: 'o', help: 'Output directory for instrumented code (default: in-place)')
    ..addMultiOption('include',
        abbr: 'i',
        help: 'Glob patterns to include',
        defaultsTo: ['lib/**/*.dart'])
    ..addMultiOption('exclude',
        abbr: 'e',
        help: 'Glob patterns to exclude',
        defaultsTo: [
          '**/*.g.dart',
          '**/*.freezed.dart',
          '**/*.mocks.dart',
          '**/generated/**'
        ])
    ..addOption('package',
        help: 'Coverage package name', defaultsTo: 'flutter_live_coverage')
    ..addFlag('backup',
        abbr: 'b', help: 'Backup original files', defaultsTo: false)
    ..addFlag('verbose', abbr: 'v', help: 'Show verbose output', defaultsTo: false)
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show help');

  late ArgResults results;
  try {
    results = parser.parse(args);
  } catch (e) {
    print('Argument parsing error: $e');
    print(parser.usage);
    exit(1);
  }

  if (results['help'] as bool) {
    print('Flutter Code Coverage Instrumentation Tool');
    print('');
    print('Usage: dart run flutter_live_coverage:coverage_instrument [options]');
    print('');
    print('Options:');
    print(parser.usage);
    print('');
    print('Examples:');
    print('  dart run flutter_live_coverage:coverage_instrument -p ./my_app');
    print('  dart run flutter_live_coverage:coverage_instrument -p ./my_app -o ./instrumented');
    print(
        '  dart run flutter_live_coverage:coverage_instrument -i "lib/**/*.dart" -e "**/*.g.dart"');
    exit(0);
  }

  final projectRoot = path.absolute(results['project'] as String);
  final outputDir = results['output'] as String?;
  final includePatterns = results['include'] as List<String>;
  final excludePatterns = results['exclude'] as List<String>;
  final packageName = results['package'] as String;
  final backup = results['backup'] as bool;
  final verbose = results['verbose'] as bool;

  print('Flutter Code Coverage Instrumentation Tool');
  print('');
  print('Project root: $projectRoot');
  if (outputDir != null) {
    print('Output directory: ${path.absolute(outputDir)}');
  } else {
    print('Mode: in-place modification');
  }
  print('');

  // Validate project directory
  final projectDir = Directory(projectRoot);
  if (!await projectDir.exists()) {
    print('Error: Project directory does not exist: $projectRoot');
    exit(1);
  }

  final pubspecFile = File(path.join(projectRoot, 'pubspec.yaml'));
  if (!await pubspecFile.exists()) {
    print('Error: pubspec.yaml not found. Please ensure this is a valid Flutter/Dart project');
    exit(1);
  }

  final instrumenter = ProjectInstrumenter(
    projectRoot: projectRoot,
    outputDir: outputDir != null ? path.absolute(outputDir) : null,
    includePatterns: includePatterns,
    excludePatterns: excludePatterns,
    packageName: packageName,
    backup: backup,
    verbose: verbose,
  );

  try {
    final result = await instrumenter.instrument();
    print('');
    print('Instrumentation complete!');
    print('   Files processed: ${result.processedFiles}');
    print('   Total executable lines: ${result.totalExecutableLines}');
    print('   Source map: ${result.sourceMapPath}');
    print('   Init file: ${result.initFilePath}');
  } catch (e, stackTrace) {
    print('Instrumentation failed: $e');
    if (verbose) {
      print(stackTrace);
    }
    exit(1);
  }
}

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

    // Process each file
    int processedCount = 0;
    for (final file in dartFiles) {
      await _instrumentFile(file);
      processedCount++;
      if (verbose) {
        final relativePath = path.relative(file.path, from: projectRoot);
        print('  [$processedCount/${dartFiles.length}] $relativePath');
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

  Future<List<File>> _findDartFiles() async {
    final files = <File>[];

    for (final pattern in includePatterns) {
      final glob = Glob(pattern);
      await for (final entity in glob.list(root: projectRoot)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final relativePath = path.relative(entity.path, from: projectRoot);

          // Check if should be excluded
          if (!_shouldExclude(relativePath)) {
            // Avoid duplicates
            if (!files.any((f) => f.path == entity.path)) {
              files.add(entity as File);
            }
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

  Future<void> _instrumentFile(File file) async {
    final content = await file.readAsString();
    final relativePath = path.relative(file.path, from: projectRoot);
    final fileId = CodeInstrumenter.generateFileId(projectRoot, file.path);

    // Parse and find executable lines
    final parseResult = DartFileParser.parseFile(file.path, content);

    if (parseResult.executableLines.isEmpty) {
      if (verbose) {
        print('    Skipping (no executable lines): $relativePath');
      }
      return;
    }

    // Instrument code
    final instrumenter = CodeInstrumenter(fileId, packageName: packageName);
    final instrumentedCode = instrumenter.instrument(content, parseResult);

    // Determine output file path
    final outputFile = outputDir != null
        ? File(path.join(outputDir!, relativePath))
        : file;

    // Backup if needed and modifying in place
    if (backup && outputDir == null) {
      final backupFile = File('${file.path}.bak');
      await file.copy(backupFile.path);
    }

    // Ensure parent directory exists
    await outputFile.parent.create(recursive: true);

    // Write instrumented code
    await outputFile.writeAsString(instrumentedCode);

    // Update source map
    sourceMap.addFile(fileId, relativePath, parseResult.executableLines);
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
