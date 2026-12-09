#include <doctest/doctest.h>

#include <array>
#include <cstdint>
#include <limits>
#include <stdexcept>

#include "fireteam/NetworkProtocol.hpp"

using fireteam::ClientInput;
using fireteam::GameSnapshot;
using fireteam::MatchPhase;
using fireteam::NetworkProtocol;
using fireteam::PlayerSnapshot;
using fireteam::SlotController;
using fireteam::TeamSnapshot;
using fireteam::Vector3;

TEST_CASE("Team snapshots round-trip twenty players, timers and assigned slot") {
  TeamSnapshot snapshot;
  snapshot.phase = MatchPhase::InGame;
  snapshot.localSlot = 1;
  snapshot.scores = {4, 3};
  for (std::size_t i = 0; i < snapshot.players.size(); ++i) {
    snapshot.controllers[i] = i < 2 ? SlotController::Human : SlotController::Bot;
    snapshot.players[i] = PlayerSnapshot{static_cast<std::uint32_t>(i + 1),
        Vector3{static_cast<float>(i), 0, 0}, 0, 0, 100, 100, 30, 30, false, 0, 100, 100};
  }
  snapshot.tags[1] = "BEACON";
  snapshot.players[4].health = 0;
  snapshot.players[1].crouching = true;
  snapshot.players[1].damageDealt = 125;
  snapshot.players[4].shield = 0;
  snapshot.respawnRemaining[4] = 3.5f;
  snapshot.grenades[2] = {true, Vector3{1, 2, 3}};
  const auto packet = NetworkProtocol::encodeTeamSnapshot(snapshot);
  const auto decoded = NetworkProtocol::decodeTeamSnapshot(packet);
  CHECK(decoded.localSlot == 1);
  CHECK(decoded.scores == snapshot.scores);
  CHECK(decoded.controllers == snapshot.controllers);
  CHECK(decoded.tags == snapshot.tags);
  CHECK(decoded.players[19].playerId == 20);
  CHECK(decoded.respawnRemaining[4] == doctest::Approx(3.5f));
  CHECK(decoded.players[5].playerId == 6);
  CHECK(decoded.players[1].crouching);
  CHECK(decoded.players[1].damageDealt == 125);
  CHECK(decoded.players[5].position == Vector3{5, 0, 0});
  CHECK(decoded.grenades[2].active);
  CHECK(decoded.grenades[2].position == Vector3{1, 2, 3});

  auto corrupt = packet;
  corrupt[8] = 4;
  CHECK_THROWS_AS(NetworkProtocol::decodeTeamSnapshot(corrupt), std::invalid_argument);
  corrupt = packet;
  corrupt[15] = 255;
  CHECK_THROWS_AS(NetworkProtocol::decodeTeamSnapshot(corrupt), std::invalid_argument);
  corrupt = packet;
  corrupt[9] = 75;
  CHECK_THROWS_AS(NetworkProtocol::decodeTeamSnapshot(corrupt), std::invalid_argument);
  corrupt = packet;
  corrupt[NetworkProtocol::kTeamSlices + NetworkProtocol::kGameSnapshotPacketSize + 8] =
      static_cast<std::uint8_t>(MatchPhase::Lobby);
  CHECK_THROWS_AS(NetworkProtocol::decodeTeamSnapshot(corrupt), std::invalid_argument);
  CHECK_THROWS_AS(NetworkProtocol::decodeTeamSnapshot(
      std::span<const std::uint8_t>{packet.data(), packet.size() - 1}),
      std::invalid_argument);
}

TEST_CASE("Team lobby snapshot contains no live players") {
  TeamSnapshot snapshot;
  snapshot.controllers[0] = SlotController::Human;
  const auto decoded = NetworkProtocol::decodeTeamSnapshot(
      NetworkProtocol::encodeTeamSnapshot(snapshot));
  CHECK(decoded.phase == MatchPhase::Lobby);
  snapshot.players[3].playerId = 4;
  CHECK_THROWS_AS(NetworkProtocol::encodeTeamSnapshot(snapshot), std::invalid_argument);
}

TEST_CASE("Client input encodes and decodes movement and aim") {
  const ClientInput input{
      .moveX = -0.5f,
      .moveZ = 0.5f,
      .yaw = 1.2f,
      .pitch = -0.4f,
      .firePressed = true,
      .reloadPressed = true,
      .grenadePressed = true,
      .crouch = true,
      .jumpPressed = true,
      .sprint = true,
      .switchPressed = true,
  };

  const auto packet = NetworkProtocol::encodeClientInput(input);
  const auto decoded = NetworkProtocol::decodeClientInput(packet);

  CHECK(packet.size() == NetworkProtocol::kClientInputPacketSize);
  CHECK(decoded.moveX == doctest::Approx(input.moveX));
  CHECK(decoded.moveZ == doctest::Approx(input.moveZ));
  CHECK(decoded.yaw == doctest::Approx(input.yaw));
  CHECK(decoded.pitch == doctest::Approx(input.pitch));
  CHECK(decoded.firePressed);
  CHECK(decoded.reloadPressed);
  CHECK(decoded.grenadePressed);
  CHECK(decoded.crouch);
  CHECK(decoded.jumpPressed);
  CHECK(decoded.sprint);
  CHECK(decoded.switchPressed);
}

TEST_CASE("Client input rejects invalid values on encode and decode") {
  ClientInput invalid;
  invalid.moveX = 1.01f;
  CHECK_THROWS_AS(NetworkProtocol::encodeClientInput(invalid),
                  std::invalid_argument);

  invalid = {};
  invalid.moveX = 1.0f;
  invalid.moveZ = 1.0f;
  CHECK_THROWS_AS(NetworkProtocol::encodeClientInput(invalid),
                  std::invalid_argument);

  invalid = {};
  invalid.pitch = std::numeric_limits<float>::quiet_NaN();
  CHECK_THROWS_AS(NetworkProtocol::encodeClientInput(invalid),
                  std::invalid_argument);

  auto packet = NetworkProtocol::encodeClientInput({});
  packet[24] = 2;
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(packet),
                  std::invalid_argument);
  packet = NetworkProtocol::encodeClientInput({});
  packet[25] = 2;
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(packet),
                  std::invalid_argument);
  packet = NetworkProtocol::encodeClientInput({});
  packet[26] = 2;
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(packet),
                  std::invalid_argument);
  packet = NetworkProtocol::encodeClientInput({});
  packet[27] = 16;
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(packet),
                  std::invalid_argument);

  packet = NetworkProtocol::encodeClientInput({});
  packet[16] = 0;
  packet[17] = 0;
  packet[18] = 0x80;
  packet[19] = 0x40;  // 4.0f, outside the permitted yaw range.
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(packet),
                  std::invalid_argument);
}

TEST_CASE("Protocol rejects bad signatures, versions, types, and lengths") {
  auto inputPacket = NetworkProtocol::encodeClientInput({});
  inputPacket[0] = 'X';
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(inputPacket),
                  std::invalid_argument);

  inputPacket = NetworkProtocol::encodeClientInput({});
  inputPacket[4] = 1;
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(inputPacket),
                  std::invalid_argument);

  const auto snapshotPacket = NetworkProtocol::encodeGameSnapshot({});
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(snapshotPacket),
                  std::invalid_argument);
  CHECK_THROWS_AS(NetworkProtocol::decodeClientInput(
                      std::span<const std::uint8_t>{inputPacket.data(), 7}),
                  std::invalid_argument);
}

TEST_CASE("Host game snapshot round-trips both players and match phase") {
  GameSnapshot snapshot{
      .phase = MatchPhase::InGame,
      .players = {{
          PlayerSnapshot{1, Vector3{-4.0f, 1.7f, 2.5f}, 0.2f, -0.1f, 75, 100, 19, 30, true, 11, 42, 100},
          PlayerSnapshot{2, Vector3{3.0f, 0.0f, -2.0f}, -1.1f, 0.3f, 0, 100, 30, 30, false, 0, 0, 100},
      }},
  };
  snapshot.grenades[1] = {true, Vector3{2.0f, 3.0f, 4.0f}};

  const auto packet = NetworkProtocol::encodeGameSnapshot(snapshot);
  const auto decoded = NetworkProtocol::decodeGameSnapshot(packet);

  CHECK(packet.size() == NetworkProtocol::kGameSnapshotPacketSize);
  CHECK(decoded.phase == MatchPhase::InGame);
  CHECK(decoded.players[0].playerId == 1);
  CHECK(decoded.players[0].position == Vector3{-4.0f, 1.7f, 2.5f});
  CHECK(decoded.players[0].yaw == doctest::Approx(0.2f));
  CHECK(decoded.players[0].pitch == doctest::Approx(-0.1f));
  CHECK(decoded.players[0].health == 75);
  CHECK(decoded.players[0].ammo == 19);
  CHECK(decoded.players[0].maxAmmo == 30);
  CHECK(decoded.players[0].reloading);
  CHECK(decoded.players[0].shotsFired == 11);
  CHECK(decoded.players[0].shield == 42);
  CHECK(decoded.players[0].maxShield == 100);
  CHECK(decoded.players[1].playerId == 2);
  CHECK(decoded.players[1].health == 0);
  CHECK(decoded.players[1].maxHealth == 100);
  CHECK(decoded.grenades[1].active);
  CHECK(decoded.grenades[1].position == Vector3{2.0f, 3.0f, 4.0f});
}

TEST_CASE("Snapshot supports an empty player slot") {
  GameSnapshot snapshot;
  snapshot.players[0] =
      PlayerSnapshot{1, Vector3{1.0f, 0.0f, 2.0f}, 0.0f, 0.0f, 100, 100, 30, 30, false, 0, 100, 100};

  const auto decoded =
      NetworkProtocol::decodeGameSnapshot(
          NetworkProtocol::encodeGameSnapshot(snapshot));
  CHECK(decoded.players[0].playerId == 1);
  CHECK(decoded.players[1].playerId == 0);
  CHECK(decoded.players[1].health == 0);
}

TEST_CASE("Game snapshots reject invalid player state") {
  GameSnapshot snapshot;
  snapshot.players[0] =
      PlayerSnapshot{1, Vector3{}, 0.0f, 0.0f, 101, 100, 30, 30, false, 0, 100, 100};
  CHECK_THROWS_AS(NetworkProtocol::encodeGameSnapshot(snapshot),
                  std::invalid_argument);

  snapshot.players[0] =
      PlayerSnapshot{1, Vector3{}, 0.0f, 0.0f, 100, 100, 30, 30, false, 0, 100, 100};
  snapshot.players[1] =
      PlayerSnapshot{1, Vector3{}, 0.0f, 0.0f, 100, 100, 30, 30, false, 0, 100, 100};
  CHECK_THROWS_AS(NetworkProtocol::encodeGameSnapshot(snapshot),
                  std::invalid_argument);

  snapshot.players[1] =
      PlayerSnapshot{2, Vector3{std::numeric_limits<float>::infinity(), 0, 0},
                     0.0f, 0.0f, 100, 100, 30, 30, false, 0, 100, 100};
  CHECK_THROWS_AS(NetworkProtocol::encodeGameSnapshot(snapshot),
                  std::invalid_argument);

  snapshot.players[1] = PlayerSnapshot{2, Vector3{}, 0.0f, 0.0f, 100, 100, 31, 30, false, 0, 100, 100};
  CHECK_THROWS_AS(NetworkProtocol::encodeGameSnapshot(snapshot),
                  std::invalid_argument);
}

TEST_CASE("Game snapshots reject invalid wire phase, count, and health") {
  auto packet = NetworkProtocol::encodeGameSnapshot({});
  packet[8] = 99;
  CHECK_THROWS_AS(NetworkProtocol::decodeGameSnapshot(packet),
                  std::invalid_argument);

  packet = NetworkProtocol::encodeGameSnapshot({});
  packet[9] = 3;
  CHECK_THROWS_AS(NetworkProtocol::decodeGameSnapshot(packet),
                  std::invalid_argument);

  packet = NetworkProtocol::encodeGameSnapshot({});
  packet[12] = 1;  // First player ID is non-zero, but its health is invalid.
  CHECK_THROWS_AS(NetworkProtocol::decodeGameSnapshot(packet),
                  std::invalid_argument);

  packet = NetworkProtocol::encodeGameSnapshot({});
  packet[12] = 1;
  packet[16] = 0;
  packet[17] = 0;
  packet[18] = 0x80;
  packet[19] = 0x7F;  // Infinite X coordinate.
  CHECK_THROWS_AS(NetworkProtocol::decodeGameSnapshot(packet),
                  std::invalid_argument);

  GameSnapshot snapshot;
  snapshot.players[0] = PlayerSnapshot{1, Vector3{}, 0, 0, 100, 100, 30, 30, false, 0, 100, 100};
  packet = NetworkProtocol::encodeGameSnapshot(snapshot);
  packet[52] = 2;  // Reload flag is not boolean.
  CHECK_THROWS_AS(NetworkProtocol::decodeGameSnapshot(packet),
                  std::invalid_argument);
  packet = NetworkProtocol::encodeGameSnapshot(snapshot);
  packet[68] = 4;  // Stance only uses bits 1 (crouch) and 2 (knife).
  CHECK_THROWS_AS(NetworkProtocol::decodeGameSnapshot(packet),
                  std::invalid_argument);
}

TEST_CASE("Client input sends the weapon switch on its own") {
  ClientInput input;
  input.switchPressed = true;
  const auto decoded =
      NetworkProtocol::decodeClientInput(NetworkProtocol::encodeClientInput(input));
  CHECK(decoded.switchPressed);
  CHECK_FALSE(decoded.crouch);
  CHECK_FALSE(decoded.jumpPressed);
  CHECK_FALSE(decoded.sprint);
  CHECK(NetworkProtocol::kClientInputPacketSize == 28);  // size didn't change
}

TEST_CASE("Team snapshots carry which players have the knife out") {
  TeamSnapshot snapshot;
  snapshot.phase = MatchPhase::InGame;
  snapshot.localSlot = 1;
  for (std::size_t i = 0; i < snapshot.players.size(); ++i) {
    snapshot.controllers[i] = i < 2 ? SlotController::Human : SlotController::Bot;
    snapshot.players[i] = PlayerSnapshot{static_cast<std::uint32_t>(i + 1),
        Vector3{static_cast<float>(i), 0, 0}, 0, 0, 100, 100, 30, 30, false, 0, 100, 100};
  }
  snapshot.players[2].knifeOut = true;
  snapshot.players[3].knifeOut = true;
  snapshot.players[3].crouching = true;

  const auto decoded =
      NetworkProtocol::decodeTeamSnapshot(NetworkProtocol::encodeTeamSnapshot(snapshot));
  CHECK(decoded.players[2].knifeOut);
  CHECK_FALSE(decoded.players[2].crouching);
  CHECK(decoded.players[3].knifeOut);
  CHECK(decoded.players[3].crouching);
  CHECK_FALSE(decoded.players[4].knifeOut);
}
