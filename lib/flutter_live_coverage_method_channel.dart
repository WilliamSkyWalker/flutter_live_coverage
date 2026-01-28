import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'flutter_live_coverage_platform_interface.dart';

/// An implementation of [CodeCoveragePlatform] that uses method channels.
class MethodChannelCodeCoverage extends CodeCoveragePlatform {
  /// The method channel used to interact with the native platform.
  @visibleForTesting
  final methodChannel = const MethodChannel('code_coverage');

  @override
  Future<String?> getPlatformVersion() async {
    final version = await methodChannel.invokeMethod<String>('getPlatformVersion');
    return version;
  }
}
