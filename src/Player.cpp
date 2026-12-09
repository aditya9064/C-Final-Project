#include "fireteam/Player.hpp"
#include "fireteam/Knife.hpp"
#include "fireteam/Rifle.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>

namespace fireteam {
namespace {

constexpr float kPi = 3.14159265358979323846f;
constexpr float kHalfPi = kPi / 2.0f;

}  // namespace

bool isValidPlayerInput(const PlayerInput& input) noexcept {
  return std::isfinite(input.moveX) && std::isfinite(input.moveZ) &&
         input.moveX >= -1.0f && input.moveX <= 1.0f &&
         input.moveZ >= -1.0f && input.moveZ <= 1.0f &&
         input.moveX * input.moveX + input.moveZ * input.moveZ <= 1.0001f &&
         std::isfinite(input.yaw) && input.yaw >= -kPi && input.yaw <= kPi &&
         std::isfinite(input.pitch) && input.pitch >= -kHalfPi &&
         input.pitch <= kHalfPi;
}

Player::Player(Vector3 position, int maxHealth, float moveSpeed)
    : Entity(position, maxHealth), moveSpeed_(moveSpeed),
      weapon_(std::make_unique<Rifle>()),
      knife_(std::make_unique<Knife>()) {
  if (!std::isfinite(moveSpeed_) || moveSpeed_ < 0.0f) {
    throw std::invalid_argument("moveSpeed must be finite and non-negative");
  }
}

void Player::applyDamage(int amount) {
  if (amount <= 0) {
    return;
  }
  const int absorbed = std::min(shield_, amount);
  shield_ -= absorbed;
  Entity::applyDamage(amount - absorbed);
}

bool Player::applyInput(const PlayerInput& input, float deltaSeconds) {
  if (!std::isfinite(deltaSeconds) || deltaSeconds < 0.0f) {
    throw std::invalid_argument("deltaSeconds must be finite and non-negative");
  }
  if (!isValidPlayerInput(input)) {
    throw std::invalid_argument("Player input contains invalid movement or aim");
  }
  if (!isAlive()) {
    return false;
  }

  yaw_ = input.yaw;
  pitch_ = input.pitch;
  crouching_ = input.crouch;

  const float sinYaw = std::sin(yaw_);
  const float cosYaw = std::cos(yaw_);
  const Vector3 right{cosYaw, 0.0f, sinYaw};
  const Vector3 forward{sinYaw, 0.0f, -cosYaw};
  const Vector3 movement = right * input.moveX + forward * input.moveZ;
  const bool running = input.sprint && input.moveZ > 0.5f && !crouching_ &&
                       !input.firePressed && !input.reloadPressed && !weapon_->reloading();
  const float pace = crouching_ ? kCrouchSpeedFactor : (running ? 1.45f : 1.0f);
  position_ += movement * (moveSpeed_ * pace * deltaSeconds);

  return input.firePressed;
}

void Player::applyVerticalMotion(bool jump, float deltaSeconds) {
  if (!std::isfinite(deltaSeconds) || deltaSeconds < 0.0f) {
    throw std::invalid_argument("deltaSeconds must be finite and non-negative");
  }
  if (jump && grounded_) {
    verticalVelocity_ = 5.5f;
    grounded_ = false;
  }
  verticalVelocity_ -= 9.8f * deltaSeconds;
  position_.y += verticalVelocity_ * deltaSeconds;
}

void Player::resolveVerticalMotion(float desiredY, float resolvedY, float deltaSeconds) {
  if (deltaSeconds == 0.0f) return;
  constexpr float tolerance = 0.00001f;
  const bool landed = verticalVelocity_ < 0.0f && resolvedY > desiredY + tolerance;
  const bool hitCeiling = verticalVelocity_ > 0.0f && resolvedY < desiredY - tolerance;
  if (landed || hitCeiling) {
    grounded_ = landed;
    verticalVelocity_ = 0.0f;
  } else {
    grounded_ = false;
  }
}

void Player::update(float deltaSeconds) {
  if (!std::isfinite(deltaSeconds) || deltaSeconds < 0.0f) {
    throw std::invalid_argument("deltaSeconds must be finite and non-negative");
  }
  // Both weapons keep counting down, so a reload or swing cooldown
  // still finishes while the other weapon is out.
  weapon_->update(deltaSeconds);
  knife_->update(deltaSeconds);
  switchRemaining_ = std::max(0.0f, switchRemaining_ - deltaSeconds);
}

bool Player::switchWeapon() {
  if (!isAlive() || !readyToAttack()) {
    return false;
  }
  knifeOut_ = !knifeOut_;
  switchRemaining_ = kSwitchSeconds;
  return true;
}

}  // namespace fireteam
