#pragma once

#include <memory>

#include "fireteam/Entity.hpp"
#include "fireteam/Weapon.hpp"

namespace fireteam {

// Local movement is measured in player-relative axes; aim angles are radians.
struct PlayerInput {
  float moveX = 0.0f;
  float moveZ = 0.0f;
  float yaw = 0.0f;
  float pitch = 0.0f;
  bool firePressed = false;
  bool reloadPressed = false;
  bool grenadePressed = false;
  bool crouch = false;
  bool jumpPressed = false;
  bool sprint = false;
};

bool isValidPlayerInput(const PlayerInput& input) noexcept;

class Player : public Entity {
 public:
  static constexpr float kDefaultMoveSpeed = 5.0f;
  static constexpr float kCrouchSpeedFactor = 0.6f;

  explicit Player(Vector3 position, int maxHealth,
                  float moveSpeed = kDefaultMoveSpeed);

  // Applies movement and view angles; returns true when a fire request was
  // present for the combat system to handle.
  bool applyInput(const PlayerInput& input, float deltaSeconds);
  void applyVerticalMotion(bool jump, float deltaSeconds);
  void resolveVerticalMotion(float desiredY, float resolvedY, float deltaSeconds);
  void applyDamage(int amount) override;

  float yaw() const { return yaw_; }
  float pitch() const { return pitch_; }
  float moveSpeed() const { return moveSpeed_; }
  float verticalSpeed() const { return verticalVelocity_; }
  bool grounded() const { return grounded_; }
  bool crouching() const { return crouching_; }
  int shield() const { return shield_; }
  int maxShield() const { return 100; }
  Weapon& weapon() { return *weapon_; }
  const Weapon& weapon() const { return *weapon_; }

  void update(float deltaSeconds) override;

 private:
  float yaw_ = 0.0f;
  float pitch_ = 0.0f;
  float moveSpeed_;
  bool crouching_ = false;
  float verticalVelocity_ = 0.0f;
  bool grounded_ = true;
  int shield_ = 100;
  std::unique_ptr<Weapon> weapon_;
};

}  // namespace fireteam
