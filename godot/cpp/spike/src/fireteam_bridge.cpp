#include "fireteam_bridge.h"
#include "net_probe.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <stdexcept>

// REAL course + teammate C++ headers, reused unchanged.
#include "fireteam/Vector2.hpp"
#include "fireteam/Entity.hpp"
#include "fireteam/GameWorld.hpp"
#include "fireteam/GameState.hpp"
#include "fireteam/Weapon.hpp"
#include "fireteam/Rifle.hpp"

using namespace godot;

namespace {
// Concrete Entity (Entity is abstract) -- stands in for the real Player of issue #6.
class SpikePlayer : public fireteam::Entity {
public:
    fireteam::Vector2 velocity;
    SpikePlayer(fireteam::Vector2 pos, int hp, fireteam::Vector2 vel)
        : fireteam::Entity(pos, hp), velocity(vel) {}
    void update(float dt) override { setPosition(position() + velocity * dt); }
};
}  // namespace

// ---------------- FireteamBridge (GDScript -> C++) ----------------
void FireteamBridge::_bind_methods() {
    ClassDB::bind_method(D_METHOD("core_selftest"), &FireteamBridge::core_selftest);
    ClassDB::bind_method(D_METHOD("moved_x_times_100", "dt", "vx"), &FireteamBridge::moved_x_times_100);
    ClassDB::bind_method(D_METHOD("fire_result"), &FireteamBridge::fire_result);
    ClassDB::bind_method(D_METHOD("throw_and_catch"), &FireteamBridge::throw_and_catch);
    ClassDB::bind_method(D_METHOD("net_connect_test"), &FireteamBridge::net_connect_test);
}

String FireteamBridge::core_selftest() {
    fireteam::GameWorld world;
    world.addEntity(std::make_unique<SpikePlayer>(fireteam::Vector2(0.f,0.f), 100, fireteam::Vector2(3.f,4.f)));
    world.addEntity(std::make_unique<SpikePlayer>(fireteam::Vector2(10.f,0.f), 100, fireteam::Vector2(0.f,0.f)));
    world.update(2.0f);
    const auto &e0 = world.entities()[0];
    e0->applyDamage(30);
    fireteam::GameState gs;
    gs.transitionTo(fireteam::MatchPhase::InGame);
    return String("fireteam_core OK | entities=") + String::num_int64((int64_t)world.entities().size()) +
           " | e0.pos=(" + String::num_real(e0->position().x) + ", " + String::num_real(e0->position().y) + ")" +
           " | e0.health=" + String::num_int64(e0->health()) +
           " | phase=" + String::num_int64((int64_t)gs.phase());
}

int FireteamBridge::moved_x_times_100(double dt, double vx) {
    fireteam::Vector2 p(0.f,0.f), v((float)vx, 0.f);
    p = p + v * (float)dt;
    return (int)(p.x * 100.0f);
}

int FireteamBridge::fire_result() {
    // Teammate Weapon/Rifle (PR #16): shooter fires at an in-range target -> FireResult::Hit (0).
    SpikePlayer shooter(fireteam::Vector2(0.f,0.f), 100, fireteam::Vector2(0.f,0.f));
    SpikePlayer target(fireteam::Vector2(5.f,0.f), 100, fireteam::Vector2(0.f,0.f));
    fireteam::Rifle rifle;
    fireteam::FireResult r = rifle.fire(shooter, target);
    return (int)r;  // FireResult::Hit == 0
}

String FireteamBridge::throw_and_catch() {
    // Core throws (GameWorld rejects a null entity). The boundary method MUST catch so the
    // exception never reaches godot-cpp (built -fno-exceptions). This is the rule for every bound method.
    try {
        fireteam::GameWorld w;
        w.addEntity(nullptr);  // throws std::invalid_argument
        return String("ERROR: no throw");
    } catch (const std::exception &e) {
        return String("caught: ") + String(e.what());
    }
}

int FireteamBridge::net_connect_test() {
    return net_selftest();  // isolated TU; 1 = client+server connected on localhost
}

// ---------------- GameWorldNode (engine -> C++ tick) ----------------
GameWorldNode::GameWorldNode() = default;
GameWorldNode::~GameWorldNode() = default;

void GameWorldNode::_bind_methods() {
    ClassDB::bind_method(D_METHOD("get_tick_count"), &GameWorldNode::get_tick_count);
    ClassDB::bind_method(D_METHOD("get_entity_x"), &GameWorldNode::get_entity_x);
}

void GameWorldNode::_ready() {
    world_ = std::make_unique<fireteam::GameWorld>();
    world_->addEntity(std::make_unique<SpikePlayer>(fireteam::Vector2(0.f,0.f), 100, fireteam::Vector2(5.f,0.f)));
}

void GameWorldNode::_physics_process(double delta) {
    if (!world_ || delta <= 0.0) return;      // guard: GameWorld::update rejects non-positive dt
    world_->update((float)delta);             // the ENGINE is driving the C++ simulation
    ++ticks_;
}

double GameWorldNode::get_entity_x() const {
    if (!world_ || world_->entities().empty()) return -1.0;
    return (double)world_->entities()[0]->position().x;
}
