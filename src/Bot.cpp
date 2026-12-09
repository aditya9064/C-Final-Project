#include "fireteam/Bot.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace fireteam {

Bot::Bot(std::array<Vector3, 4> waypoints, float grenadeDelay, unsigned seed)
    : waypoints_(waypoints), grenadeCooldown_(grenadeDelay), aimRandom_(seed), movementRandom_(seed * 2654435761u) {
  strafeDirection_ = seed % 2 ? 1 : -1;
  strafeRemaining_ = std::uniform_real_distribution<float>(0.8f, 2.6f)(movementRandom_);
  if (!std::isfinite(grenadeDelay) || grenadeDelay < 0.0f) {
    throw std::invalid_argument("Bot grenade delay must be finite and non-negative");
  }
}

PlayerInput Bot::think(Vector3 position, Vector3 target, bool targetVisible,
                       float deltaSeconds, const std::function<Vector3(Vector3, Vector3)>& nextStep, std::size_t targetId) {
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
  holdRemaining_ = std::max(0.0f, holdRemaining_ - deltaSeconds);
  const float heightDifference = target.y - position.y;
  Vector3 direction = target - position;
  direction.y = 0.0f;
  PlayerInput input;
  if (targetVisible && direction.length() <= 40.0f) {
    if (targetId != targetId_) {
      targetId_ = targetId;
      sightTime_ = 0.0f;
    }
    sightTime_ += deltaSeconds;
    strafeRemaining_ -= deltaSeconds;
    if (strafeRemaining_ <= 0.0f) {
      strafeDirection_ = -strafeDirection_;
      holdRemaining_ = std::uniform_real_distribution<float>(0.0f, 0.85f)(movementRandom_);
      strafeRemaining_ = holdRemaining_ + std::uniform_real_distribution<float>(0.8f, 2.6f)(movementRandom_);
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
    if (sightTime_ >= 1.0f && fireCooldown_ <= 0.0f) {
      // A lateral miss remains possible up close, and angular error grows with range.
      const float spread = std::atan2(0.55f, std::max(direction.length(), 1.0f)) + 0.035f;
      std::uniform_real_distribution<float> offset(-spread, spread);
      constexpr float pi = 3.14159265358979323846f;
      input.yaw = std::remainder(input.yaw + offset(aimRandom_), 2.0f * pi);
      input.pitch = std::clamp(input.pitch + offset(aimRandom_) * 0.45f, -1.5f, 1.5f);
      ++shotIndex_;
      input.firePressed = true;
      // Short volleys alternate with a readable pause between attacks.
      fireCooldown_ = shotIndex_ % 3 == 0 ? 1.45f : 0.28f;
    }
    if (holdRemaining_ > 0.0f && direction.length() >= 5.0f) {
      input.moveX = 0.0f;
      input.moveZ = 0.0f;
    }
    wasMoving_ = input.moveX != 0.0f || input.moveZ != 0.0f;
    return input;
  }
  sightTime_ = 0.0f;
  direction = waypoints_[waypoint_] - position;
  direction.y = 0.0f;
  if (direction.length() < 1.4f) {
    if (waypoint_ != 0 && std::bernoulli_distribution(0.55)(movementRandom_))
      holdRemaining_ = std::uniform_real_distribution<float>(0.45f, 1.6f)(movementRandom_);
    waypoint_ = (waypoint_ + 1) % waypoints_.size();
    direction = waypoints_[waypoint_] - position;
  }
  if (holdRemaining_ > 0.0f) {
    wasMoving_ = false;
    input.yaw = std::atan2(direction.x, -direction.z);
    return input;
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
