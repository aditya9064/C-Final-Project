#include "fireteam/TeamMatch.hpp"

#include <algorithm>
#include <cmath>
#include <limits>
#include <stdexcept>
#include <utility>

namespace fireteam {
namespace {

void checkSlot(std::size_t slot) {
  if (slot >= TeamLobby::kSlotCount) {
    throw std::out_of_range("Invalid team slot");
  }
}

}  // namespace

TeamMatch::TeamMatch(std::uint64_t hostPeerId, TeamProfile profile, bool dedicated)
    : lobby_(hostPeerId, profile, dedicated) {}

void TeamMatch::restart(std::uint64_t hostPeerId) {
  lobby_.resetRound(hostPeerId);
  scores_ = {};
  damageDealt_ = {};
  winner_ = -1;
  start(hostPeerId);
}

std::size_t TeamMatch::join(std::uint64_t peerId, TeamProfile profile) {
  const auto slot = lobby_.join(peerId, profile);
  inputs_[slot] = {};
  damageDealt_[slot] = 0;
  return slot;
}

void TeamMatch::leave(std::uint64_t peerId) {
  for (std::size_t i = 0; i < TeamLobby::kSlotCount; ++i) {
    if (lobby_.slots()[i].controller == SlotController::Human &&
        lobby_.slots()[i].peerId == peerId) {
      lobby_.leave(peerId);
      inputs_[i] = {};
      damageDealt_[i] = 0;
      resetBot(i);
      return;
    }
  }
  lobby_.leave(peerId);
}

void TeamMatch::start(std::uint64_t peerId) {
  lobby_.start(peerId);
  for (std::size_t i = 0; i < players_.size(); ++i) {
    spawn(i);
  }
}

void TeamMatch::spawn(std::size_t slot) {
  const bool allied = slot < TeamLobby::kTeamSize;
  const auto rank = slot % TeamLobby::kTeamSize;
  const float x = (allied ? -1.0f : 1.0f) * (42.0f + 2.0f * (rank / 5));
  const float z = static_cast<float>(static_cast<int>(rank % 5) - 1) * 1.5f;
  players_[slot] = std::make_unique<Player>(Vector3{x, 0.0f, z}, 100);
  respawn_[slot] = 0.0f;
  inputs_[slot] = {};
  resetBot(slot);
}

void TeamMatch::resetBot(std::size_t slot) {
  const float side = slot < TeamLobby::kTeamSize ? -1.0f : 1.0f;
  // The open ends of the engine hall, the signal road, and the rail siding.
  constexpr std::array<float, 3> lanes{-18.0f, 4.8f, 17.0f};
  const float lane = lanes[(slot % TeamLobby::kTeamSize) % lanes.size()] +
                     static_cast<float>((slot % TeamLobby::kTeamSize) / 3) * 0.28f;
  bots_[slot] = Bot{{Vector3{side * 37.0f, 0, lane},
                     Vector3{side * 14.0f, 0, lane},
                     Vector3{-side * 14.0f, 0, lane},
                     Vector3{-side * 35.0f, 0, lane}},
                    7.0f + static_cast<float>(slot % TeamLobby::kTeamSize) * 1.5f};
}

void TeamMatch::rememberInput(std::size_t slot, const PlayerInput& input) {
  if (lobby_.phase() != MatchPhase::InGame) {
    throw std::logic_error("Input requires an active match");
  }
  if (!isValidPlayerInput(input)) {
    throw std::invalid_argument("Invalid player movement or aim");
  }
  if (!players_[slot]->isAlive()) {
    return;
  }
  auto& pending = inputs_[slot];
  pending.input = input;
  pending.input.firePressed = false;
  pending.input.reloadPressed = false;
  pending.input.grenadePressed = false;
  pending.input.jumpPressed = false;
  pending.fire |= input.firePressed;
  pending.reload |= input.reloadPressed;
  pending.grenade |= input.grenadePressed;
  pending.jump |= input.jumpPressed;
  if (input.firePressed) {
    pending.fireYaw = input.yaw;
    pending.firePitch = input.pitch;
  }
  if (input.grenadePressed) {
    pending.grenadeYaw = input.yaw;
    pending.grenadePitch = input.pitch;
  }
  pending.age = 0.0f;
  pending.active = true;
}

void TeamMatch::submitHumanInput(std::uint64_t peerId, const PlayerInput& input) {
  for (std::size_t i = 0; i < TeamLobby::kSlotCount; ++i) {
    if (lobby_.slots()[i].controller == SlotController::Human &&
        lobby_.slots()[i].peerId == peerId) {
      rememberInput(i, input);
      return;
    }
  }
  throw std::invalid_argument("Peer does not control a player");
}

void TeamMatch::submitBotInput(std::size_t slot, const PlayerInput& input) {
  checkSlot(slot);
  if (lobby_.slots()[slot].controller != SlotController::Bot) {
    throw std::invalid_argument("Slot is not controlled by a bot");
  }
  rememberInput(slot, input);
}

void TeamMatch::setCollisionResolver(CollisionResolver resolver) {
  collisionResolver_ = std::move(resolver);
}

void TeamMatch::setStandResolver(StandResolver resolver) {
  standResolver_ = std::move(resolver);
}

void TeamMatch::setFireHandler(FireHandler handler) {
  fireHandler_ = std::move(handler);
}

void TeamMatch::setGrenadeHandler(GrenadeHandler handler) {
  grenadeHandler_ = std::move(handler);
}

void TeamMatch::updateBots(float deltaSeconds, const VisibilityResolver& visible) {
  if (!std::isfinite(deltaSeconds) || deltaSeconds < 0.0f) {
    throw std::invalid_argument("Bot time must be finite and non-negative");
  }
  if (!visible) {
    throw std::invalid_argument("Bot visibility resolver is required");
  }
  if (lobby_.phase() != MatchPhase::InGame) {
    throw std::logic_error("Bot updates require an active match");
  }
  for (std::size_t i = 0; i < players_.size(); ++i) {
    if (lobby_.slots()[i].controller != SlotController::Bot ||
        !players_[i]->isAlive()) {
      continue;
    }
    const std::size_t opposingStart = i < TeamLobby::kTeamSize ? TeamLobby::kTeamSize : 0;
    std::size_t target = TeamLobby::kSlotCount;
    float nearest = std::numeric_limits<float>::max();
    bool targetVisible = false;
    for (std::size_t j = opposingStart; j < opposingStart + TeamLobby::kTeamSize; ++j) {
      if (!players_[j]->isAlive()) continue;
      const auto distance = (players_[j]->position() - players_[i]->position()).length();
      const bool canSee = visible(i, j);
      if (target == TeamLobby::kSlotCount ||
          (canSee && !targetVisible) || (canSee == targetVisible && distance < nearest)) {
        target = j;
        nearest = distance;
        targetVisible = canSee;
      }
    }
    if (target == TeamLobby::kSlotCount) {
      inputs_[i] = {};
      continue;
    }
    auto aimTarget = players_[target]->position();
    aimTarget.y += (players_[target]->crouching() ? 0.92f : 1.63f) -
                   (players_[i]->crouching() ? 0.92f : 1.63f);
    auto input = bots_[i].think(players_[i]->position(), aimTarget,
                                targetVisible, deltaSeconds);
    input.reloadPressed = players_[i]->weapon().ammo() == 0;
    submitBotInput(i, input);
  }
}

void TeamMatch::applyDamage(std::size_t attacker, std::size_t target, int damage) {
  checkSlot(attacker);
  checkSlot(target);
  if (damage <= 0) {
    throw std::invalid_argument("Damage must be positive");
  }
  if (lobby_.phase() != MatchPhase::InGame) {
    throw std::logic_error("Damage requires an active match");
  }
  const auto attackingTeam = attacker / TeamLobby::kTeamSize;
  const auto targetTeam = target / TeamLobby::kTeamSize;
  if (attackingTeam == targetTeam || !players_[attacker]->isAlive() ||
      !players_[target]->isAlive()) {
    return;
  }
  damageTarget(attacker, target, damage);
}

void TeamMatch::applyBlast(
    std::size_t attacker, const std::array<int, TeamLobby::kSlotCount>& damage) {
  checkSlot(attacker);
  if (lobby_.phase() != MatchPhase::InGame) {
    throw std::logic_error("Blast requires an active match");
  }
  for (int value : damage) {
    if (value < 0) throw std::invalid_argument("Blast damage cannot be negative");
  }
  for (std::size_t target = 0; target < damage.size(); ++target) {
    if (lobby_.phase() != MatchPhase::InGame) break;
    if (damage[target] > 0 && attacker / TeamLobby::kTeamSize != target / TeamLobby::kTeamSize &&
        players_[target]->isAlive()) {
      damageTarget(attacker, target, damage[target]);
    }
  }
}

void TeamMatch::damageTarget(std::size_t attacker, std::size_t target, int damage) {
  const auto attackingTeam = attacker / TeamLobby::kTeamSize;
  const int before = players_[target]->health() + players_[target]->shield();
  players_[target]->applyDamage(damage);
  const int dealt = before - players_[target]->health() - players_[target]->shield();
  damageDealt_[attacker] += static_cast<std::uint32_t>(dealt);
  if (!players_[target]->isAlive()) {
    respawn_[target] = kRespawnSeconds;
    inputs_[target] = {};
    ++scores_[attackingTeam];
    if (scores_[attackingTeam] >= kWinningScore) {
      winner_ = static_cast<int>(attackingTeam);
      lobby_.finish();
    }
  }
}

void TeamMatch::step(float deltaSeconds) {
  if (!std::isfinite(deltaSeconds) || deltaSeconds < 0.0f) {
    throw std::invalid_argument("Match time must be finite and non-negative");
  }
  if (lobby_.phase() != MatchPhase::InGame) {
    return;
  }
  for (std::size_t i = 0; i < players_.size(); ++i) {
    if (lobby_.phase() != MatchPhase::InGame) {
      break;
    }
    if (!players_[i]->isAlive()) {
      respawn_[i] = std::max(0.0f, respawn_[i] - deltaSeconds);
      if (respawn_[i] <= 0.0f) {
        spawn(i);
      }
    } else {
      auto& player = *players_[i];
      auto& pending = inputs_[i];
      player.update(deltaSeconds);
      if (pending.active) {
        pending.age += deltaSeconds;
        if (pending.age > kInputTimeoutSeconds) {
          pending = {};
        }
      }
      const auto previous = player.position();
      PlayerInput input{.yaw = player.yaw(), .pitch = player.pitch(),
                        .crouch = player.crouching()};
      if (pending.active) input = pending.input;
      if (player.crouching() && !input.crouch && standResolver_ &&
          !standResolver_(i, previous)) {
        input.crouch = true;
      }
      input.sprint = input.sprint && !pending.fire && !pending.reload;
      player.applyInput(input, deltaSeconds);
      player.applyVerticalMotion(std::exchange(pending.jump, false), deltaSeconds);
      const auto desired = player.position();
      player.setPosition(previous);
      const auto resolved = collisionResolver_ ? collisionResolver_(i, desired)
                                               : Vector3{desired.x, std::max(0.0f, desired.y), desired.z};
      constexpr float kMaxCoordinate = 10000.0f;
      if (!std::isfinite(resolved.x) || !std::isfinite(resolved.y) ||
          !std::isfinite(resolved.z) || std::abs(resolved.x) > kMaxCoordinate ||
          std::abs(resolved.y) > kMaxCoordinate ||
          std::abs(resolved.z) > kMaxCoordinate) {
        throw std::invalid_argument("Invalid resolved player position");
      }
      player.setPosition(resolved);
      player.resolveVerticalMotion(desired.y, resolved.y, deltaSeconds);
      if (std::exchange(pending.reload, false)) {
        player.weapon().reload();
      }
      if (std::exchange(pending.grenade, false) && grenadeHandler_) {
        grenadeHandler_(i, pending.grenadeYaw, pending.grenadePitch);
      }
      if (std::exchange(pending.fire, false) && player.weapon().fire() &&
          fireHandler_) {
        fireHandler_(i, pending.fireYaw, pending.firePitch,
                     player.weapon().damage(), player.weapon().range());
      }
    }
  }
}

const Player* TeamMatch::player(std::size_t slot) const {
  checkSlot(slot);
  return players_[slot].get();
}

float TeamMatch::respawnRemaining(std::size_t slot) const {
  checkSlot(slot);
  return respawn_[slot];
}

int TeamMatch::score(std::size_t team) const {
  if (team >= scores_.size()) {
    throw std::out_of_range("Invalid team");
  }
  return scores_[team];
}

std::uint32_t TeamMatch::damageDealt(std::size_t slot) const {
  checkSlot(slot);
  return damageDealt_[slot];
}

}  // namespace fireteam
