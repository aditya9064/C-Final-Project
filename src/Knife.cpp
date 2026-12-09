#include "fireteam/Knife.hpp"

namespace fireteam {

// The magazine size and reload time are required by Weapon but never used,
// because a knife doesn't use ammo.
Knife::Knife() : Weapon(kDamage, kReach, kSwingCooldown, 1, 1.0f) {}

}  // namespace fireteam
