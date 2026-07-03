import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as path;

import 'package:flutter_live_coverage/src/instrumenter/project_instrumenter.dart';

void main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('project',
        abbr: 'p', help: 'Flutter project root directory', defaultsTo: '.')
    ..addOption('output',
        abbr: 'o', help: 'Output directory for instrumented code (default: in-place)')
    // Note: 'lib/**.dart' (not 'lib/**/*.dart') — in package:glob the latter
    // does not match files directly under lib/, silently skipping lib/main.dart
    ..addMultiOption('include',
        abbr: 'i',
        help: 'Glob patterns to include',
        defaultsTo: ['lib/**.dart'])
    ..addMultiOption('exclude',
        abbr: 'e',
        help: 'Glob patterns to exclude',
        defaultsTo: [
          '**.g.dart',
          '**.freezed.dart',
          '**.mocks.dart',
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
  } on StateError catch (e) {
    print('Instrumentation aborted: ${e.message}');
    exit(1);
  } catch (e, stackTrace) {
    print('Instrumentation failed: $e');
    if (verbose) {
      print(stackTrace);
    }
    exit(1);
  }
}
