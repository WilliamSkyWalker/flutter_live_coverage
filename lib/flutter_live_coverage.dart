/// Flutter运行时代码覆盖率插件
///
/// 此插件提供以下功能：
/// - 运行时代码覆盖率收集（支持Release模式）
/// - LCOV格式覆盖率报告生成
/// - 本地文件存储
/// - AWS S3上传支持
///
/// ## 快速开始
///
/// 1. 使用CLI工具对项目进行插桩：
/// ```bash
/// dart run flutter_live_coverage:coverage_instrument -p ./your_app
/// ```
///
/// 2. 在应用中初始化覆盖率收集：
/// ```dart
/// import 'package:flutter_live_coverage/flutter_live_coverage.dart';
/// import 'coverage_init.dart'; // CLI生成的初始化文件
///
/// void main() {
///   initCoverage(); // 初始化覆盖率收集
///
///   // 可选：配置S3上传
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
/// 3. 导出覆盖率数据：
/// ```dart
/// final result = await CodeCoverageApi.instance.exportCoverage();
/// print('Coverage: ${result.stats.coveragePercentage}%');
/// ```
library;

// 核心组件
export 'src/coverage_collector.dart';
export 'src/lcov_generator.dart';

// 存储
export 'src/storage/coverage_storage.dart';

// S3上传
export 'src/s3/s3_config.dart';
export 'src/s3/s3_uploader.dart';

// 插桩工具（仅用于CLI）
export 'src/instrumenter/source_map.dart';
export 'src/instrumenter/dart_parser.dart';
export 'src/instrumenter/code_instrumenter.dart';

// 主API
export 'src/api/coverage_api.dart';
