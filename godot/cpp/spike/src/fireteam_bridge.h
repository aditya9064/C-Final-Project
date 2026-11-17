#pragma once
// Minimal GDExtension classes for the proof-of-concept spike. NOT gameplay code.
// Proves: (1) Godot loads a C++ extension; (2) GDScript->C++ calls return correct values;
// (3) the existing/teammate C++ (GameWorld/Entity/GameState, Weapon/Rifle, NetworkManager)
// compiles + runs unchanged inside it; (4) the engine ticks a C++ Node (C++ <- engine).
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/variant/string.hpp>

#include <memory>

namespace fireteam { class GameWorld; }

namespace godot {

// Callable facade: GDScript -> C++.
class FireteamBridge : public RefCounted {
    GDCLASS(FireteamBridge, RefCounted)
protected:
    static void _bind_methods();
public:
    String core_selftest();                     // drives GameWorld/Entity/GameState
    int moved_x_times_100(double dt, double vx); // pure numeric round-trip (expect 600)
    int fire_result();                           // Weapon/Rifle (PR #16): 0=Hit per FireResult
    String throw_and_catch();                    // exception thrown in core, caught at boundary
    int net_connect_test();                      // NetworkManager (PR #17) localhost connect: 1=ok
};

// The recommended design pattern: a C++ Node3D the ENGINE ticks each physics frame,
// which drives the engine-agnostic GameWorld. Proves C++ <- engine (not just C++ <- GDScript).
class GameWorldNode : public Node3D {
    GDCLASS(GameWorldNode, Node3D)
    std::unique_ptr<fireteam::GameWorld> world_;
    int ticks_ = 0;
protected:
    static void _bind_methods();
public:
    GameWorldNode();
    ~GameWorldNode();
    void _ready() override;
    void _physics_process(double delta) override;
    int get_tick_count() const { return ticks_; }
    double get_entity_x() const;   // position advanced by the engine-driven updates
};

}  // namespace godot
