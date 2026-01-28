#include "include/code_coverage/code_coverage_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "code_coverage_plugin.h"

void CodeCoveragePluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  code_coverage::CodeCoveragePlugin::RegisterWithRegistrar(
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar));
}
