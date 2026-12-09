// FireteamCombat: a Godot node that runs the real Fireteam combat code.
//
// Godot does the things it's good at (drawing, the camera, walking around
// with physics, reading the keyboard). Every combat decision goes through
// fireteam_core, the same C++ the doctest suite tests:
//   - who a shot hits and how much damage it does (resolveShot)
//   - whether cover blocks it (CoverBox / rayHitsBox)
//   - the bot's patrol, line of sight and shooting (Bot / runBotAI)
//
// GDScript uses it like this every physics frame:
//   combat.set_player_position(Vector2(pos.x, pos.z))
//   var result = combat.player_fire(eye, aim)   # when the mouse is down
//   combat.step(delta)                          # bots move, think, shoot
//
// Positions on the ground are Godot Vector2(x, z), the same as Entity's
// Vector2 in fireteam_core. Heights are Godot's y.
#pragma once

#include <memory>
#include <vector>

#include <godot_cpp/classes/node.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include "fireteam/Bot.hpp"
#include "fireteam/Combat.hpp"
#include "fireteam/Rifle.hpp"

// Stand-in for the real Player (#6, still in an open PR): health, a Rifle,
// and ammo. Godot moves it; this class only exists so combat has an Entity
// to hit. The ammo rules copy the real Player's (30 rounds, 2 s reload), so
// switching to the real Player later won't change how the game feels.
const int STAND_IN_MAGAZINE = 30;
const float STAND_IN_RELOAD_SECONDS = 2.0f;

class PlayerStandIn : public fireteam::Entity {
 public:
  PlayerStandIn(fireteam::Vector2 position, int health)
      : fireteam::Entity(position, health) {}

  void update(float deltaSeconds) override {
    rifle.update(deltaSeconds);
    if (reloading) {
      reloadLeft -= deltaSeconds;
      if (reloadLeft <= 0.0f) {
        reloading = false;  // done: full magazine
        reloadLeft = 0.0f;
        ammo = STAND_IN_MAGAZINE;
      }
    }
  }

  // Starts a reload, unless already reloading or the magazine is full.
  void startReload() {
    if (!reloading && ammo < STAND_IN_MAGAZINE) {
      reloading = true;
      reloadLeft = STAND_IN_RELOAD_SECONDS;
    }
  }

  fireteam::Rifle rifle;
  int ammo = STAND_IN_MAGAZINE;
  bool reloading = false;
  float reloadLeft = 0.0f;
};

class FireteamCombat : public godot::Node {
  GDCLASS(FireteamCombat, godot::Node)

 public:
  // ----- Cover -----
  void clear_cover();
  void add_cover(godot::Vector3 minCorner, godot::Vector3 maxCorner);
  int get_cover_count() const;

  // ----- Entities -----
  // Removes the player and all bots (cover stays).
  void clear_entities();
  void spawn_player(godot::Vector2 ground, int health);
  void set_player_position(godot::Vector2 ground);
  int get_player_health() const;
  bool is_player_alive() const;
  int get_player_ammo() const;
  int get_magazine_size() const;
  bool is_player_reloading() const;
  void player_reload();

  // Returns the new bot's index.
  int add_bot(godot::Vector2 ground, godot::PackedVector2Array waypoints,
              float sightRange);
  int get_bot_count() const;
  godot::Vector2 get_bot_position(int index) const;
  int get_bot_health(int index) const;
  int get_bot_max_health(int index) const;
  bool is_bot_engaging(int index) const;

  // ----- Each frame -----
  // Tries to fire the player's rifle from `origin` along `direction`.
  // Returns a Dictionary:
  //   fired  (bool)    false while the rifle is cooling down, reloading,
  //                    or out of ammo (an empty magazine starts a reload)
  //   result (String)  "hit", "blocked" or "miss"
  //   bot    (int)     index of the bot that was hit, or -1
  //   end    (Vector3) where the bullet stopped (for drawing a tracer)
  //   damage (int)
  godot::Dictionary player_fire(godot::Vector3 origin,
                                godot::Vector3 direction);

  // Updates everything (bot movement, cooldowns) and lets bots think/shoot.
  void step(double delta);

 protected:
  static void _bind_methods();

 private:
  // How far along a shot the first cover box is (or the full range).
  float distanceToCover(const fireteam::Shot& shot) const;
  // Index of this entity in bots_, or -1.
  int botIndexOf(const fireteam::Entity* entity) const;
  bool validBot(int index) const;

  // Everything in the match (player + bots). We own this list ourselves
  // instead of using GameWorld, because GameWorld deletes dead entities,
  // which would leave player_ and bots_ pointing at freed memory. Here
  // dead entities just stay in the list (health 0) until clear_entities().
  std::vector<std::unique_ptr<fireteam::Entity>> entities_;
  std::vector<fireteam::CoverBox> cover_;
  PlayerStandIn* player_ = nullptr;     // owned by entities_
  std::vector<fireteam::Bot*> bots_;    // owned by entities_
};
