import 'dart:convert';

/// Source map that records file ID to path and executable lines mapping
class SourceMap {
  /// File ID -> original file path
  final Map<String, String> fileIdToPath = {};

  /// File ID -> executable line numbers
  final Map<String, List<int>> fileIdToLines = {};

  /// Add file mapping
  void addFile(String fileId, String filePath, List<int> executableLines) {
    fileIdToPath[fileId] = filePath;
    fileIdToLines[fileId] = executableLines;
  }

  /// Get total file count
  int get fileCount => fileIdToPath.length;

  /// Get total executable lines count
  int get totalLines {
    int total = 0;
    for (final lines in fileIdToLines.values) {
      total += lines.length;
    }
    return total;
  }

  /// Serialize to JSON for runtime use
  String toJson() {
    return jsonEncode({
      'files': fileIdToPath,
      'lines': fileIdToLines,
    });
  }

  /// Serialize to formatted JSON (for debugging)
  String toPrettyJson() {
    final encoder = const JsonEncoder.withIndent('  ');
    return encoder.convert({
      'files': fileIdToPath,
      'lines': fileIdToLines,
    });
  }

  /// Deserialize from JSON
  static SourceMap fromJson(String json) {
    final data = jsonDecode(json) as Map<String, dynamic>;
    final sourceMap = SourceMap();

    final files = data['files'] as Map<String, dynamic>;
    final lines = data['lines'] as Map<String, dynamic>;

    files.forEach((id, path) {
      sourceMap.fileIdToPath[id] = path as String;
    });

    lines.forEach((id, lineList) {
      sourceMap.fileIdToLines[id] =
          (lineList as List).map((e) => e as int).toList();
    });

    return sourceMap;
  }

  /// Merge another SourceMap
  void merge(SourceMap other) {
    fileIdToPath.addAll(other.fileIdToPath);
    fileIdToLines.addAll(other.fileIdToLines);
  }

  /// Clear all mappings
  void clear() {
    fileIdToPath.clear();
    fileIdToLines.clear();
  }

  @override
  String toString() =>
      'SourceMap(files: $fileCount, totalLines: $totalLines)';
}
