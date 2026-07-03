# Flutter Live Coverage

[English](#english) | [中文](#中文)

---

## English

A Flutter runtime code coverage plugin that supports Release mode. Collects line-level coverage through source code instrumentation at runtime, generates LCOV format files, and supports S3 upload.

### Features

- **Release Mode Support**: Collect coverage in Release builds through compile-time code instrumentation
- **Line-Level Coverage**: Precisely records execution status of each line of code
- **LCOV Format Output**: Standard format compatible with genhtml, codecov, and other tools
- **Local Storage**: Automatically saves coverage files to device local storage
- **S3 Upload**: Supports configuring AWS S3 for remote data collection
- **High Performance**: Uses BitSet and inline optimization to minimize runtime overhead

### Installation

Add dependency in `pubspec.yaml`:

```yaml
dependencies:
  flutter_live_coverage:
    git:
      url: https://github.com/WilliamSkyWalker/flutter_live_coverage.git
```

### Usage

#### 1. Instrument Your Project

Before building, use the CLI tool to instrument your project source code:

```bash
# Basic usage - in-place modification
dart run flutter_live_coverage:coverage_instrument -p ./your_flutter_app

# Output to separate directory (recommended, doesn't modify original code)
dart run flutter_live_coverage:coverage_instrument \
  -p ./your_flutter_app \
  -o ./your_flutter_app_instrumented

# Custom include/exclude patterns
dart run flutter_live_coverage:coverage_instrument \
  -p ./your_flutter_app \
  -i "lib/**.dart" \
  -e "**.g.dart" \
  -e "**.freezed.dart"
```

CLI Options:
- `-p, --project`: Flutter project root directory (default: current directory)
- `-o, --output`: Output directory (default: in-place modification)
- `-i, --include`: Glob patterns to include (default: `lib/**.dart`; note that `lib/**/*.dart` would NOT match files directly under `lib/`)
- `-e, --exclude`: Glob patterns to exclude
- `-b, --backup`: Backup original files
- `-v, --verbose`: Show verbose output

Instrumented files are tagged with a marker comment; the tool refuses to instrument an already-instrumented tree, so restore your originals (or use `--output` on a clean checkout) before re-running.

After instrumentation, the following files are generated:
- `coverage_source_map.json`: Source map file
- `lib/coverage_init.dart`: Initialization code

#### 2. Initialize in Your App

```dart
import 'package:flutter/material.dart';
import 'package:flutter_live_coverage/flutter_live_coverage.dart';
import 'coverage_init.dart'; // CLI-generated initialization file

void main() {
  // Initialize coverage collection
  initCoverage();

  // Optional: Configure S3 upload
  CodeCoverageApi.instance.configureS3(S3Config(
    bucket: 'my-coverage-bucket',
    region: 'us-west-2',
    accessKeyId: const String.fromEnvironment('AWS_ACCESS_KEY_ID'),
    secretAccessKey: const String.fromEnvironment('AWS_SECRET_ACCESS_KEY'),
    prefix: 'app-coverage', // Optional prefix
  ));

  // Optional: Enable auto upload
  CodeCoverageApi.instance.enableAutoUpload(
    interval: Duration(minutes: 5),
    testName: 'production-session',
  );

  runApp(MyApp());
}
```

#### 3. Export Coverage Data

```dart
// Get current coverage statistics
final stats = CodeCoverageApi.instance.getStats();
print('Coverage: ${stats.coveragePercentage}%');
print('Executed: ${stats.executedLines}/${stats.totalLines} lines');

// Save to local file
final file = await CodeCoverageApi.instance.saveToFile(
  testName: 'user-session-123',
);
print('Saved to: ${file.path}');

// Upload to S3
final result = await CodeCoverageApi.instance.uploadToS3(
  testName: 'user-session-123',
);
if (result.success) {
  print('Uploaded to: ${result.url}');
}

// Or export at once (local + S3)
// By default, local file is deleted after successful S3 upload
final exportResult = await CodeCoverageApi.instance.exportCoverage(
  testName: 'user-session-123',
  uploadToS3: true,
  deleteLocalOnUploadSuccess: true, // Default is true
);
```

#### 4. Build Your App

```bash
# Build with instrumented code
flutter build apk --release \
  --dart-define=AWS_ACCESS_KEY_ID=xxx \
  --dart-define=AWS_SECRET_ACCESS_KEY=xxx

# Or iOS
flutter build ios --release \
  --dart-define=AWS_ACCESS_KEY_ID=xxx \
  --dart-define=AWS_SECRET_ACCESS_KEY=xxx
```

### API Reference

#### CodeCoverageApi

Main API interface:

```dart
// Initialize
CodeCoverageApi.instance.initialize(sourceMapJson);

// S3 Configuration
CodeCoverageApi.instance.configureS3(config);
CodeCoverageApi.instance.isS3Configured; // bool

// Auto Upload (default: delete local file after successful upload)
CodeCoverageApi.instance.enableAutoUpload(
  interval: Duration(minutes: 5),
  deleteLocalOnSuccess: true,
);
CodeCoverageApi.instance.disableAutoUpload();

// Statistics
CodeCoverageApi.instance.getStats(); // CoverageStats
CodeCoverageApi.instance.getFileCoverage(fileId); // FileCoverageData?
CodeCoverageApi.instance.getAllFileCoverage(); // List<FileCoverageData>

// Generate Reports
CodeCoverageApi.instance.generateLcov(testName: 'test'); // String
CodeCoverageApi.instance.generateJson(testName: 'test'); // String

// File Operations
CodeCoverageApi.instance.saveToFile(); // Future<File>
CodeCoverageApi.instance.uploadToS3(); // Future<S3UploadResult>
CodeCoverageApi.instance.exportCoverage(); // Future<CoverageExportResult>
CodeCoverageApi.instance.listLocalFiles(); // Future<List<CoverageFileInfo>>
CodeCoverageApi.instance.cleanupLocalFiles(keepCount: 10);

// Reset
CodeCoverageApi.instance.reset(); // Clear execution data, keep source map
CodeCoverageApi.instance.clear(); // Complete clear
```

#### S3Config

```dart
S3Config(
  bucket: 'bucket-name',
  region: 'us-west-2',
  accessKeyId: 'AKIA...',
  secretAccessKey: 'secret',
  sessionToken: null, // Optional, for temporary credentials
  prefix: 'coverage', // Optional, object key prefix
  endpoint: null, // Optional, custom endpoint for S3-compatible services
  usePathStyle: false, // Whether to use path style
)
```

### LCOV Output Format

Generated LCOV file format:

```
TN:test-name
SF:lib/main.dart
FNF:0
FNH:0
DA:1,1
DA:5,1
DA:10,0
LF:3
LH:2
end_of_record
```

Process with standard tools:

```bash
# Generate HTML report
genhtml coverage.lcov -o coverage_report

# Upload to Codecov
codecov -f coverage.lcov
```

### Known Limitations

- **Expression-bodied functions (`=>`) without a written return type**: named functions and methods that omit their return type (e.g. `f() => ...;` or an `@override` without a type) are not tracked — an override may inherit `void`, which is invisible without type resolution. Declare return types to have them tracked. Typed functions, getters, setters, factory constructors and lambdas written with `=>` **are** tracked (rewritten to an equivalent block body).
- **`case`/`default` labels** are not tracked (instrumenting them would break empty fall-through cases); the statements inside case bodies are tracked individually instead. The condition line of an `else if` is likewise not tracked, though its body is.
- Coverage is **binary** (hit/miss) per line; execution counts are not collected.

### Notes

1. **Performance Impact**: Code instrumentation adds about 5-10% to code size, runtime performance impact is minimal (using BitSet and inline optimization)

2. **Exclude Generated Code**: Recommended to exclude `.g.dart`, `.freezed.dart`, and other generated code files

3. **Security**: Anything shipped in a release binary can be extracted, including `--dart-define` values. Never embed long-lived AWS credentials in a distributed app - prefer STS temporary credentials (supported via `sessionToken`), pre-signed upload URLs issued by your backend, or restrict the IAM policy to write-only access on a dedicated bucket for internal test builds.

4. **Storage Cleanup**: Periodically call `cleanupLocalFiles()` to clean up old coverage files

5. **Dependencies**: the CLI's dependencies (`analyzer`, `args`, `glob`) are resolved into apps that depend on this package. This is required for `dart run flutter_live_coverage:coverage_instrument` to work from the host project; unused code is tree-shaken from release builds.

### License

BSD-3-Clause License

---

## 中文

一个支持 Release 模式的 Flutter 运行时代码覆盖率收集插件。通过源代码插桩在运行时收集行级别覆盖率，生成 LCOV 格式文件，并支持 S3 上传。

### 功能特性

- **Release 模式支持**：通过编译时代码插桩，支持在 Release 打包后收集覆盖率
- **行级别覆盖率**：精确记录每一行代码的执行情况
- **LCOV 格式输出**：标准格式，兼容 genhtml、codecov 等工具
- **本地存储**：自动保存覆盖率文件到设备本地
- **S3 上传**：支持配置 AWS S3 进行远程数据收集
- **高性能**：使用 BitSet 和内联优化，最小化运行时开销

### 安装

在 `pubspec.yaml` 中添加依赖：

```yaml
dependencies:
  flutter_live_coverage:
    git:
      url: https://github.com/WilliamSkyWalker/flutter_live_coverage.git
```

### 使用方法

#### 1. 对项目进行代码插桩

在构建之前，使用 CLI 工具对项目源代码进行插桩：

```bash
# 基本用法 - 原地修改
dart run flutter_live_coverage:coverage_instrument -p ./your_flutter_app

# 输出到单独目录（推荐，不修改原始代码）
dart run flutter_live_coverage:coverage_instrument \
  -p ./your_flutter_app \
  -o ./your_flutter_app_instrumented

# 自定义包含/排除模式
dart run flutter_live_coverage:coverage_instrument \
  -p ./your_flutter_app \
  -i "lib/**.dart" \
  -e "**.g.dart" \
  -e "**.freezed.dart"
```

CLI 选项：
- `-p, --project`: Flutter 项目根目录（默认当前目录）
- `-o, --output`: 输出目录（默认原地修改）
- `-i, --include`: 要包含的 glob 模式（默认 `lib/**.dart`；注意 `lib/**/*.dart` 不会匹配 `lib/` 顶层的文件）
- `-e, --exclude`: 要排除的 glob 模式
- `-b, --backup`: 备份原始文件
- `-v, --verbose`: 显示详细输出

插桩后的文件会带有标记注释；工具检测到已插桩的代码会拒绝再次插桩，请先恢复原始代码（或对干净的代码使用 `--output`）再重新运行。

插桩后会生成：
- `coverage_source_map.json`: 源码映射文件
- `lib/coverage_init.dart`: 初始化代码

#### 2. 在应用中初始化

```dart
import 'package:flutter/material.dart';
import 'package:flutter_live_coverage/flutter_live_coverage.dart';
import 'coverage_init.dart'; // CLI 生成的初始化文件

void main() {
  // 初始化覆盖率收集
  initCoverage();

  // 可选：配置 S3 上传
  CodeCoverageApi.instance.configureS3(S3Config(
    bucket: 'my-coverage-bucket',
    region: 'us-west-2',
    accessKeyId: const String.fromEnvironment('AWS_ACCESS_KEY_ID'),
    secretAccessKey: const String.fromEnvironment('AWS_SECRET_ACCESS_KEY'),
    prefix: 'app-coverage', // 可选前缀
  ));

  // 可选：启用自动上传
  CodeCoverageApi.instance.enableAutoUpload(
    interval: Duration(minutes: 5),
    testName: 'production-session',
  );

  runApp(MyApp());
}
```

#### 3. 导出覆盖率数据

```dart
// 获取当前覆盖率统计
final stats = CodeCoverageApi.instance.getStats();
print('Coverage: ${stats.coveragePercentage}%');
print('Executed: ${stats.executedLines}/${stats.totalLines} lines');

// 保存到本地文件
final file = await CodeCoverageApi.instance.saveToFile(
  testName: 'user-session-123',
);
print('Saved to: ${file.path}');

// 上传到 S3
final result = await CodeCoverageApi.instance.uploadToS3(
  testName: 'user-session-123',
);
if (result.success) {
  print('Uploaded to: ${result.url}');
}

// 或者一次性导出（本地 + S3）
// 默认 S3 上传成功后会自动删除本地文件以节省空间
final exportResult = await CodeCoverageApi.instance.exportCoverage(
  testName: 'user-session-123',
  uploadToS3: true,
  deleteLocalOnUploadSuccess: true, // 默认为 true
);
```

#### 4. 构建应用

```bash
# 使用插桩后的代码构建
flutter build apk --release \
  --dart-define=AWS_ACCESS_KEY_ID=xxx \
  --dart-define=AWS_SECRET_ACCESS_KEY=xxx

# 或者 iOS
flutter build ios --release \
  --dart-define=AWS_ACCESS_KEY_ID=xxx \
  --dart-define=AWS_SECRET_ACCESS_KEY=xxx
```

### API 参考

#### CodeCoverageApi

主要的 API 接口：

```dart
// 初始化
CodeCoverageApi.instance.initialize(sourceMapJson);

// S3 配置
CodeCoverageApi.instance.configureS3(config);
CodeCoverageApi.instance.isS3Configured; // bool

// 自动上传（默认上传成功后删除本地文件）
CodeCoverageApi.instance.enableAutoUpload(
  interval: Duration(minutes: 5),
  deleteLocalOnSuccess: true,
);
CodeCoverageApi.instance.disableAutoUpload();

// 统计信息
CodeCoverageApi.instance.getStats(); // CoverageStats
CodeCoverageApi.instance.getFileCoverage(fileId); // FileCoverageData?
CodeCoverageApi.instance.getAllFileCoverage(); // List<FileCoverageData>

// 生成报告
CodeCoverageApi.instance.generateLcov(testName: 'test'); // String
CodeCoverageApi.instance.generateJson(testName: 'test'); // String

// 文件操作
CodeCoverageApi.instance.saveToFile(); // Future<File>
CodeCoverageApi.instance.uploadToS3(); // Future<S3UploadResult>
CodeCoverageApi.instance.exportCoverage(); // Future<CoverageExportResult>
CodeCoverageApi.instance.listLocalFiles(); // Future<List<CoverageFileInfo>>
CodeCoverageApi.instance.cleanupLocalFiles(keepCount: 10);

// 重置
CodeCoverageApi.instance.reset(); // 清除执行数据，保留源码映射
CodeCoverageApi.instance.clear(); // 完全清除
```

#### S3Config

```dart
S3Config(
  bucket: 'bucket-name',
  region: 'us-west-2',
  accessKeyId: 'AKIA...',
  secretAccessKey: 'secret',
  sessionToken: null, // 可选，用于临时凭证
  prefix: 'coverage', // 可选，对象键前缀
  endpoint: null, // 可选，自定义 endpoint（用于 S3 兼容服务）
  usePathStyle: false, // 是否使用 path style
)
```

### LCOV 输出格式

生成的 LCOV 文件格式如下：

```
TN:test-name
SF:lib/main.dart
FNF:0
FNH:0
DA:1,1
DA:5,1
DA:10,0
LF:3
LH:2
end_of_record
```

可以使用标准工具处理：

```bash
# 生成 HTML 报告
genhtml coverage.lcov -o coverage_report

# 上传到 Codecov
codecov -f coverage.lcov
```

### 已知限制

- **未声明返回类型的表达式函数体（`=>`）**：省略返回类型的具名函数/方法（如 `f() => ...;` 或未写类型的 `@override`）不会被统计——override 可能继承 `void` 返回类型，而不做类型解析无法看到。为函数声明返回类型即可被统计。声明了类型的函数、getter、setter、factory 构造函数以及 lambda 的 `=>` 体**都会**被统计（改写为等价的块体）。
- **`case`/`default` 标签行**不被统计（对其插桩会破坏空 case 的 fall-through 语义）；case 体内的语句会被逐条统计。`else if` 的条件行同样不统计，但其分支体会被统计。
- 覆盖率为**二值**（命中/未命中），不收集执行次数。

### 注意事项

1. **性能影响**：代码插桩会增加约 5-10% 的代码体积，运行时性能影响很小（使用 BitSet 和内联优化）

2. **排除生成代码**：建议排除 `.g.dart`、`.freezed.dart` 等生成的代码文件

3. **安全性**：Release 包中的任何内容（包括 `--dart-define` 的值）都可以被解包提取。不要在分发的应用中内置长期有效的 AWS 凭证——优先使用 STS 临时凭证（通过 `sessionToken` 支持）、由后端签发的预签名上传 URL，或者对内部测试包将 IAM 策略限制为专用 bucket 的只写权限。

4. **存储清理**：定期调用 `cleanupLocalFiles()` 清理旧的覆盖率文件

5. **依赖说明**：CLI 的依赖（`analyzer`、`args`、`glob`）会进入宿主应用的依赖解析。这是让 `dart run flutter_live_coverage:coverage_instrument` 能在宿主项目中运行的必要条件；未使用的代码会在 release 构建中被 tree-shake 掉。

### 许可证

BSD-3-Clause License
