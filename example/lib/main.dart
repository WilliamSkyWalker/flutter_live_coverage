import 'package:flutter/material.dart';
import 'package:flutter_live_coverage/flutter_live_coverage.dart';

// 注意：在实际使用中，您需要先运行插桩命令：
// dart run code_coverage:coverage_instrument -p ./your_app
// 然后导入生成的 coverage_init.dart 文件

void main() {
  // 示例：使用内联源码映射初始化（实际项目中使用生成的文件）
  _initDemoCoverage();

  runApp(const MyApp());
}

/// 演示用的覆盖率初始化
void _initDemoCoverage() {
  // 在实际项目中，您应该使用CLI生成的初始化代码：
  // import 'coverage_init.dart';
  // initCoverage();

  // 这里我们使用一个空的源码映射进行演示
  const demoSourceMap = '''
  {
    "files": {},
    "lines": {}
  }
  ''';

  CodeCoverageApi.instance.initialize(demoSourceMap);
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Code Coverage Demo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const CoverageDemoPage(),
    );
  }
}

class CoverageDemoPage extends StatefulWidget {
  const CoverageDemoPage({super.key});

  @override
  State<CoverageDemoPage> createState() => _CoverageDemoPageState();
}

class _CoverageDemoPageState extends State<CoverageDemoPage> {
  final _api = CodeCoverageApi.instance;
  CoverageStats? _stats;
  String _status = '就绪';
  bool _isLoading = false;
  List<CoverageFileInfo> _localFiles = [];

  @override
  void initState() {
    super.initState();
    _refreshStats();
    _loadLocalFiles();
  }

  void _refreshStats() {
    setState(() {
      _stats = _api.getStats();
    });
  }

  Future<void> _loadLocalFiles() async {
    final files = await _api.listLocalFiles();
    setState(() {
      _localFiles = files;
    });
  }

  Future<void> _saveLocally() async {
    setState(() {
      _isLoading = true;
      _status = '正在保存...';
    });

    try {
      final file = await _api.saveToFile(testName: 'demo-test');
      setState(() {
        _status = '已保存: ${file.path}';
      });
      await _loadLocalFiles();
    } catch (e) {
      setState(() {
        _status = '保存失败: $e';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _configureS3() async {
    // 显示配置对话框
    final result = await showDialog<S3Config>(
      context: context,
      builder: (context) => const S3ConfigDialog(),
    );

    if (result != null) {
      _api.configureS3(result);
      setState(() {
        _status = 'S3已配置: ${result.bucket}';
      });
    }
  }

  Future<void> _uploadToS3() async {
    if (!_api.isS3Configured) {
      setState(() {
        _status = '请先配置S3';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _status = '正在上传到S3...';
    });

    try {
      final result = await _api.uploadToS3(testName: 'demo-test');
      setState(() {
        if (result.success) {
          _status = '上传成功: ${result.url}';
        } else {
          _status = '上传失败: ${result.error}';
        }
      });
    } catch (e) {
      setState(() {
        _status = '上传错误: $e';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _exportAll() async {
    setState(() {
      _isLoading = true;
      _status = '正在导出...';
    });

    try {
      final result = await _api.exportCoverage(
        testName: 'demo-export',
        uploadToS3: _api.isS3Configured,
        // S3上传成功后自动删除本地文件以节省空间
        deleteLocalOnUploadSuccess: _api.isS3Configured,
      );

      setState(() {
        final parts = <String>[];
        if (result.localFileDeleted) {
          parts.add('本地: 已上传后删除');
        } else if (result.localFile != null) {
          parts.add('本地: 已保存');
        }
        if (result.s3Result != null) {
          parts.add('S3: ${result.s3Result!.success ? "成功" : "失败"}');
        }
        parts.add('覆盖率: ${result.stats.coveragePercentage.toStringAsFixed(2)}%');
        _status = parts.join(', ');
      });
      await _loadLocalFiles();
    } catch (e) {
      setState(() {
        _status = '导出失败: $e';
      });
    } finally {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _resetCoverage() {
    _api.reset();
    _refreshStats();
    setState(() {
      _status = '覆盖率数据已重置';
    });
  }

  Future<void> _cleanupFiles() async {
    final count = await _api.cleanupLocalFiles(keepCount: 5);
    await _loadLocalFiles();
    setState(() {
      _status = '已清理 $count 个旧文件';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Code Coverage Demo'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 统计信息卡片
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '覆盖率统计',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    if (_stats != null) ...[
                      Text('文件数: ${_stats!.totalFiles}'),
                      Text('总行数: ${_stats!.totalLines}'),
                      Text('已执行行: ${_stats!.executedLines}'),
                      Text(
                        '覆盖率: ${_stats!.coveragePercentage.toStringAsFixed(2)}%',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ] else
                      const Text('无数据'),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                      onPressed: _refreshStats,
                      icon: const Icon(Icons.refresh),
                      label: const Text('刷新'),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 操作按钮
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '操作',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ElevatedButton.icon(
                          onPressed: _isLoading ? null : _saveLocally,
                          icon: const Icon(Icons.save),
                          label: const Text('保存本地'),
                        ),
                        ElevatedButton.icon(
                          onPressed: _configureS3,
                          icon: Icon(
                            _api.isS3Configured
                                ? Icons.cloud_done
                                : Icons.cloud_off,
                          ),
                          label: const Text('配置S3'),
                        ),
                        ElevatedButton.icon(
                          onPressed:
                              _isLoading || !_api.isS3Configured
                                  ? null
                                  : _uploadToS3,
                          icon: const Icon(Icons.cloud_upload),
                          label: const Text('上传S3'),
                        ),
                        ElevatedButton.icon(
                          onPressed: _isLoading ? null : _exportAll,
                          icon: const Icon(Icons.import_export),
                          label: const Text('导出全部'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _resetCoverage,
                          icon: const Icon(Icons.restart_alt),
                          label: const Text('重置'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 状态显示
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '状态',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    if (_isLoading)
                      const LinearProgressIndicator()
                    else
                      Text(_status),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 本地文件列表
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '本地文件 (${_localFiles.length})',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        IconButton(
                          onPressed: _cleanupFiles,
                          icon: const Icon(Icons.delete_sweep),
                          tooltip: '清理旧文件',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (_localFiles.isEmpty)
                      const Text('暂无保存的文件')
                    else
                      ...List.generate(
                        _localFiles.length > 5 ? 5 : _localFiles.length,
                        (index) {
                          final file = _localFiles[index];
                          return ListTile(
                            leading: Icon(
                              file.format == CoverageFormat.lcov
                                  ? Icons.description
                                  : Icons.data_object,
                            ),
                            title: Text(
                              file.fileName,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(file.formattedSize),
                            dense: true,
                          );
                        },
                      ),
                    if (_localFiles.length > 5)
                      Text(
                        '... 还有 ${_localFiles.length - 5} 个文件',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// S3配置对话框
class S3ConfigDialog extends StatefulWidget {
  const S3ConfigDialog({super.key});

  @override
  State<S3ConfigDialog> createState() => _S3ConfigDialogState();
}

class _S3ConfigDialogState extends State<S3ConfigDialog> {
  final _formKey = GlobalKey<FormState>();
  final _bucketController = TextEditingController();
  final _regionController = TextEditingController(text: 'us-west-2');
  final _accessKeyController = TextEditingController();
  final _secretKeyController = TextEditingController();
  final _prefixController = TextEditingController(text: 'coverage');

  @override
  void dispose() {
    _bucketController.dispose();
    _regionController.dispose();
    _accessKeyController.dispose();
    _secretKeyController.dispose();
    _prefixController.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.of(context).pop(S3Config(
        bucket: _bucketController.text,
        region: _regionController.text,
        accessKeyId: _accessKeyController.text,
        secretAccessKey: _secretKeyController.text,
        prefix: _prefixController.text.isNotEmpty ? _prefixController.text : null,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('配置S3'),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _bucketController,
                decoration: const InputDecoration(labelText: 'Bucket'),
                validator: (v) => v?.isEmpty ?? true ? '必填' : null,
              ),
              TextFormField(
                controller: _regionController,
                decoration: const InputDecoration(labelText: 'Region'),
                validator: (v) => v?.isEmpty ?? true ? '必填' : null,
              ),
              TextFormField(
                controller: _accessKeyController,
                decoration: const InputDecoration(labelText: 'Access Key ID'),
                validator: (v) => v?.isEmpty ?? true ? '必填' : null,
              ),
              TextFormField(
                controller: _secretKeyController,
                decoration: const InputDecoration(labelText: 'Secret Access Key'),
                obscureText: true,
                validator: (v) => v?.isEmpty ?? true ? '必填' : null,
              ),
              TextFormField(
                controller: _prefixController,
                decoration: const InputDecoration(labelText: 'Prefix (可选)'),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        ElevatedButton(
          onPressed: _submit,
          child: const Text('确定'),
        ),
      ],
    );
  }
}
