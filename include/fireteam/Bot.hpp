#pragma once

#include <array>
#include <cstddef>
#include <functional>
#include <random>

#include "fireteam/Player.hpp"

namespace fireteam {

// Patrol/engage behavior adapted from Khushal's combat branch. Movement,
// sight and damage are resolved by the authoritative session and arena.
class Bot {
 public:
  Bot() = default;
  explicit Bot(std::array<Vector3, 4> waypoints, float grenadeDelay = 7.0f, unsigned seed = 1);
  PlayerInput think(Vector3 position, Vector3 target, bool targetVisible,
                    float deltaSeconds, const std::function<Vector3(Vector3, Vector3)>& nextStep = {}, std::size_t targetId = 0);

 private:
  std::array<Vector3, 4> waypoints_{{{18, 0, 0}, {12, 0, 0},
                                     {12, 0, 6}, {18, 0, 6}}};
  std::size_t waypoint_ = 0;
  float fireCooldown_ = 0.0f;
  float grenadeCooldown_ = 7.0f;
  float sightTime_ = 0.0f;
  std::size_t shotIndex_ = 0;
  std::size_t targetId_ = 0;
  std::minstd_rand aimRandom_{1};
  Vector3 lastPosition_{};
  bool hasLastPosition_ = false;
  bool wasMoving_ = false;
  int strafeDirection_ = 1;
  std::minstd_rand movementRandom_{907};
  float strafeRemaining_ = 1.8f;
  float holdRemaining_ = 0.0f;
  float blockedTime_ = 0.0f;
  float recoveryTime_ = 0.0f;
};

}  // namespace fireteam
