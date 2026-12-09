// Tells Godot which C++ classes this extension adds. Godot calls
// fireteam_library_init() when it loads the DLL (see fireteam.gdextension).
#include <gdextension_interface.h>

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>

#include "fireteam_combat.h"

using namespace godot;

void initialize_fireteam(ModuleInitializationLevel level) {
  if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
    return;
  }
  GDREGISTER_CLASS(FireteamCombat);
}

void uninitialize_fireteam(ModuleInitializationLevel level) {
  // Nothing to clean up.
}

extern "C" {
GDExtensionBool GDE_EXPORT fireteam_library_init(
    GDExtensionInterfaceGetProcAddress getProcAddress,
    GDExtensionClassLibraryPtr library,
    GDExtensionInitialization* initialization) {
  GDExtensionBinding::InitObject init(getProcAddress, library, initialization);
  init.register_initializer(initialize_fireteam);
  init.register_terminator(uninitialize_fireteam);
  init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
  return init.init();
}
}
