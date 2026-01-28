import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'flutter_live_coverage_method_channel.dart';

abstract class CodeCoveragePlatform extends PlatformInterface {
  /// Constructs a CodeCoveragePlatform.
  CodeCoveragePlatform() : super(token: _token);

  static final Object _token = Object();

  static CodeCoveragePlatform _instance = MethodChannelCodeCoverage();

  /// The default instance of [CodeCoveragePlatform] to use.
  ///
  /// Defaults to [MethodChannelCodeCoverage].
  static CodeCoveragePlatform get instance => _instance;

  /// Platform-specific implementations should set this with their own
  /// platform-specific class that extends [CodeCoveragePlatform] when
  /// they register themselves.
  static set instance(CodeCoveragePlatform instance) {
    PlatformInterface.verifyToken(instance, _token);
    _instance = instance;
  }

  Future<String?> getPlatformVersion() {
    throw UnimplementedError('platformVersion() has not been implemented.');
  }
}
