#pragma once

#include <array>

#include <godot_cpp/classes/character_body3d.hpp>
#include <godot_cpp/classes/collision_shape3d.hpp>
#include <godot_cpp/classes/node3d.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>

#include "fireteam/TeamSession.hpp"

namespace fireteam {

class FireteamTeamSession : public godot::Node3D {
  GDCLASS(FireteamTeamSession, godot::Node3D)

 public:
  void _ready() override;
  void _physics_process(double delta) override;
  bool host_game(int port, int team = 1, godot::String tag = {}, bool dedicated = false);
  bool join_game(const godot::String& address, int port, int team = 1, godot::String tag = {});
  int admit_guest(int id, int team, godot::String tag, bool loading = false);
  void finish_guest_loading(int seat);
  void leave_guest(int id);
  bool guest_input(int id, double x, double z, double yaw, double pitch, bool fire,
                   bool reload, bool grenade, bool crouch, bool jump, bool sprint,
                   bool switch_weapon = false);
  bool start_match();
  bool restart_match();
  void stop_game();
  void configure_arena(godot::Callable path, godot::Callable rating);
  bool set_input(double x, double z, double yaw, double pitch, bool fire,
                 bool reload, bool grenade, bool crouch = false, bool jump = false, bool sprint = false,
                 bool switch_weapon = false);
  bool damage_player(int attacker, int target, int damage);
  bool damage_blast(int attacker, const godot::Array& damage);
  bool set_grenade_state(int player, bool active, godot::Vector3 position);
  bool set_bot_visibility(int bot, int target, bool visible);
  godot::Vector3 shot_origin(int id) const;
  godot::Dictionary get_state() const;

 protected:
  static void _bind_methods();

 private:
  void report_error(const std::exception& error);
  Vector3 resolve_collision(std::size_t slot, Vector3 desired);
  void synchronize_bodies();
  TeamSession session_;
  std::array<godot::CharacterBody3D*, TeamLobby::kSlotCount> bodies_{};
  std::array<godot::CollisionShape3D*, TeamLobby::kSlotCount> collisions_{};
  std::array<std::array<bool, TeamLobby::kSlotCount>, TeamLobby::kSlotCount> visible_{};
};

}  // namespace fireteam
