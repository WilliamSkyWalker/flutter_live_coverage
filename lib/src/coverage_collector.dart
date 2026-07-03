import 'dart:convert';
import 'dart:typed_data';

/// Lightweight coverage collector optimized to minimize runtime overhead
class CoverageCollector {
  static final CoverageCollector instance = CoverageCollector._();

  CoverageCollector._();

  /// File ID -> BitSet of executed lines
  /// Uses typed data for memory efficiency
  final Map<String, Uint8List> _executedLines = {};

  /// Source map loaded from instrumentation
  final Map<String, String> _fileIdToPath = {};
  final Map<String, List<int>> _fileIdToExecutableLines = {};

  /// Maximum line number per file (for BitSet sizing)
  final Map<String, int> _maxLinePerFile = {};

  bool _isInitialized = false;

  /// Whether initialized
  bool get isInitialized => _isInitialized;

  /// Get number of tracked files
  int get trackedFilesCount => _fileIdToPath.length;

  /// Ultra-lightweight hit recording (called from instrumented code)
  /// Must be as fast as possible
  @pragma('vm:prefer-inline')
  static void hit(String fileId, int line) {
    instance._recordHit(fileId, line);
  }

  @pragma('vm:prefer-inline')
  void _recordHit(String fileId, int line) {
    var bitSet = _executedLines[fileId];
    if (bitSet == null) {
      // Lazy initialization of BitSet
      // Line L lives in byte L ~/ 8, so maxLine needs maxLine ~/ 8 + 1 bytes
      // ((maxLine + 7) ~/ 8 loses the last line when maxLine % 8 == 0)
      final maxLine = _maxLinePerFile[fileId] ?? 10000;
      final byteSize = maxLine ~/ 8 + 1;
      bitSet = Uint8List(byteSize);
      _executedLines[fileId] = bitSet;
    }

    // Set the bit for the line
    final byteIndex = line ~/ 8;
    final bitIndex = line % 8;
    if (byteIndex < bitSet.length) {
      bitSet[byteIndex] |= (1 << bitIndex);
    }
  }

  /// Load source map from JSON
  void loadSourceMap(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;

    _fileIdToPath.clear();
    _fileIdToPath.addAll(Map<String, String>.from(data['files'] as Map));

    final lines = data['lines'] as Map<String, dynamic>;
    _fileIdToExecutableLines.clear();
    lines.forEach((id, lineList) {
      final lineNumbers = (lineList as List).map((e) => e as int).toList();
      _fileIdToExecutableLines[id] = lineNumbers;

      // Calculate max line number for BitSet sizing
      if (lineNumbers.isNotEmpty) {
        _maxLinePerFile[id] = lineNumbers.reduce((a, b) => a > b ? a : b);
      }
    });

    _isInitialized = true;
  }

  /// Check if a specific line has been executed
  bool isLineExecuted(String fileId, int line) {
    final bitSet = _executedLines[fileId];
    if (bitSet == null) return false;

    final byteIndex = line ~/ 8;
    final bitIndex = line % 8;
    if (byteIndex >= bitSet.length) return false;

    return (bitSet[byteIndex] & (1 << bitIndex)) != 0;
  }

  /// Get coverage statistics
  CoverageStats getStats() {
    int totalLines = 0;
    int executedLines = 0;

    _fileIdToExecutableLines.forEach((fileId, lines) {
      totalLines += lines.length;
      for (final line in lines) {
        if (isLineExecuted(fileId, line)) {
          executedLines++;
        }
      }
    });

    return CoverageStats(
      totalFiles: _fileIdToExecutableLines.length,
      totalLines: totalLines,
      executedLines: executedLines,
      coveragePercentage:
          totalLines > 0 ? (executedLines / totalLines * 100) : 0.0,
    );
  }

  /// Get detailed coverage data for a specific file
  FileCoverageData? getFileCoverage(String fileId) {
    final filePath = _fileIdToPath[fileId];
    final executableLines = _fileIdToExecutableLines[fileId];

    if (filePath == null || executableLines == null) return null;

    final executedLineSet = <int>{};
    for (final line in executableLines) {
      if (isLineExecuted(fileId, line)) {
        executedLineSet.add(line);
      }
    }

    return FileCoverageData(
      fileId: fileId,
      filePath: filePath,
      executableLines: executableLines,
      executedLines: executedLineSet.toList()..sort(),
    );
  }

  /// Get coverage data for all files
  List<FileCoverageData> getAllFileCoverage() {
    return _fileIdToPath.keys
        .map((fileId) => getFileCoverage(fileId))
        .whereType<FileCoverageData>()
        .toList();
  }

  /// Get file ID to path mapping
  Map<String, String> get fileIdToPath => Map.unmodifiable(_fileIdToPath);

  /// Get file ID to executable lines mapping
  Map<String, List<int>> get fileIdToExecutableLines =>
      Map.unmodifiable(_fileIdToExecutableLines);

  /// Reset all coverage data
  void reset() {
    _executedLines.clear();
  }

  /// Completely clear (including source map)
  void clear() {
    _executedLines.clear();
    _fileIdToPath.clear();
    _fileIdToExecutableLines.clear();
    _maxLinePerFile.clear();
    _isInitialized = false;
  }
}

/// Coverage statistics
class CoverageStats {
  final int totalFiles;
  final int totalLines;
  final int executedLines;
  final double coveragePercentage;

  CoverageStats({
    required this.totalFiles,
    required this.totalLines,
    required this.executedLines,
    required this.coveragePercentage,
  });

  Map<String, dynamic> toJson() => {
        'totalFiles': totalFiles,
        'totalLines': totalLines,
        'executedLines': executedLines,
        'coveragePercentage': coveragePercentage,
      };

  @override
  String toString() =>
      'CoverageStats(files: $totalFiles, lines: $executedLines/$totalLines, coverage: ${coveragePercentage.toStringAsFixed(2)}%)';
}

/// Coverage data for a single file
class FileCoverageData {
  final String fileId;
  final String filePath;
  final List<int> executableLines;
  final List<int> executedLines;

  FileCoverageData({
    required this.fileId,
    required this.filePath,
    required this.executableLines,
    required this.executedLines,
  });

  double get coveragePercentage => executableLines.isNotEmpty
      ? (executedLines.length / executableLines.length * 100)
      : 0.0;

  Map<String, dynamic> toJson() => {
        'fileId': fileId,
        'filePath': filePath,
        'executableLines': executableLines,
        'executedLines': executedLines,
        'coveragePercentage': coveragePercentage,
      };

  @override
  String toString() =>
      'FileCoverageData($filePath: ${executedLines.length}/${executableLines.length} lines, ${coveragePercentage.toStringAsFixed(2)}%)';
}
