import 'dart:async';
import 'dart:io';

import '../coverage_collector.dart';
import '../lcov_generator.dart';
import '../storage/coverage_storage.dart';
import '../s3/s3_config.dart';
import '../s3/s3_uploader.dart';

/// Main API for code coverage
/// Provides unified interface for coverage collection, storage, and upload
class CodeCoverageApi {
  static CodeCoverageApi? _instance;

  final CoverageCollector _collector;
  final CoverageStorage _storage;
  S3Uploader? _s3Uploader;
  S3Config? _s3Config;

  /// Auto upload configuration
  bool _autoUploadEnabled = false;
  Timer? _autoUploadTimer;

  /// Callback functions
  void Function(CoverageExportResult)? onExportComplete;
  void Function(S3UploadResult)? onUploadComplete;
  void Function(Object error, StackTrace stackTrace)? onError;

  CodeCoverageApi._()
      : _collector = CoverageCollector.instance,
        _storage = CoverageStorage();

  /// Get singleton instance
  static CodeCoverageApi get instance {
    _instance ??= CodeCoverageApi._();
    return _instance!;
  }

  /// Reset singleton (mainly for testing)
  static void resetInstance() {
    _instance?.dispose();
    _instance = null;
  }

  /// Initialize coverage tracking with source map
  /// Should be called at app startup with the CLI-generated source map
  void initialize(String sourceMapJson) {
    _collector.loadSourceMap(sourceMapJson);
  }

  /// Check if initialized
  bool get isInitialized => _collector.isInitialized;

  /// Configure S3 for remote upload
  void configureS3(S3Config config) {
    _s3Config = config;
    _s3Uploader = S3Uploader(config);
  }

  /// Configure S3 from JSON
  void configureS3FromJson(Map<String, dynamic> json) {
    configureS3(S3Config.fromJson(json));
  }

  /// Check if S3 is configured
  bool get isS3Configured => _s3Uploader != null;

  /// Get current S3 configuration
  S3Config? get s3Config => _s3Config;

  /// Enable periodic auto upload to S3
  /// [deleteLocalOnSuccess] Whether to delete local file after successful upload
  void enableAutoUpload({
    Duration interval = const Duration(minutes: 5),
    String? testName,
    bool deleteLocalOnSuccess = true,
  }) {
    if (_s3Uploader == null) {
      throw StateError('S3 must be configured before enabling auto upload');
    }

    _autoUploadEnabled = true;

    _autoUploadTimer?.cancel();
    _autoUploadTimer = Timer.periodic(interval, (_) async {
      try {
        await exportCoverage(
          testName: testName,
          uploadToS3: true,
          saveLocally: true,
          deleteLocalOnUploadSuccess: deleteLocalOnSuccess,
        );
      } catch (e, stackTrace) {
        onError?.call(e, stackTrace);
      }
    });
  }

  /// Disable auto upload
  void disableAutoUpload() {
    _autoUploadEnabled = false;
    _autoUploadTimer?.cancel();
    _autoUploadTimer = null;
  }

  /// Check if auto upload is enabled
  bool get isAutoUploadEnabled => _autoUploadEnabled;

  /// Get current coverage statistics
  CoverageStats getStats() {
    return _collector.getStats();
  }

  /// Get coverage data for a specific file
  FileCoverageData? getFileCoverage(String fileId) {
    return _collector.getFileCoverage(fileId);
  }

  /// Get coverage data for all files
  List<FileCoverageData> getAllFileCoverage() {
    return _collector.getAllFileCoverage();
  }

  /// Get file ID to path mapping
  Map<String, String> get fileIdToPath => _collector.fileIdToPath;

  /// Generate LCOV format string
  String generateLcov({String? testName}) {
    final generator = LcovGenerator(_collector);
    return generator.generate(testName: testName);
  }

  /// Generate JSON format report
  String generateJson({String? testName}) {
    final generator = LcovGenerator(_collector);
    return generator.generateJson(testName: testName);
  }

  /// Save coverage data to local LCOV file
  Future<File> saveToFile({
    String? testName,
    String? fileName,
  }) async {
    return _storage.saveLcov(
      testName: testName,
      customFileName: fileName,
      collector: _collector,
    );
  }

  /// Save coverage data to local JSON file
  Future<File> saveToJsonFile({
    String? testName,
    String? fileName,
  }) async {
    return _storage.saveJson(
      testName: testName,
      customFileName: fileName,
      collector: _collector,
    );
  }

  /// Upload current coverage to S3
  Future<S3UploadResult> uploadToS3({
    String? testName,
    String? customKey,
    Map<String, String>? metadata,
  }) async {
    if (_s3Uploader == null) {
      return S3UploadResult(
        success: false,
        error: 'S3 not configured. Please call configureS3() first.',
      );
    }

    final lcovContent = generateLcov(testName: testName);
    final result = await _s3Uploader!.uploadCoverageData(
      lcovContent,
      key: customKey,
      testName: testName,
      additionalMetadata: metadata,
    );

    onUploadComplete?.call(result);
    return result;
  }

  /// Save locally and upload to S3
  /// [deleteLocalOnUploadSuccess] Whether to delete local file after successful S3 upload
  Future<CoverageExportResult> exportCoverage({
    String? testName,
    bool uploadToS3 = true,
    bool saveLocally = true,
    bool deleteLocalOnUploadSuccess = true,
  }) async {
    File? localFile;
    S3UploadResult? s3Result;
    bool localFileDeleted = false;

    // Save locally
    if (saveLocally) {
      localFile = await saveToFile(testName: testName);
    }

    // Upload to S3
    if (uploadToS3 && _s3Uploader != null) {
      s3Result = await this.uploadToS3(testName: testName);

      // Delete local file after successful upload
      if (s3Result.success && deleteLocalOnUploadSuccess && localFile != null) {
        try {
          await localFile.delete();
          localFile = null; // Mark as deleted
          localFileDeleted = true;
        } catch (_) {
          // Deletion failure doesn't affect main flow
        }
      }
    }

    final result = CoverageExportResult(
      localFile: localFile,
      s3Result: s3Result,
      stats: getStats(),
      timestamp: DateTime.now(),
      localFileDeleted: localFileDeleted,
    );

    onExportComplete?.call(result);
    return result;
  }

  /// List all local coverage files
  Future<List<CoverageFileInfo>> listLocalFiles() async {
    return _storage.listCoverageFiles();
  }

  /// Get latest local coverage file
  Future<CoverageFileInfo?> getLatestLocalFile({
    CoverageFormat? format,
  }) async {
    return _storage.getLatestCoverageFile(format: format);
  }

  /// Clean up old local coverage files
  Future<int> cleanupLocalFiles({int keepCount = 10}) async {
    return _storage.cleanup(keepCount: keepCount);
  }

  /// Clear all local coverage files
  Future<int> clearLocalFiles() async {
    return _storage.clearAll();
  }

  /// Reset all coverage data (start collecting from scratch)
  void reset() {
    _collector.reset();
  }

  /// Completely clear (including source map)
  void clear() {
    _collector.clear();
  }

  /// Release resources
  void dispose() {
    _autoUploadTimer?.cancel();
    _autoUploadTimer = null;
  }

  /// Manually record line execution (usually called automatically by instrumented code)
  void recordHit(String fileId, int line) {
    CoverageCollector.hit(fileId, line);
  }

  /// Check if a specific line has been executed
  bool isLineExecuted(String fileId, int line) {
    return _collector.isLineExecuted(fileId, line);
  }
}

/// Coverage export result
class CoverageExportResult {
  final File? localFile;
  final S3UploadResult? s3Result;
  final CoverageStats stats;
  final DateTime timestamp;

  /// Whether local file was deleted after successful S3 upload
  final bool localFileDeleted;

  CoverageExportResult({
    this.localFile,
    this.s3Result,
    required this.stats,
    required this.timestamp,
    this.localFileDeleted = false,
  });

  /// Check if fully successful
  bool get isFullySuccessful =>
      (localFile != null || localFileDeleted || s3Result == null) &&
      (s3Result == null || s3Result!.success);

  /// Check if local save was successful (including deleted case)
  bool get isLocalSaveSuccessful => localFile != null || localFileDeleted;

  /// Check if S3 upload was successful
  bool get isS3UploadSuccessful => s3Result?.success ?? false;

  Map<String, dynamic> toJson() => {
        if (localFile != null) 'localPath': localFile!.path,
        if (s3Result != null) 's3': s3Result!.toJson(),
        'stats': stats.toJson(),
        'timestamp': timestamp.toIso8601String(),
        'localFileDeleted': localFileDeleted,
      };

  @override
  String toString() {
    final parts = <String>[];
    if (localFile != null) {
      parts.add('local: ${localFile!.path}');
    } else if (localFileDeleted) {
      parts.add('local: deleted after upload');
    }
    if (s3Result != null) parts.add('s3: ${s3Result!.success ? "ok" : "failed"}');
    parts.add('coverage: ${stats.coveragePercentage.toStringAsFixed(2)}%');
    return 'CoverageExportResult(${parts.join(', ')})';
  }
}
