#pragma once

#include "fireteam/Weapon.hpp"

namespace fireteam {

// A melee weapon: short reach, big damage, slow swings and no ammo.
class Knife final : public Weapon {
 public:
  static constexpr int kDamage = 55;
  static constexpr float kReach = 2.5f;           // metres
  static constexpr float kSwingCooldown = 0.6f;   // seconds between swings

  Knife();

  bool usesAmmo() const override { return false; }
};

}  // namespace fireteam
