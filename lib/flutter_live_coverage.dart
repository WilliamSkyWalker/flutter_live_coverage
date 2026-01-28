/// Flutter Runtime Code Coverage Plugin
///
/// This plugin provides the following features:
/// - Runtime code coverage collection (supports Release mode)
/// - LCOV format coverage report generation
/// - Local file storage
/// - AWS S3 upload support
///
/// ## Quick Start
///
/// 1. Instrument your project using the CLI tool:
/// ```bash
/// dart run flutter_live_coverage:coverage_instrument -p ./your_app
/// ```
///
/// 2. Initialize coverage collection in your app:
/// ```dart
/// import 'package:flutter_live_coverage/flutter_live_coverage.dart';
/// import 'coverage_init.dart'; // CLI-generated initialization file
///
/// void main() {
///   initCoverage(); // Initialize coverage collection
///
///   // Optional: Configure S3 upload
///   CodeCoverageApi.instance.configureS3(S3Config(
///     bucket: 'my-bucket',
///     region: 'us-west-2',
///     accessKeyId: 'xxx',
///     secretAccessKey: 'xxx',
///   ));
///
///   runApp(MyApp());
/// }
/// ```
///
/// 3. Export coverage data:
/// ```dart
/// final result = await CodeCoverageApi.instance.exportCoverage();
/// print('Coverage: ${result.stats.coveragePercentage}%');
/// ```
library;

// Core components
export 'src/coverage_collector.dart';
export 'src/lcov_generator.dart';

// Storage
export 'src/storage/coverage_storage.dart';

// S3 upload
export 'src/s3/s3_config.dart';
export 'src/s3/s3_uploader.dart';

// Instrumentation tools (CLI only)
export 'src/instrumenter/source_map.dart';
export 'src/instrumenter/dart_parser.dart';
export 'src/instrumenter/code_instrumenter.dart';

// Main API
export 'src/api/coverage_api.dart';
