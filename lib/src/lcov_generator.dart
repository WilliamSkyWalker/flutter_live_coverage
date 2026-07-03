import 'dart:convert';

import 'coverage_collector.dart';

/// LCOV format coverage report generator
class LcovGenerator {
  final CoverageCollector collector;

  LcovGenerator(this.collector);

  /// Generate LCOV format string from coverage data
  String generate({String? testName}) {
    final buffer = StringBuffer();

    // Test name (optional)
    buffer.writeln('TN:${testName ?? ''}');

    final allCoverage = collector.getAllFileCoverage();

    for (final fileCoverage in allCoverage) {
      // Source file path
      buffer.writeln('SF:${fileCoverage.filePath}');

      // Function coverage (we only track line level, so skip FN/FNDA)
      // FNF (functions found) and FNH (functions hit) - set to 0
      buffer.writeln('FNF:0');
      buffer.writeln('FNH:0');

      // Line execution data (DA records)
      // Format: DA:line_number,execution_count
      final executedSet = fileCoverage.executedLines.toSet();

      for (final line in fileCoverage.executableLines) {
        final executed = executedSet.contains(line) ? 1 : 0;
        buffer.writeln('DA:$line,$executed');
      }

      // Lines found (LF) and lines hit (LH)
      buffer.writeln('LF:${fileCoverage.executableLines.length}');
      buffer.writeln('LH:${fileCoverage.executedLines.length}');

      // End of record
      buffer.writeln('end_of_record');
    }

    return buffer.toString();
  }

  /// Generate LCOV with execution counts (if we track counts)
  /// Currently we only track hit/miss (binary)
  String generateWithCounts() {
    // Same as generate() since we use binary tracking
    return generate();
  }

  /// Generate JSON format coverage report
  String generateJson({String? testName}) {
    final allCoverage = collector.getAllFileCoverage();
    final stats = collector.getStats();

    final data = {
      'testName': testName ?? '',
      'timestamp': DateTime.now().toIso8601String(),
      'summary': stats.toJson(),
      'files': allCoverage.map((f) => f.toJson()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(data);
  }
}
