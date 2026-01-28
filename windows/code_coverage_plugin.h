#ifndef FLUTTER_PLUGIN_CODE_COVERAGE_PLUGIN_H_
#define FLUTTER_PLUGIN_CODE_COVERAGE_PLUGIN_H_

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>

#include <memory>

namespace code_coverage {

class CodeCoveragePlugin : public flutter::Plugin {
 public:
  static void RegisterWithRegistrar(flutter::PluginRegistrarWindows *registrar);

  CodeCoveragePlugin();

  virtual ~CodeCoveragePlugin();

  // Disallow copy and assign.
  CodeCoveragePlugin(const CodeCoveragePlugin&) = delete;
  CodeCoveragePlugin& operator=(const CodeCoveragePlugin&) = delete;

  // Called when a method is called on this plugin's channel from Dart.
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue> &method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
};

}  // namespace code_coverage

#endif  // FLUTTER_PLUGIN_CODE_COVERAGE_PLUGIN_H_
