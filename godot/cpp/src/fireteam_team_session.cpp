#include "fireteam_team_session.hpp"
#include "player_stance.hpp"

#include <algorithm>
#include <stdexcept>

#include <godot_cpp/classes/capsule_shape3d.hpp>
#include <godot_cpp/classes/collision_shape3d.hpp>
#include <godot_cpp/classes/kinematic_collision3d.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

namespace fireteam {
namespace {

godot::Vector3 toGodot(Vector3 value) { return {value.x, value.y, value.z}; }
Vector3 fromGodot(godot::Vector3 value) {
  return {static_cast<float>(value.x), static_cast<float>(value.y),
          static_cast<float>(value.z)};
}
std::size_t slotFor(int id) {
  if (id < 1 || id > static_cast<int>(TeamLobby::kSlotCount)) {
    throw std::invalid_argument("Invalid team player ID");
  }
  return static_cast<std::size_t>(id - 1);
}
std::uint16_t portFor(int port, bool allowZero) {
  if (port < (allowZero ? 0 : 1) || port > 65535) {
    throw std::invalid_argument("Invalid team port");
  }
  return static_cast<std::uint16_t>(port);
}

}  // namespace

void FireteamTeamSession::_bind_methods() {
  using namespace godot;
  ClassDB::bind_method(D_METHOD("configure_arena", "path", "rating"), &FireteamTeamSession::configure_arena);
  ClassDB::bind_method(D_METHOD("host_game", "port", "team", "tag", "dedicated"), &FireteamTeamSession::host_game, DEFVAL(1), DEFVAL(String()), DEFVAL(false));
  ClassDB::bind_method(D_METHOD("join_game", "address", "port", "team", "tag"), &FireteamTeamSession::join_game, DEFVAL(1), DEFVAL(String()));
  ClassDB::bind_method(D_METHOD("admit_guest", "peer", "team", "tag", "loading"), &FireteamTeamSession::admit_guest, DEFVAL(false));
  ClassDB::bind_method(D_METHOD("finish_guest_loading", "seat"), &FireteamTeamSession::finish_guest_loading);
  ClassDB::bind_method(D_METHOD("leave_guest", "peer"), &FireteamTeamSession::leave_guest);
  ClassDB::bind_method(D_METHOD("guest_input", "peer", "x", "z", "yaw", "pitch", "fire", "reload", "grenade", "crouch", "jump", "sprint", "switch_weapon"), &FireteamTeamSession::guest_input, DEFVAL(false));
  ClassDB::bind_method(D_METHOD("start_match"), &FireteamTeamSession::start_match);
  ClassDB::bind_method(D_METHOD("restart_match"), &FireteamTeamSession::restart_match);
  ClassDB::bind_method(D_METHOD("stop_game"), &FireteamTeamSession::stop_game);
  ClassDB::bind_method(D_METHOD("set_input", "move_x", "move_z", "yaw", "pitch", "fire", "reload", "grenade", "crouch", "jump", "sprint", "switch_weapon"),
                       &FireteamTeamSession::set_input, DEFVAL(false), DEFVAL(false), DEFVAL(false), DEFVAL(false));
  ClassDB::bind_method(D_METHOD("damage_player", "attacker", "target", "damage"),
                       &FireteamTeamSession::damage_player);
  ClassDB::bind_method(D_METHOD("damage_blast", "attacker", "damage"),
                       &FireteamTeamSession::damage_blast);
  ClassDB::bind_method(D_METHOD("set_grenade_state", "player", "active", "position"),
                       &FireteamTeamSession::set_grenade_state);
  ClassDB::bind_method(D_METHOD("set_bot_visibility", "bot", "target", "visible"),
                       &FireteamTeamSession::set_bot_visibility);
  ClassDB::bind_method(D_METHOD("shot_origin", "id"), &FireteamTeamSession::shot_origin);
  ClassDB::bind_method(D_METHOD("get_state"), &FireteamTeamSession::get_state);
  ADD_SIGNAL(MethodInfo("session_error", PropertyInfo(Variant::STRING, "message")));
  ADD_SIGNAL(MethodInfo("shot_fired", PropertyInfo(Variant::INT, "player_id"),
                        PropertyInfo(Variant::FLOAT, "yaw"),
                        PropertyInfo(Variant::FLOAT, "pitch"),
                        PropertyInfo(Variant::INT, "damage"),
                        PropertyInfo(Variant::FLOAT, "range")));
  ADD_SIGNAL(MethodInfo("grenade_thrown", PropertyInfo(Variant::INT, "player_id"),
                        PropertyInfo(Variant::FLOAT, "yaw"),
                        PropertyInfo(Variant::FLOAT, "pitch")));
}

void FireteamTeamSession::_ready() {
  for (std::size_t i = 0; i < bodies_.size(); ++i) {
    auto* body = memnew(godot::CharacterBody3D);
    body->set_name("TeamPlayer" + godot::String::num_int64(i + 1));
    body->set_collision_layer(0);
    body->set_collision_mask(1);
    add_child(body);
    bodies_[i] = body;
    godot::Ref<godot::CapsuleShape3D> shape;
    shape.instantiate();
    shape->set_radius(0.3);
    shape->set_height(1.8);
    auto* collision = memnew(godot::CollisionShape3D);
    collision->set_shape(shape);
    collision->set_position({0, 0.9, 0});
    body->add_child(collision);
    collisions_[i] = collision;
    body->hide();
  }
  session_.setCollisionResolver([this](std::size_t slot, Vector3 desired) {
    return resolve_collision(slot, desired);
  });
  session_.setStandResolver([this](std::size_t slot, Vector3 position) {
    auto* body = bodies_.at(slot);
    body->set_position(toGodot(position));
    return has_standing_clearance(body);
  });
  session_.setVisibilityResolver([this](std::size_t bot, std::size_t target) {
    return visible_[bot][target];
  });
  session_.setFireHandler([this](std::size_t slot, float yaw, float pitch, int damage, float range) {
    synchronize_bodies();
    emit_signal("shot_fired", static_cast<int>(slot + 1), yaw, pitch, damage, range);
  });
  session_.setGrenadeHandler([this](std::size_t slot, float yaw, float pitch) {
    emit_signal("grenade_thrown", static_cast<int>(slot + 1), yaw, pitch);
  });
  set_physics_process(true);
}

void FireteamTeamSession::configure_arena(godot::Callable path, godot::Callable rating) {
  session_.setArenaQueries(
    [path](std::size_t slot, Vector3 from, Vector3 to) {
      return path.is_valid() ? fromGodot(path.call(int(slot), toGodot(from), toGodot(to))) : to;
    },
    [rating](std::size_t slot, Vector3 point) {
      return rating.is_valid() ? float(rating.call(int(slot), toGodot(point))) : 0.0f;
    });
}

void FireteamTeamSession::report_error(const std::exception& error) {
  godot::UtilityFunctions::push_error(godot::String(error.what()));
  emit_signal("session_error", godot::String(error.what()));
}

static TeamProfile profileFor(int team, const godot::String& tag) {
  if (team < 0 || team > 2) throw std::invalid_argument("Unknown team");
  TeamProfile profile{static_cast<std::uint8_t>(team), tag.utf8().get_data()};
  profile.validate();
  return profile;
}

int FireteamTeamSession::admit_guest(int id, int team, godot::String tag, bool loading) {
  try { return static_cast<int>(session_.admitGuest(id, profileFor(team, tag), loading) + 1); }
  catch (const std::exception&) { return 0; }
}
void FireteamTeamSession::finish_guest_loading(int seat) {
  if (seat >= 1 && seat <= int(TeamLobby::kSlotCount)) session_.finishGuestLoading(seat - 1);
}
void FireteamTeamSession::leave_guest(int id) { session_.leaveGuest(id); }
bool FireteamTeamSession::guest_input(int id, double x, double z, double yaw, double pitch,
    bool fire, bool reload, bool grenade, bool crouch, bool jump, bool sprint, bool switch_weapon) {
  try {
    session_.guestInput(id, PlayerInput{.moveX = float(x), .moveZ = float(z), .yaw = float(yaw),
        .pitch = float(pitch), .firePressed = fire, .reloadPressed = reload, .grenadePressed = grenade,
        .crouch = crouch, .jumpPressed = jump, .sprint = sprint, .switchPressed = switch_weapon});
    return true;
  } catch (const std::exception&) { return false; }
}

bool FireteamTeamSession::host_game(int port, int team, godot::String tag, bool dedicated) {
  try {
    session_.host(portFor(port, true), profileFor(team, tag), dedicated);
    synchronize_bodies();
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
bool FireteamTeamSession::join_game(const godot::String& address, int port, int team, godot::String tag) {
  try {
    session_.join(address.utf8().get_data(), portFor(port, false), profileFor(team, tag));
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
bool FireteamTeamSession::start_match() {
  try {
    session_.startMatch();
    synchronize_bodies();
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
bool FireteamTeamSession::restart_match() {
  try {
    session_.restartMatch();
    visible_ = {};
    synchronize_bodies();
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
void FireteamTeamSession::stop_game() {
  session_.stop();
  visible_ = {};
  synchronize_bodies();
}
bool FireteamTeamSession::set_input(double x, double z, double yaw, double pitch,
                                    bool fire, bool reload, bool grenade, bool crouch, bool jump, bool sprint,
                                    bool switch_weapon) {
  try {
    session_.submitInput({static_cast<float>(x), static_cast<float>(z),
                          static_cast<float>(yaw), static_cast<float>(pitch),
                          fire, reload, grenade, crouch, jump, sprint, switch_weapon});
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
bool FireteamTeamSession::damage_player(int attacker, int target, int damage) {
  try {
    session_.applyDamage(slotFor(attacker), slotFor(target), damage);
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
bool FireteamTeamSession::damage_blast(int attacker, const godot::Array& damage) {
  try {
    if (damage.size() != static_cast<int>(TeamLobby::kSlotCount)) {
      throw std::invalid_argument("Team blast requires one damage value per player");
    }
    std::array<int, TeamLobby::kSlotCount> values{};
    for (std::size_t i = 0; i < values.size(); ++i) {
      if (damage[i].get_type() != godot::Variant::INT) {
        throw std::invalid_argument("Invalid team blast damage");
      }
      const auto value = static_cast<std::int64_t>(damage[i]);
      if (value < 0 || value > 10000) throw std::invalid_argument("Invalid team blast damage");
      values[i] = static_cast<int>(value);
    }
    session_.applyBlast(slotFor(attacker), values);
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
bool FireteamTeamSession::set_grenade_state(int player, bool active, godot::Vector3 position) {
  try {
    session_.setGrenadeState(slotFor(player), active, fromGodot(position));
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}
bool FireteamTeamSession::set_bot_visibility(int bot, int target, bool visible) {
  try {
    if (!session_.isHost()) throw std::logic_error("Visibility requires the team host");
    visible_[slotFor(bot)][slotFor(target)] = visible;
    return true;
  } catch (const std::exception& error) { report_error(error); return false; }
}

godot::Vector3 FireteamTeamSession::shot_origin(int id) const {
  if (!session_.isHost() || id < 1 || id > static_cast<int>(TeamLobby::kSlotCount)) return {};
  const auto* player = session_.hostPlayer(slotFor(id));
  if (!player) return {};
  return toGodot(player->position()) + godot::Vector3(0, player->crouching() ? 0.92f : 1.63f, 0);
}

godot::Dictionary FireteamTeamSession::get_state() const {
  const auto snapshot = session_.snapshot();
  godot::Dictionary state;
  state["team_mode"] = true;
  state["local_player_id"] = (session_.isHost() || session_.connected()) && snapshot.localSlot < TeamLobby::kSlotCount ? int(snapshot.localSlot + 1) : 0;
  state["port"] = static_cast<int>(session_.port());
  state["host"] = session_.isHost();
  state["active"] = session_.active();
  state["connected"] = session_.connected();
  state["solo"] = false;
  state["phase"] = static_cast<int>(snapshot.phase);
  state["winner_id"] = snapshot.scores[0] == TeamMatch::kWinningScore ? 1 : (snapshot.scores[1] == TeamMatch::kWinningScore ? 2 : 0);
  godot::Array scores;
  scores.push_back(snapshot.scores[0]);
  scores.push_back(snapshot.scores[1]);
  state["scores"] = scores;
  godot::Array players;
  godot::Array grenades;
  for (std::size_t i = 0; i < TeamLobby::kSlotCount; ++i) {
    const auto& player = snapshot.players[i];
    godot::Dictionary entry;
    entry["id"] = static_cast<int>(player.playerId);
    entry["position"] = toGodot(player.position);
    entry["yaw"] = player.yaw;
    entry["pitch"] = player.pitch;
    entry["health"] = player.health;
    entry["max_health"] = player.maxHealth;
    entry["ammo"] = player.ammo;
    entry["max_ammo"] = player.maxAmmo;
    entry["reloading"] = player.reloading;
    entry["shots_fired"] = static_cast<std::int64_t>(player.shotsFired);
    entry["shield"] = player.shield;
    entry["max_shield"] = player.maxShield;
    entry["crouching"] = player.crouching;
    entry["knife_out"] = player.knifeOut;
    entry["damage_dealt"] = static_cast<std::int64_t>(player.damageDealt);
    entry["last_attacker"] = int(snapshot.lastAttacker[i]);
    const auto* actor = session_.hostPlayer(i);
    entry["vertical_speed"] = actor ? actor->verticalSpeed() : 0.0f;
    entry["grounded"] = actor && actor->grounded();
    entry["tag"] = godot::String(snapshot.tags[i].c_str());
    entry["controller"] = static_cast<int>(snapshot.controllers[i]);
    entry["respawn_remaining"] = snapshot.respawnRemaining[i];
    players.push_back(entry);
    godot::Dictionary grenade;
    grenade["active"] = snapshot.grenades[i].active;
    grenade["position"] = toGodot(snapshot.grenades[i].position);
    grenades.push_back(grenade);
  }
  state["players"] = players;
  state["grenades"] = grenades;
  return state;
}

Vector3 FireteamTeamSession::resolve_collision(std::size_t slot, Vector3 desired) {
  auto* body = bodies_.at(slot);
  const auto* player = session_.hostPlayer(slot);
  set_player_stance(collisions_.at(slot), player->crouching());
  body->set_position(toGodot(player->position()));
  const auto collision = body->move_and_collide(toGodot(desired) - body->get_position());
  if (collision.is_valid()) {
    body->move_and_collide(collision->get_remainder().slide(collision->get_normal()));
  }
  return fromGodot(body->get_position());
}

void FireteamTeamSession::synchronize_bodies() {
  const auto snapshot = session_.snapshot();
  const auto localSlot = snapshot.localSlot;
  for (std::size_t i = 0; i < bodies_.size(); ++i) {
    auto* body = bodies_[i];
    if (!body) continue;
    const auto& player = snapshot.players[i];
    set_player_stance(collisions_[i], player.crouching);
    const bool alive = session_.active() && snapshot.phase == MatchPhase::InGame &&
                       player.playerId != 0 && player.health > 0;
    body->set_visible(alive && i != localSlot);
    body->set_collision_layer(alive && session_.isHost() ? 2 : 0);
    body->set_collision_mask(session_.isHost() ? 1 : 0);
    const auto position = toGodot(player.position);
    if (body->get_position() != position) body->set_position(position);
    const godot::Vector3 rotation{0, -player.yaw, 0};
    if (body->get_rotation() != rotation) body->set_rotation(rotation);
  }
}

void FireteamTeamSession::_physics_process(double delta) {
  if (!session_.active()) return;
  try {
    session_.step(static_cast<float>(std::min(delta, 0.1)));
    synchronize_bodies();
  } catch (const TeamPeerError& error) {
    synchronize_bodies();
    report_error(error);
  } catch (const std::exception& error) {
    session_.stop();
    synchronize_bodies();
    report_error(error);
  }
}

}  // namespace fireteam
