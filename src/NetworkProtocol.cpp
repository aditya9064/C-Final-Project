#include "fireteam/NetworkProtocol.hpp"
#include "fireteam/TeamMatch.hpp"

#include <bit>
#include <algorithm>
#include <cmath>
#include <limits>
#include <stdexcept>

namespace fireteam {
namespace {

constexpr std::array<std::uint8_t, 4> kMagic{'F', 'T', 'S', 'K'};
constexpr std::uint8_t kVersion = 10;
constexpr std::uint8_t kClientInputType = 1;
constexpr std::uint8_t kGameSnapshotType = 2;
constexpr std::uint8_t kTeamSnapshotType = 3;
constexpr float kMaxWorldCoordinate = 10000.0f;

static_assert(sizeof(float) == sizeof(std::uint32_t));
static_assert(std::numeric_limits<float>::is_iec559);

void writeU32(std::span<std::uint8_t> bytes, std::size_t offset,
              std::uint32_t value) {
  for (std::size_t i = 0; i < sizeof(value); ++i) {
    bytes[offset + i] = static_cast<std::uint8_t>(value >> (i * 8));
  }
}

std::uint32_t readU32(std::span<const std::uint8_t> bytes,
                      std::size_t offset) {
  std::uint32_t value = 0;
  for (std::size_t i = 0; i < sizeof(value); ++i) {
    value |= static_cast<std::uint32_t>(bytes[offset + i]) << (i * 8);
  }
  return value;
}

void writeI32(std::span<std::uint8_t> bytes, std::size_t offset,
              std::int32_t value) {
  writeU32(bytes, offset, std::bit_cast<std::uint32_t>(value));
}

std::int32_t readI32(std::span<const std::uint8_t> bytes,
                     std::size_t offset) {
  return std::bit_cast<std::int32_t>(readU32(bytes, offset));
}

void writeFloat(std::span<std::uint8_t> bytes, std::size_t offset,
                float value) {
  writeU32(bytes, offset, std::bit_cast<std::uint32_t>(value));
}

float readFloat(std::span<const std::uint8_t> bytes, std::size_t offset) {
  return std::bit_cast<float>(readU32(bytes, offset));
}

void writeHeader(std::span<std::uint8_t> packet, std::uint8_t type) {
  for (std::size_t i = 0; i < kMagic.size(); ++i) {
    packet[i] = kMagic[i];
  }
  packet[4] = kVersion;
  packet[5] = type;
  packet[6] = 0;
  packet[7] = 0;
}

void validateHeader(std::span<const std::uint8_t> packet,
                    std::size_t expectedSize, std::uint8_t expectedType) {
  if (packet.size() != expectedSize) {
    throw std::invalid_argument("Network packet has an invalid size");
  }
  for (std::size_t i = 0; i < kMagic.size(); ++i) {
    if (packet[i] != kMagic[i]) {
      throw std::invalid_argument("Network packet has an invalid signature");
    }
  }
  if (packet[4] != kVersion || packet[5] != expectedType || packet[6] != 0 ||
      packet[7] != 0) {
    throw std::invalid_argument("Network packet has an unsupported header");
  }
}

bool validPosition(const Vector3& position) {
  return std::isfinite(position.x) && std::isfinite(position.y) &&
         std::isfinite(position.z) &&
         std::abs(position.x) <= kMaxWorldCoordinate &&
         std::abs(position.y) <= kMaxWorldCoordinate &&
         std::abs(position.z) <= kMaxWorldCoordinate;
}

void validateInput(const ClientInput& input) {
  if (!isValidPlayerInput(input)) {
    throw std::invalid_argument("Client input contains invalid movement or aim");
  }
}

void validatePlayer(const PlayerSnapshot& player) {
  if (player.playerId == 0) {
    if (player.position != Vector3{} || player.yaw != 0.0f ||
        player.pitch != 0.0f || player.health != 0 || player.maxHealth != 0 ||
        player.ammo != 0 || player.maxAmmo != 0 || player.reloading ||
        player.shotsFired != 0 || player.shield != 0 || player.maxShield != 0 ||
        player.crouching || player.damageDealt != 0 || player.knifeOut) {
      throw std::invalid_argument("Empty player slot must have zero state");
    }
    return;
  }

  if (!validPosition(player.position) ||
      !isValidPlayerInput(
          PlayerInput{.yaw = player.yaw, .pitch = player.pitch}) ||
      player.maxHealth <= 0 || player.health < 0 ||
      player.health > player.maxHealth || player.maxAmmo <= 0 ||
      player.ammo < 0 || player.ammo > player.maxAmmo ||
      player.maxShield <= 0 || player.shield < 0 || player.shield > player.maxShield) {
    throw std::invalid_argument("Player snapshot contains invalid state");
  }
}

void validateSnapshot(const GameSnapshot& snapshot) {
  switch (snapshot.phase) {
    case MatchPhase::Lobby:
    case MatchPhase::InGame:
    case MatchPhase::MatchOver:
      break;
    default:
      throw std::invalid_argument("Game snapshot has an invalid match phase");
  }

  for (const auto& player : snapshot.players) {
    validatePlayer(player);
  }
  for (const auto& grenade : snapshot.grenades) {
    if (!validPosition(grenade.position) || (!grenade.active && grenade.position != Vector3{})) {
      throw std::invalid_argument("Grenade snapshot contains invalid state");
    }
  }
  if (snapshot.players[0].playerId != 0 &&
      snapshot.players[0].playerId == snapshot.players[1].playerId) {
    throw std::invalid_argument("Player snapshot IDs must be unique");
  }
}

void validateTeamSnapshot(const TeamSnapshot& snapshot) {
  if (snapshot.localSlot >= TeamLobby::kSlotCount ||
      snapshot.controllers[snapshot.localSlot] != SlotController::Human) {
    throw std::invalid_argument("Invalid team snapshot local slot");
  }
  if (snapshot.scores[0] > TeamMatch::kWinningScore || snapshot.scores[1] > TeamMatch::kWinningScore ||
      (snapshot.scores[0] == TeamMatch::kWinningScore && snapshot.scores[1] == TeamMatch::kWinningScore)) {
    throw std::invalid_argument("Invalid team score");
  }
  const bool finished = snapshot.scores[0] == TeamMatch::kWinningScore || snapshot.scores[1] == TeamMatch::kWinningScore;
  if ((snapshot.phase == MatchPhase::MatchOver) != finished ||
      (snapshot.phase == MatchPhase::Lobby &&
       (snapshot.scores[0] != 0 || snapshot.scores[1] != 0))) {
    throw std::invalid_argument("Team score does not match phase");
  }
  if (snapshot.phase != MatchPhase::Lobby && snapshot.phase != MatchPhase::InGame &&
      snapshot.phase != MatchPhase::MatchOver) {
    throw std::invalid_argument("Invalid team phase");
  }
  for (std::size_t i = 0; i < TeamLobby::kSlotCount; ++i) {
    if (snapshot.lastAttacker[i] > TeamLobby::kSlotCount) throw std::invalid_argument("Invalid last attacker");
    const auto controller = snapshot.controllers[i];
    if (controller != SlotController::Empty && controller != SlotController::Human &&
        controller != SlotController::Bot) {
      throw std::invalid_argument("Invalid team controller");
    }
    if (controller == SlotController::Empty && snapshot.phase != MatchPhase::Lobby)
      throw std::invalid_argument("Active team slot is empty");
    TeamProfile{0, snapshot.tags[i]}.validate();
    const auto& player = snapshot.players[i];
    if ((snapshot.phase == MatchPhase::Lobby && player.playerId != 0) ||
        (snapshot.phase != MatchPhase::Lobby &&
         (player.playerId != i + 1 || player.maxHealth != 100 || player.maxShield != 100))) {
      throw std::invalid_argument("Invalid team player slot");
    }
    const float remaining = snapshot.respawnRemaining[i];
    if (!std::isfinite(remaining) || remaining < 0.0f || remaining > TeamMatch::kRespawnSeconds ||
        (player.health > 0 && remaining != 0.0f) ||
        (snapshot.phase == MatchPhase::Lobby && remaining != 0.0f) ||
        (snapshot.phase != MatchPhase::Lobby && player.health == 0 && remaining <= 0.0f)) {
      throw std::invalid_argument("Invalid team respawn timer");
    }
    if (snapshot.phase == MatchPhase::Lobby && snapshot.grenades[i].active) {
      throw std::invalid_argument("Lobby cannot contain active grenades");
    }
  }
}

}  // namespace

std::array<std::uint8_t, NetworkProtocol::kClientInputPacketSize>
NetworkProtocol::encodeClientInput(const ClientInput& input) {
  validateInput(input);

  std::array<std::uint8_t, kClientInputPacketSize> packet{};
  writeHeader(packet, kClientInputType);
  writeFloat(packet, 8, input.moveX);
  writeFloat(packet, 12, input.moveZ);
  writeFloat(packet, 16, input.yaw);
  writeFloat(packet, 20, input.pitch);
  packet[24] = input.firePressed ? 1 : 0;
  packet[25] = input.reloadPressed ? 1 : 0;
  packet[26] = input.grenadePressed ? 1 : 0;
  // Byte 27 packs the held/one-shot buttons into bits.
  packet[27] = (input.crouch ? 1 : 0) | (input.jumpPressed ? 2 : 0) |
               (input.sprint ? 4 : 0) | (input.switchPressed ? 8 : 0);
  return packet;
}

ClientInput NetworkProtocol::decodeClientInput(
    std::span<const std::uint8_t> packet) {
  validateHeader(packet, kClientInputPacketSize, kClientInputType);
  if (packet[24] > 1 || packet[25] > 1 || packet[26] > 1 ||
      packet[27] > 15) {
    throw std::invalid_argument("Client input has invalid button data");
  }

  ClientInput input{
      .moveX = readFloat(packet, 8),
      .moveZ = readFloat(packet, 12),
      .yaw = readFloat(packet, 16),
      .pitch = readFloat(packet, 20),
      .firePressed = packet[24] != 0,
      .reloadPressed = packet[25] != 0,
      .grenadePressed = packet[26] != 0,
      .crouch = (packet[27] & 1) != 0,
      .jumpPressed = (packet[27] & 2) != 0,
      .sprint = (packet[27] & 4) != 0,
      .switchPressed = (packet[27] & 8) != 0,
  };
  validateInput(input);
  return input;
}

std::array<std::uint8_t, NetworkProtocol::kGameSnapshotPacketSize>
NetworkProtocol::encodeGameSnapshot(const GameSnapshot& snapshot) {
  validateSnapshot(snapshot);

  std::array<std::uint8_t, kGameSnapshotPacketSize> packet{};
  writeHeader(packet, kGameSnapshotType);
  packet[8] = static_cast<std::uint8_t>(snapshot.phase);
  packet[9] = static_cast<std::uint8_t>(snapshot.players.size());

  std::size_t offset = 12;
  for (const auto& player : snapshot.players) {
    writeU32(packet, offset, player.playerId);
    writeFloat(packet, offset + 4, player.position.x);
    writeFloat(packet, offset + 8, player.position.y);
    writeFloat(packet, offset + 12, player.position.z);
    writeFloat(packet, offset + 16, player.yaw);
    writeFloat(packet, offset + 20, player.pitch);
    writeI32(packet, offset + 24, player.health);
    writeI32(packet, offset + 28, player.maxHealth);
    writeI32(packet, offset + 32, player.ammo);
    writeI32(packet, offset + 36, player.maxAmmo);
    writeU32(packet, offset + 40, player.reloading ? 1 : 0);
    writeU32(packet, offset + 44, player.shotsFired);
    writeI32(packet, offset + 48, player.shield);
    writeI32(packet, offset + 52, player.maxShield);
    // Bit 1 = crouching, bit 2 = knife out (shares the crouch slot).
    writeU32(packet, offset + 56, (player.crouching ? 1 : 0) | (player.knifeOut ? 2 : 0));
    writeU32(packet, offset + 60, player.damageDealt);
    offset += 64;
  }
  for (const auto& grenade : snapshot.grenades) {
    writeU32(packet, offset, grenade.active ? 1 : 0);
    writeFloat(packet, offset + 4, grenade.position.x);
    writeFloat(packet, offset + 8, grenade.position.y);
    writeFloat(packet, offset + 12, grenade.position.z);
    offset += 16;
  }
  return packet;
}

GameSnapshot NetworkProtocol::decodeGameSnapshot(
    std::span<const std::uint8_t> packet) {
  validateHeader(packet, kGameSnapshotPacketSize, kGameSnapshotType);
  if (packet[9] != 2 || packet[10] != 0 || packet[11] != 0) {
    throw std::invalid_argument("Game snapshot has invalid player count");
  }

  GameSnapshot snapshot;
  switch (packet[8]) {
    case static_cast<std::uint8_t>(MatchPhase::Lobby):
      snapshot.phase = MatchPhase::Lobby;
      break;
    case static_cast<std::uint8_t>(MatchPhase::InGame):
      snapshot.phase = MatchPhase::InGame;
      break;
    case static_cast<std::uint8_t>(MatchPhase::MatchOver):
      snapshot.phase = MatchPhase::MatchOver;
      break;
    default:
      throw std::invalid_argument("Game snapshot has an invalid match phase");
  }

  std::size_t offset = 12;
  for (auto& player : snapshot.players) {
    player.playerId = readU32(packet, offset);
    player.position = Vector3{
        readFloat(packet, offset + 4),
        readFloat(packet, offset + 8),
        readFloat(packet, offset + 12),
    };
    player.yaw = readFloat(packet, offset + 16);
    player.pitch = readFloat(packet, offset + 20);
    player.health = readI32(packet, offset + 24);
    player.maxHealth = readI32(packet, offset + 28);
    player.ammo = readI32(packet, offset + 32);
    player.maxAmmo = readI32(packet, offset + 36);
    const auto reloading = readU32(packet, offset + 40);
    if (reloading > 1) {
      throw std::invalid_argument("Player snapshot has invalid reload state");
    }
    player.reloading = reloading != 0;
    player.shotsFired = readU32(packet, offset + 44);
    player.shield = readI32(packet, offset + 48);
    player.maxShield = readI32(packet, offset + 52);
    const auto stance = readU32(packet, offset + 56);
    if (stance > 3) {
      throw std::invalid_argument("Player snapshot has invalid crouch state");
    }
    player.crouching = (stance & 1) != 0;
    player.knifeOut = (stance & 2) != 0;
    player.damageDealt = readU32(packet, offset + 60);
    offset += 64;
  }
  for (auto& grenade : snapshot.grenades) {
    const auto active = readU32(packet, offset);
    if (active > 1) {
      throw std::invalid_argument("Grenade snapshot has invalid active state");
    }
    grenade.active = active != 0;
    grenade.position = {readFloat(packet, offset + 4), readFloat(packet, offset + 8),
                        readFloat(packet, offset + 12)};
    offset += 16;
  }

  validateSnapshot(snapshot);
  return snapshot;
}

std::array<std::uint8_t, NetworkProtocol::kJoinPacketSize>
NetworkProtocol::encodeJoin(const TeamProfile& profile) {
  profile.validate();
  std::array<std::uint8_t, kJoinPacketSize> packet{};
  writeHeader(packet, 4);
  packet[8] = profile.team;
  std::copy(profile.tag.begin(), profile.tag.end(), packet.begin() + 9);
  return packet;
}

static std::string readTag(std::span<const std::uint8_t> bytes) {
  auto end = std::find(bytes.begin(), bytes.end(), 0);
  if (std::any_of(end, bytes.end(), [](auto c) { return c != 0; }))
    throw std::invalid_argument("Invalid tag padding");
  return {bytes.begin(), end};
}

TeamProfile NetworkProtocol::decodeJoin(std::span<const std::uint8_t> packet) {
  validateHeader(packet, kJoinPacketSize, 4);
  TeamProfile profile{packet[8], readTag(packet.subspan(9))};
  profile.validate();
  return profile;
}

std::array<std::uint8_t, NetworkProtocol::kTeamSnapshotPacketSize>
NetworkProtocol::encodeTeamSnapshot(const TeamSnapshot& snapshot) {
  validateTeamSnapshot(snapshot);
  std::array<std::uint8_t, kTeamSnapshotPacketSize> packet{};
  writeHeader(packet, kTeamSnapshotType);
  packet[8] = snapshot.localSlot;
  packet[9] = snapshot.scores[0];
  packet[10] = snapshot.scores[1];
  for (std::size_t i = 0; i < TeamLobby::kSlotCount; ++i) {
    std::copy(snapshot.tags[i].begin(), snapshot.tags[i].end(),
              packet.begin() + 12 + 5 * TeamLobby::kSlotCount + i * TeamProfile::kTagLength);
    packet[kTeamSlices - TeamLobby::kSlotCount + i] = snapshot.lastAttacker[i];
    packet[12 + i] = static_cast<std::uint8_t>(snapshot.controllers[i]);
    writeFloat(packet, 12 + TeamLobby::kSlotCount + i * 4, snapshot.respawnRemaining[i]);
  }
  for (std::size_t pair = 0; pair < TeamLobby::kTeamSize; ++pair) {
    GameSnapshot slice;
    slice.phase = snapshot.phase;
    for (std::size_t j = 0; j < 2; ++j) {
      slice.players[j] = snapshot.players[pair * 2 + j];
      slice.grenades[j] = snapshot.grenades[pair * 2 + j];
    }
    const auto encoded = encodeGameSnapshot(slice);
    std::copy(encoded.begin(), encoded.end(), packet.begin() + kTeamSlices + pair * encoded.size());
  }
  return packet;
}

TeamSnapshot NetworkProtocol::decodeTeamSnapshot(std::span<const std::uint8_t> packet) {
  validateHeader(packet, kTeamSnapshotPacketSize, kTeamSnapshotType);
  if (packet[11] != 0) {
    throw std::invalid_argument("Invalid team snapshot reserved bytes");
  }
  TeamSnapshot snapshot;
  snapshot.localSlot = packet[8];
  snapshot.scores = {packet[9], packet[10]};
  for (std::size_t i = 0; i < TeamLobby::kSlotCount; ++i) {
    snapshot.lastAttacker[i] = packet[kTeamSlices - TeamLobby::kSlotCount + i];
    snapshot.tags[i] = readTag(packet.subspan(12 + 5 * TeamLobby::kSlotCount + i * TeamProfile::kTagLength, TeamProfile::kTagLength));
    snapshot.controllers[i] = static_cast<SlotController>(packet[12 + i]);
    snapshot.respawnRemaining[i] = readFloat(packet, 12 + TeamLobby::kSlotCount + i * 4);
  }
  for (std::size_t pair = 0; pair < TeamLobby::kTeamSize; ++pair) {
    const auto slice = decodeGameSnapshot(
        packet.subspan(kTeamSlices + pair * kGameSnapshotPacketSize, kGameSnapshotPacketSize));
    if (pair == 0) snapshot.phase = slice.phase;
    if (slice.phase != snapshot.phase) {
      throw std::invalid_argument("Inconsistent team snapshot phase");
    }
    for (std::size_t j = 0; j < 2; ++j) {
      snapshot.players[pair * 2 + j] = slice.players[j];
      snapshot.grenades[pair * 2 + j] = slice.grenades[j];
    }
  }
  validateTeamSnapshot(snapshot);
  return snapshot;
}

}  // namespace fireteam
