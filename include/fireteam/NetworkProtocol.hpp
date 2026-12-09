#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <span>

#include "fireteam/GameState.hpp"
#include "fireteam/Player.hpp"
#include "fireteam/TeamLobby.hpp"

namespace fireteam {

using ClientInput = PlayerInput;

struct PlayerSnapshot {
  std::uint32_t playerId = 0;
  Vector3 position;
  float yaw = 0.0f;
  float pitch = 0.0f;
  std::int32_t health = 0;
  std::int32_t maxHealth = 0;
  std::int32_t ammo = 0;
  std::int32_t maxAmmo = 0;
  bool reloading = false;
  std::uint32_t shotsFired = 0;
  std::int32_t shield = 0;
  std::int32_t maxShield = 0;
  bool crouching = false;
  std::uint32_t damageDealt = 0;
  bool knifeOut = false;
};

struct GameSnapshot {
  MatchPhase phase = MatchPhase::Lobby;
  // Player ID zero marks an unoccupied slot.
  std::array<PlayerSnapshot, 2> players{};
  struct GrenadeState {
    bool active = false;
    Vector3 position;
  };
  std::array<GrenadeState, 2> grenades{};
};

struct TeamSnapshot {
  MatchPhase phase = MatchPhase::Lobby;
  std::uint8_t localSlot = 0;
  std::array<std::uint8_t, 2> scores{};
  std::array<SlotController, TeamLobby::kSlotCount> controllers{};
  std::array<std::uint8_t, TeamLobby::kSlotCount> lastAttacker{};
  std::array<std::string, TeamLobby::kSlotCount> tags{};
  std::array<float, TeamLobby::kSlotCount> respawnRemaining{};
  std::array<PlayerSnapshot, TeamLobby::kSlotCount> players{};
  std::array<GameSnapshot::GrenadeState, TeamLobby::kSlotCount> grenades{};
};

class NetworkProtocol {
 public:
  // Version 10 uses little-endian integers and IEEE-754 32-bit floats.
  // (Version 10 added the weapon switch button.)
  static constexpr std::size_t kClientInputPacketSize = 28;
  static constexpr std::size_t kGameSnapshotPacketSize = 172;
  static constexpr std::size_t kJoinPacketSize = 9 + TeamProfile::kTagLength;
  static constexpr std::size_t kTeamSlices = 12 + TeamLobby::kSlotCount * (6 + TeamProfile::kTagLength);
  static constexpr std::size_t kTeamSnapshotPacketSize =
      kTeamSlices + TeamLobby::kTeamSize * kGameSnapshotPacketSize;
  static std::array<std::uint8_t, kJoinPacketSize> encodeJoin(const TeamProfile& profile);
  static TeamProfile decodeJoin(std::span<const std::uint8_t> packet);

  static std::array<std::uint8_t, kClientInputPacketSize> encodeClientInput(
      const ClientInput& input);
  static ClientInput decodeClientInput(std::span<const std::uint8_t> packet);

  static std::array<std::uint8_t, kGameSnapshotPacketSize> encodeGameSnapshot(
      const GameSnapshot& snapshot);
  static GameSnapshot decodeGameSnapshot(std::span<const std::uint8_t> packet);
  static std::array<std::uint8_t, kTeamSnapshotPacketSize> encodeTeamSnapshot(
      const TeamSnapshot& snapshot);
  static TeamSnapshot decodeTeamSnapshot(std::span<const std::uint8_t> packet);
};

}  // namespace fireteam
