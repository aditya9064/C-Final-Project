#include "fireteam/Bot.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace fireteam {

Bot::Bot(std::array<Vector3, 4> waypoints, float grenadeDelay)
    : waypoints_(waypoints), grenadeCooldown_(grenadeDelay) {
  if (!std::isfinite(grenadeDelay) || grenadeDelay < 0.0f) {
    throw std::invalid_argument("Bot grenade delay must be finite and non-negative");
  }
}

PlayerInput Bot::think(Vector3 position, Vector3 target, bool targetVisible,
                       float deltaSeconds, const std::function<Vector3(Vector3, Vector3)>& nextStep) {
  if (!std::isfinite(deltaSeconds) || deltaSeconds < 0.0f) {
    throw std::invalid_argument("Bot update time must be finite and non-negative");
  }
  if (hasLastPosition_ && wasMoving_ && deltaSeconds > 0.0f) {
    Vector3 displacement = position - lastPosition_;
    displacement.y = 0.0f;
    if (displacement.length() < deltaSeconds * 0.1f) {
      blockedTime_ += deltaSeconds;
    } else {
      blockedTime_ = 0.0f;
    }
    if (blockedTime_ >= 0.6f) {
      strafeDirection_ = -strafeDirection_;
      waypoint_ = (waypoint_ + 1) % waypoints_.size();
      recoveryTime_ = 1.0f;
      blockedTime_ = 0.0f;
    }
  }
  lastPosition_ = position;
  hasLastPosition_ = true;
  recoveryTime_ = std::max(0.0f, recoveryTime_ - deltaSeconds);
  fireCooldown_ = std::max(0.0f, fireCooldown_ - deltaSeconds);
  grenadeCooldown_ = std::max(0.0f, grenadeCooldown_ - deltaSeconds);
  const float heightDifference = target.y - position.y;
  Vector3 direction = target - position;
  direction.y = 0.0f;
  PlayerInput input;
  if (targetVisible && direction.length() <= 40.0f) {
    sightTime_ += deltaSeconds;
    strafeTime_ += deltaSeconds;
    if (strafeTime_ >= 2.0f) {
      strafeDirection_ = -strafeDirection_;
      strafeTime_ = 0.0f;
    }
    input.yaw = std::atan2(direction.x, -direction.z);
    input.pitch = std::atan2(heightDifference, direction.length());
    input.moveX = 0.5f * static_cast<float>(strafeDirection_);
    input.moveZ = direction.length() > 17.0f ? 0.55f : (direction.length() < 5.0f ? -0.3f : 0.0f);
    if (sightTime_ >= 1.5f && grenadeCooldown_ <= 0.0f &&
        direction.length() >= 10.0f && direction.length() <= 19.0f) {
      input.grenadePressed = true;
      grenadeCooldown_ = 18.0f;
    }
    if (sightTime_ >= 0.8f && fireCooldown_ <= 0.0f) {
      constexpr std::array<float, 6> aimOffsets{0.035f, 0.0f, -0.025f,
                                               0.012f, 0.0f, -0.035f};
      constexpr float pi = 3.14159265358979323846f;
      input.yaw = std::remainder(input.yaw + aimOffsets[shotIndex_ % aimOffsets.size()],
                                 2.0f * pi);
      ++shotIndex_;
      input.firePressed = true;
      // Short volleys alternate with a readable pause between attacks.
      fireCooldown_ = shotIndex_ % 3 == 0 ? 1.05f : 0.21f;
    }
    wasMoving_ = true;
    return input;
  }
  sightTime_ = 0.0f;
  direction = waypoints_[waypoint_] - position;
  direction.y = 0.0f;
  if (direction.length() < 0.5f) {
    waypoint_ = (waypoint_ + 1) % waypoints_.size();
    direction = waypoints_[waypoint_] - position;
  }
  if (nextStep) {
    direction = nextStep(position, waypoints_[waypoint_]) - position;
    direction.y = 0.0f;
    if (direction.length() < 0.05f) return input;
  }
  input.yaw = std::atan2(direction.x, -direction.z);
  input.moveX = !nextStep && recoveryTime_ > 0.0f ? 0.7f * static_cast<float>(strafeDirection_) : 0.0f;
  input.moveZ = !nextStep && recoveryTime_ > 0.0f ? 0.3f : 1.0f;
  wasMoving_ = true;
  return input;
}

}  // namespace fireteam
