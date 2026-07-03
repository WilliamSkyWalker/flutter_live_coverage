import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_live_coverage/flutter_live_coverage.dart';

void main() {
  group('CoverageCollector', () {
    setUp(() {
      // Clear state before each test
      CoverageCollector.instance.clear();
    });

    test('should initialize with source map', () {
      const sourceMap = '''
      {
        "files": {"abc123": "lib/main.dart"},
        "lines": {"abc123": [1, 5, 10, 15]}
      }
      ''';

      CoverageCollector.instance.loadSourceMap(sourceMap);

      expect(CoverageCollector.instance.isInitialized, true);
      expect(CoverageCollector.instance.trackedFilesCount, 1);
    });

    test('should record line execution', () {
      const sourceMap = '''
      {
        "files": {"abc123": "lib/main.dart"},
        "lines": {"abc123": [1, 5, 10, 15]}
      }
      ''';

      CoverageCollector.instance.loadSourceMap(sourceMap);

      // Record line execution
      CoverageCollector.hit('abc123', 1);
      CoverageCollector.hit('abc123', 5);

      expect(CoverageCollector.instance.isLineExecuted('abc123', 1), true);
      expect(CoverageCollector.instance.isLineExecuted('abc123', 5), true);
      expect(CoverageCollector.instance.isLineExecuted('abc123', 10), false);
    });

    test('should calculate coverage stats', () {
      const sourceMap = '''
      {
        "files": {"abc123": "lib/main.dart"},
        "lines": {"abc123": [1, 5, 10, 15]}
      }
      ''';

      CoverageCollector.instance.loadSourceMap(sourceMap);

      // Execute 2 lines
      CoverageCollector.hit('abc123', 1);
      CoverageCollector.hit('abc123', 5);

      final stats = CoverageCollector.instance.getStats();

      expect(stats.totalFiles, 1);
      expect(stats.totalLines, 4);
      expect(stats.executedLines, 2);
      expect(stats.coveragePercentage, 50.0);
    });

    test('should record lines whose number is a multiple of 8 (BitSet boundary)', () {
      // Regression: byteSize was (maxLine + 7) ~/ 8, which dropped the hit on
      // the last line when maxLine % 8 == 0
      const sourceMap = '''
      {
        "files": {"abc123": "lib/main.dart"},
        "lines": {"abc123": [1, 8, 16]}
      }
      ''';

      CoverageCollector.instance.loadSourceMap(sourceMap);

      CoverageCollector.hit('abc123', 1);
      CoverageCollector.hit('abc123', 8);
      CoverageCollector.hit('abc123', 16);

      expect(CoverageCollector.instance.isLineExecuted('abc123', 1), true);
      expect(CoverageCollector.instance.isLineExecuted('abc123', 8), true);
      expect(CoverageCollector.instance.isLineExecuted('abc123', 16), true);
    });

    test('should reset coverage data', () {
      const sourceMap = '''
      {
        "files": {"abc123": "lib/main.dart"},
        "lines": {"abc123": [1, 5, 10, 15]}
      }
      ''';

      CoverageCollector.instance.loadSourceMap(sourceMap);

      CoverageCollector.hit('abc123', 1);
      expect(CoverageCollector.instance.isLineExecuted('abc123', 1), true);

      CoverageCollector.instance.reset();

      expect(CoverageCollector.instance.isLineExecuted('abc123', 1), false);
      // Source map still exists
      expect(CoverageCollector.instance.isInitialized, true);
    });
  });

  group('LcovGenerator', () {
    setUp(() {
      CoverageCollector.instance.clear();
    });

    test('should generate LCOV format', () {
      const sourceMap = '''
      {
        "files": {"abc123": "lib/main.dart"},
        "lines": {"abc123": [1, 5, 10]}
      }
      ''';

      CoverageCollector.instance.loadSourceMap(sourceMap);
      CoverageCollector.hit('abc123', 1);
      CoverageCollector.hit('abc123', 5);

      final generator = LcovGenerator(CoverageCollector.instance);
      final lcov = generator.generate(testName: 'test-run');

      expect(lcov, contains('TN:test-run'));
      expect(lcov, contains('SF:lib/main.dart'));
      expect(lcov, contains('DA:1,1'));
      expect(lcov, contains('DA:5,1'));
      expect(lcov, contains('DA:10,0'));
      expect(lcov, contains('LF:3'));
      expect(lcov, contains('LH:2'));
      expect(lcov, contains('end_of_record'));
    });
  });

  group('CodeCoverageApi', () {
    setUp(() {
      // Reset API and collector
      CodeCoverageApi.resetInstance();
      CoverageCollector.instance.clear();
    });

    test('should be singleton', () {
      final api1 = CodeCoverageApi.instance;
      final api2 = CodeCoverageApi.instance;

      expect(identical(api1, api2), true);
    });

    test('should initialize and generate coverage', () {
      const sourceMap = '''
      {
        "files": {"file1": "lib/a.dart", "file2": "lib/b.dart"},
        "lines": {"file1": [1, 2, 3], "file2": [10, 20]}
      }
      ''';

      final api = CodeCoverageApi.instance;
      api.initialize(sourceMap);

      expect(api.isInitialized, true);

      // Record some lines
      api.recordHit('file1', 1);
      api.recordHit('file2', 10);

      final stats = api.getStats();
      expect(stats.totalFiles, 2);
      expect(stats.totalLines, 5);
      expect(stats.executedLines, 2);
    });

    test('should not be S3 configured by default', () {
      final api = CodeCoverageApi.instance;
      expect(api.isS3Configured, false);
    });
  });

  group('S3Config', () {
    test('should create from JSON', () {
      final json = {
        'bucket': 'test-bucket',
        'region': 'us-west-2',
        'accessKeyId': 'AKIATEST',
        'secretAccessKey': 'secret123',
        'prefix': 'coverage',
      };

      final config = S3Config.fromJson(json);

      expect(config.bucket, 'test-bucket');
      expect(config.region, 'us-west-2');
      expect(config.accessKeyId, 'AKIATEST');
      expect(config.secretAccessKey, 'secret123');
      expect(config.prefix, 'coverage');
    });

    test('should generate correct S3 URL', () {
      final config = S3Config(
        bucket: 'my-bucket',
        region: 'us-east-1',
        accessKeyId: 'key',
        secretAccessKey: 'secret',
        prefix: 'data',
      );

      final url = config.getObjectUrl('test.lcov');
      expect(url, 'https://my-bucket.s3.us-east-1.amazonaws.com/data/test.lcov');
    });
  });
}
