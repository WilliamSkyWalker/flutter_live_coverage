import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flutter_live_coverage/flutter_live_coverage.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('coverage API integration test', (WidgetTester tester) async {
    // Initialize coverage API
    const sourceMap = '''
    {
      "files": {"test_file": "lib/test.dart"},
      "lines": {"test_file": [1, 2, 3, 4, 5]}
    }
    ''';

    CodeCoverageApi.instance.initialize(sourceMap);

    // Verify initialization success
    expect(CodeCoverageApi.instance.isInitialized, true);

    // Record some coverage data
    CoverageCollector.hit('test_file', 1);
    CoverageCollector.hit('test_file', 3);
    CoverageCollector.hit('test_file', 5);

    // Verify statistics
    final stats = CodeCoverageApi.instance.getStats();
    expect(stats.totalLines, 5);
    expect(stats.executedLines, 3);
    expect(stats.coveragePercentage, 60.0);

    // Generate LCOV
    final lcov = CodeCoverageApi.instance.generateLcov(testName: 'integration-test');
    expect(lcov, contains('SF:lib/test.dart'));
    expect(lcov, contains('DA:1,1'));
    expect(lcov, contains('DA:2,0'));
    expect(lcov, contains('DA:3,1'));
  });
}
