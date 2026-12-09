#include "fireteam_combat.h"

#include <memory>

#include <godot_cpp/core/class_db.hpp>

#include "fireteam/Vector2.hpp"
#include "fireteam/Vector3.hpp"

using godot::ClassDB;
using godot::D_METHOD;

// ---------- Converting between Godot and fireteam vectors ----------

static fireteam::Vector2 toCore(godot::Vector2 v) {
  return fireteam::Vector2(v.x, v.y);
}

static fireteam::Vector3 toCore(godot::Vector3 v) {
  return fireteam::Vector3(v.x, v.y, v.z);
}

static godot::Vector2 toGodot(fireteam::Vector2 v) {
  return godot::Vector2(v.x, v.y);
}

static godot::Vector3 toGodot(fireteam::Vector3 v) {
  return godot::Vector3(v.x, v.y, v.z);
}

// ---------- Cover ----------

void FireteamCombat::clear_cover() { cover_.clear(); }

void FireteamCombat::add_cover(godot::Vector3 minCorner,
                               godot::Vector3 maxCorner) {
  fireteam::CoverBox box;
  box.minCorner = toCore(minCorner);
  box.maxCorner = toCore(maxCorner);
  cover_.push_back(box);
}

int FireteamCombat::get_cover_count() const {
  return static_cast<int>(cover_.size());
}

// ---------- Entities ----------

void FireteamCombat::clear_entities() {
  entities_.clear();  // deletes the player and every bot
  player_ = nullptr;
  bots_.clear();
}

void FireteamCombat::spawn_player(godot::Vector2 ground, int health) {
  auto player = std::make_unique<PlayerStandIn>(toCore(ground), health);
  player_ = player.get();
  entities_.push_back(std::move(player));
}

void FireteamCombat::set_player_position(godot::Vector2 ground) {
  if (player_ != nullptr) {
    player_->setPosition(toCore(ground));
  }
}

int FireteamCombat::get_player_health() const {
  return player_ != nullptr ? player_->health() : 0;
}

bool FireteamCombat::is_player_alive() const {
  return player_ != nullptr && player_->isAlive();
}

int FireteamCombat::get_player_ammo() const {
  return player_ != nullptr ? player_->ammo : 0;
}

int FireteamCombat::get_magazine_size() const { return STAND_IN_MAGAZINE; }

bool FireteamCombat::is_player_reloading() const {
  return player_ != nullptr && player_->reloading;
}

void FireteamCombat::player_reload() {
  if (player_ != nullptr && player_->isAlive()) {
    player_->startReload();
  }
}

int FireteamCombat::add_bot(godot::Vector2 ground,
                            godot::PackedVector2Array waypoints,
                            float sightRange) {
  std::vector<fireteam::Vector2> route;
  for (int i = 0; i < waypoints.size(); i++) {
    route.push_back(toCore(waypoints[i]));
  }
  auto bot = std::make_unique<fireteam::Bot>(toCore(ground), route,
                                             fireteam::BOT_HEALTH, sightRange);
  bots_.push_back(bot.get());
  entities_.push_back(std::move(bot));
  return static_cast<int>(bots_.size()) - 1;
}

int FireteamCombat::get_bot_count() const {
  return static_cast<int>(bots_.size());
}

bool FireteamCombat::validBot(int index) const {
  return index >= 0 && index < static_cast<int>(bots_.size());
}

godot::Vector2 FireteamCombat::get_bot_position(int index) const {
  return validBot(index) ? toGodot(bots_[index]->position()) : godot::Vector2();
}

int FireteamCombat::get_bot_health(int index) const {
  return validBot(index) ? bots_[index]->health() : 0;
}

int FireteamCombat::get_bot_max_health(int index) const {
  return validBot(index) ? bots_[index]->maxHealth() : 0;
}

bool FireteamCombat::is_bot_engaging(int index) const {
  return validBot(index) && bots_[index]->isAlive() &&
         bots_[index]->state() == fireteam::BotState::Engage;
}

int FireteamCombat::botIndexOf(const fireteam::Entity* entity) const {
  for (int i = 0; i < static_cast<int>(bots_.size()); i++) {
    if (bots_[i] == entity) {
      return i;
    }
  }
  return -1;
}

// ---------- Each frame ----------

float FireteamCombat::distanceToCover(const fireteam::Shot& shot) const {
  float closest = shot.range;
  for (const fireteam::CoverBox& box : cover_) {
    float d = 0.0f;
    if (fireteam::rayHitsBox(shot.origin, shot.direction, shot.range, box, d) &&
        d < closest) {
      closest = d;
    }
  }
  return closest;
}

godot::Dictionary FireteamCombat::player_fire(godot::Vector3 origin,
                                              godot::Vector3 direction) {
  godot::Dictionary result;
  result["fired"] = false;
  if (player_ == nullptr || !player_->isAlive()) {
    return result;
  }

  if (player_->reloading) {
    return result;  // can't shoot while reloading
  }
  if (player_->ammo <= 0) {
    player_->startReload();  // empty: reload automatically
    return result;
  }

  fireteam::Shot shot;
  if (!player_->rifle.fire(toCore(origin), toCore(direction), shot)) {
    return result;  // still cooling down
  }
  player_->ammo--;
  result["fired"] = true;
  result["damage"] = shot.damage;

  // The real hit detection.
  fireteam::Entity* hit =
      fireteam::resolveShot(shot, *player_, entities_, cover_);

  float endDist = 0.0f;
  if (hit != nullptr) {
    fireteam::rayHitsBody(shot.origin, shot.direction, shot.range,
                          hit->position(), fireteam::BODY_HEIGHT, endDist);
    result["result"] = "hit";
    result["bot"] = botIndexOf(hit);
  } else {
    endDist = distanceToCover(shot);
    result["result"] = (endDist < shot.range) ? "blocked" : "miss";
    result["bot"] = -1;
  }
  result["end"] = toGodot(shot.origin + shot.direction * endDist);
  return result;
}

void FireteamCombat::step(double delta) {
  float dt = static_cast<float>(delta);
  if (dt < 0.0f) {
    dt = 0.0f;
  }
  // Bots walk, cooldowns tick. Dead ones are skipped, not deleted.
  for (const auto& entity : entities_) {
    if (entity->isAlive()) {
      entity->update(dt);
    }
  }
  fireteam::runBotAI(entities_, cover_);  // bots look and shoot
}

// ---------- Making the methods visible to GDScript ----------

void FireteamCombat::_bind_methods() {
  ClassDB::bind_method(D_METHOD("clear_cover"), &FireteamCombat::clear_cover);
  ClassDB::bind_method(D_METHOD("add_cover", "min_corner", "max_corner"),
                       &FireteamCombat::add_cover);
  ClassDB::bind_method(D_METHOD("get_cover_count"),
                       &FireteamCombat::get_cover_count);

  ClassDB::bind_method(D_METHOD("clear_entities"),
                       &FireteamCombat::clear_entities);
  ClassDB::bind_method(D_METHOD("spawn_player", "ground", "health"),
                       &FireteamCombat::spawn_player);
  ClassDB::bind_method(D_METHOD("set_player_position", "ground"),
                       &FireteamCombat::set_player_position);
  ClassDB::bind_method(D_METHOD("get_player_health"),
                       &FireteamCombat::get_player_health);
  ClassDB::bind_method(D_METHOD("is_player_alive"),
                       &FireteamCombat::is_player_alive);
  ClassDB::bind_method(D_METHOD("get_player_ammo"),
                       &FireteamCombat::get_player_ammo);
  ClassDB::bind_method(D_METHOD("get_magazine_size"),
                       &FireteamCombat::get_magazine_size);
  ClassDB::bind_method(D_METHOD("is_player_reloading"),
                       &FireteamCombat::is_player_reloading);
  ClassDB::bind_method(D_METHOD("player_reload"),
                       &FireteamCombat::player_reload);

  ClassDB::bind_method(D_METHOD("add_bot", "ground", "waypoints", "sight_range"),
                       &FireteamCombat::add_bot);
  ClassDB::bind_method(D_METHOD("get_bot_count"),
                       &FireteamCombat::get_bot_count);
  ClassDB::bind_method(D_METHOD("get_bot_position", "index"),
                       &FireteamCombat::get_bot_position);
  ClassDB::bind_method(D_METHOD("get_bot_health", "index"),
                       &FireteamCombat::get_bot_health);
  ClassDB::bind_method(D_METHOD("get_bot_max_health", "index"),
                       &FireteamCombat::get_bot_max_health);
  ClassDB::bind_method(D_METHOD("is_bot_engaging", "index"),
                       &FireteamCombat::is_bot_engaging);

  ClassDB::bind_method(D_METHOD("player_fire", "origin", "direction"),
                       &FireteamCombat::player_fire);
  ClassDB::bind_method(D_METHOD("step", "delta"), &FireteamCombat::step);
}
