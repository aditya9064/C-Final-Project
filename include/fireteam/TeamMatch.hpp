#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>

#include "fireteam/Player.hpp"
#include "fireteam/Bot.hpp"
#include "fireteam/TeamLobby.hpp"

namespace fireteam {

// Host-owned 10v10 rules. Networking and collision stay outside the core.
class TeamMatch {
 public:
  static constexpr int kWinningScore = 75;
  static constexpr float kRespawnSeconds = 4.0f;
  static constexpr float kInputTimeoutSeconds = 0.25f;

  using CollisionResolver = std::function<Vector3(std::size_t, Vector3)>;
  using PathResolver = std::function<Vector3(std::size_t, Vector3, Vector3)>;
  using SpawnRating = std::function<float(std::size_t, Vector3)>;
  void setArenaQueries(PathResolver path, SpawnRating rating) { path_ = std::move(path); rating_ = std::move(rating); }
  std::uint8_t lastAttacker(std::size_t slot) const { return lastAttacker_.at(slot); }
  using StandResolver = std::function<bool(std::size_t, Vector3)>;
  using FireHandler = std::function<void(std::size_t, float, float, int, float)>;
  using GrenadeHandler = std::function<void(std::size_t, float, float)>;
  using VisibilityResolver = std::function<bool(std::size_t, std::size_t)>;

  explicit TeamMatch(std::uint64_t hostPeerId, TeamProfile profile = {}, bool dedicated = false);
  std::size_t join(std::uint64_t peerId, TeamProfile profile = {}, bool loading = false);
  void finishLoading(std::size_t slot);
  void leave(std::uint64_t peerId);
  void restart(std::uint64_t hostPeerId);
  void start(std::uint64_t peerId);
  // Peer IDs must come from the server transport, not from client payloads.
  void submitHumanInput(std::uint64_t peerId, const PlayerInput& input);
  void submitBotInput(std::size_t slot, const PlayerInput& input);
  void setCollisionResolver(CollisionResolver resolver);
  void setStandResolver(StandResolver resolver);
  void setFireHandler(FireHandler handler);
  void setGrenadeHandler(GrenadeHandler handler);
  void updateBots(float deltaSeconds, const VisibilityResolver& visible);
  void applyDamage(std::size_t attacker, std::size_t target, int damage);
  void applyBlast(std::size_t attacker,
                  const std::array<int, TeamLobby::kSlotCount>& damage);
  void step(float deltaSeconds);

  const TeamLobby& lobby() const { return lobby_; }
  const Player* player(std::size_t slot) const;
  float respawnRemaining(std::size_t slot) const;
  int score(std::size_t team) const;
  std::uint32_t damageDealt(std::size_t slot) const;
  // 0/1 identify a winning team; -1 means no winner.
  int winner() const { return winner_; }

 private:
  struct PendingInput {
    PlayerInput input{};
    float age = 0.0f;
    bool active = false;
    bool fire = false;
    bool reload = false;
    bool grenade = false;
    bool jump = false;
    bool switchWeapon = false;
    float fireYaw = 0.0f;
    float firePitch = 0.0f;
    float grenadeYaw = 0.0f;
    float grenadePitch = 0.0f;
  };

  void rememberInput(std::size_t slot, const PlayerInput& input);
  void damageTarget(std::size_t attacker, std::size_t target, int damage);
  void spawn(std::size_t slot, bool selectSafe = true);
  Vector3 safeSpawn(std::size_t slot, Vector3 fallback) const;
  void resetBot(std::size_t slot);

  PathResolver path_;
  SpawnRating rating_;
  std::array<std::uint8_t, TeamLobby::kSlotCount> lastAttacker_{};
  std::array<bool, TeamLobby::kSlotCount> loading_{};
  TeamLobby lobby_;
  std::array<std::unique_ptr<Player>, TeamLobby::kSlotCount> players_{};
  std::array<float, TeamLobby::kSlotCount> respawn_{};
  std::array<PendingInput, TeamLobby::kSlotCount> inputs_{};
  std::array<Bot, TeamLobby::kSlotCount> bots_{};
  std::array<int, 2> scores_{};
  std::array<std::uint32_t, TeamLobby::kSlotCount> damageDealt_{};
  int winner_ = -1;
  CollisionResolver collisionResolver_;
  StandResolver standResolver_;
  FireHandler fireHandler_;
  GrenadeHandler grenadeHandler_;
};

}  // namespace fireteam
