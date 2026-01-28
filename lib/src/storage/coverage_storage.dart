import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;

import '../coverage_collector.dart';
import '../lcov_generator.dart';

/// Local storage manager for coverage data
class CoverageStorage {
  static const String _coverageDir = 'code_coverage';
  static const String _lcovExtension = '.lcov';
  static const String _jsonExtension = '.json';

  /// Get coverage data storage directory
  Future<Directory> getCoverageDirectory() async {
    final appDir = await getApplicationDocumentsDirectory();
    final coverageDir = Directory(path.join(appDir.path, _coverageDir));

    if (!await coverageDir.exists()) {
      await coverageDir.create(recursive: true);
    }

    return coverageDir;
  }

  /// Save coverage data as LCOV file
  Future<File> saveLcov({
    String? testName,
    String? customFileName,
    CoverageCollector? collector,
  }) async {
    final dir = await getCoverageDirectory();
    final fileName = customFileName ?? _generateFileName(_lcovExtension);
    final file = File(path.join(dir.path, fileName));

    final generator = LcovGenerator(collector ?? CoverageCollector.instance);
    final lcovContent = generator.generate(testName: testName);

    await file.writeAsString(lcovContent);

    return file;
  }

  /// Save coverage data as JSON file
  Future<File> saveJson({
    String? testName,
    String? customFileName,
    CoverageCollector? collector,
  }) async {
    final dir = await getCoverageDirectory();
    final fileName = customFileName ?? _generateFileName(_jsonExtension);
    final file = File(path.join(dir.path, fileName));

    final generator = LcovGenerator(collector ?? CoverageCollector.instance);
    final jsonContent = generator.generateJson(testName: testName);

    await file.writeAsString(jsonContent);

    return file;
  }

  /// Generate unique filename with timestamp
  String _generateFileName(String extension) {
    final timestamp = DateTime.now()
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    return 'coverage_$timestamp$extension';
  }

  /// List all saved coverage files
  Future<List<CoverageFileInfo>> listCoverageFiles() async {
    final dir = await getCoverageDirectory();
    final files = <CoverageFileInfo>[];

    if (!await dir.exists()) {
      return files;
    }

    await for (final entity in dir.list()) {
      if (entity is File) {
        final fileName = path.basename(entity.path);
        if (fileName.endsWith(_lcovExtension) ||
            fileName.endsWith(_jsonExtension)) {
          final stat = await entity.stat();
          files.add(CoverageFileInfo(
            file: entity,
            fileName: fileName,
            size: stat.size,
            modifiedTime: stat.modified,
            format: fileName.endsWith(_lcovExtension)
                ? CoverageFormat.lcov
                : CoverageFormat.json,
          ));
        }
      }
    }

    // Sort by modification time, newest first
    files.sort((a, b) => b.modifiedTime.compareTo(a.modifiedTime));

    return files;
  }

  /// Get latest coverage file
  Future<CoverageFileInfo?> getLatestCoverageFile({
    CoverageFormat? format,
  }) async {
    final files = await listCoverageFiles();

    if (format != null) {
      return files.where((f) => f.format == format).firstOrNull;
    }

    return files.firstOrNull;
  }

  /// Read coverage file content
  Future<String> readCoverageFile(File file) async {
    return await file.readAsString();
  }

  /// Delete specified coverage file
  Future<void> deleteCoverageFile(File file) async {
    if (await file.exists()) {
      await file.delete();
    }
  }

  /// Clean up old coverage files, keep only most recent N
  Future<int> cleanup({int keepCount = 10}) async {
    final files = await listCoverageFiles();
    int deletedCount = 0;

    if (files.length > keepCount) {
      for (int i = keepCount; i < files.length; i++) {
        await files[i].file.delete();
        deletedCount++;
      }
    }

    return deletedCount;
  }

  /// Clear all coverage files
  Future<int> clearAll() async {
    final files = await listCoverageFiles();
    for (final fileInfo in files) {
      await fileInfo.file.delete();
    }
    return files.length;
  }

  /// Get total storage size
  Future<int> getStorageSize() async {
    final files = await listCoverageFiles();
    int totalSize = 0;
    for (final fileInfo in files) {
      totalSize += fileInfo.size;
    }
    return totalSize;
  }

  /// Export coverage file to specified path
  Future<File> exportTo(File sourceFile, String destinationPath) async {
    final destFile = File(destinationPath);
    await destFile.parent.create(recursive: true);
    return await sourceFile.copy(destinationPath);
  }
}

/// Coverage file format
enum CoverageFormat {
  lcov,
  json,
}

/// Coverage file info
class CoverageFileInfo {
  final File file;
  final String fileName;
  final int size;
  final DateTime modifiedTime;
  final CoverageFormat format;

  CoverageFileInfo({
    required this.file,
    required this.fileName,
    required this.size,
    required this.modifiedTime,
    required this.format,
  });

  /// Get formatted file size
  String get formattedSize {
    if (size < 1024) return '$size B';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(1)} KB';
    return '${(size / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  @override
  String toString() =>
      'CoverageFileInfo($fileName, $formattedSize, ${format.name})';
}
