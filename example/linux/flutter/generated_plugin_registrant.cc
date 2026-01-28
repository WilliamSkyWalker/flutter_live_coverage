//
//  Generated file. Do not edit.
//

// clang-format off

#include "generated_plugin_registrant.h"

#include <flutter_live_coverage/code_coverage_plugin.h>

void fl_register_plugins(FlPluginRegistry* registry) {
  g_autoptr(FlPluginRegistrar) flutter_live_coverage_registrar =
      fl_plugin_registry_get_registrar_for_plugin(registry, "CodeCoveragePlugin");
  code_coverage_plugin_register_with_registrar(flutter_live_coverage_registrar);
}
