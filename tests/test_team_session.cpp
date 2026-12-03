#include <doctest/doctest.h>

#include <chrono>
#include <stdexcept>
#include <thread>

#include "fireteam/TeamSession.hpp"

using fireteam::MatchPhase;
using fireteam::PlayerInput;
using fireteam::SlotController;
using fireteam::NetworkManager;
using fireteam::NetworkEventType;
using fireteam::TeamPeerError;
using fireteam::TeamSession;

namespace {

template <typename Predicate>
bool pump(TeamSession& host, TeamSession& a, TeamSession& b, Predicate predicate) {
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
  while (std::chrono::steady_clock::now() < deadline) {
    host.step(0.01f);
    a.step(0.01f);
    b.step(0.01f);
    if (predicate()) return true;
    std::this_thread::sleep_for(std::chrono::milliseconds(1));
  }
  return false;
}

}  // namespace

TEST_CASE("Team session admits friends before and after the host starts") {
  TeamSession host;
  TeamSession first;
  TeamSession second;
  host.setVisibilityResolver([](std::size_t, std::size_t) { return false; });
  host.host(0);
  first.join("127.0.0.1", host.port());
  REQUIRE(pump(host, first, second, [&] { return first.connected(); }));
  CHECK(first.snapshot().localSlot == 1);
  CHECK(first.snapshot().phase == MatchPhase::Lobby);
  CHECK_THROWS_AS(first.startMatch(), std::logic_error);
  host.startMatch();
  REQUIRE(pump(host, first, second, [&] {
    return first.snapshot().phase == MatchPhase::InGame;
  }));
  CHECK(first.snapshot().controllers[2] == SlotController::Bot);

  host.applyDamage(10, 2, 30);
  second.join("127.0.0.1", host.port());
  REQUIRE(pump(host, first, second, [&] {
    return second.connected() && second.snapshot().localSlot == 2 &&
           second.snapshot().controllers[2] == SlotController::Human;
  }));
  CHECK(second.snapshot().players[2].shield == 100);
  CHECK_THROWS_AS(second.applyDamage(2, 10, 10), std::logic_error);
  PlayerInput input;
  input.moveZ = 1.0f;
  input.crouch = true;
  const auto before = host.snapshot().players[2].position;
  second.submitInput(input);
  REQUIRE(pump(host, first, second, [&] {
    return host.snapshot().players[2].position.z < before.z - 0.01f;
  }));
  CHECK(host.snapshot().players[2].position.z < before.z);
  REQUIRE(pump(host, first, second, [&] { return second.snapshot().players[2].crouching; }));
  second.submitInput(PlayerInput{.crouch = true, .jumpPressed = true});
  REQUIRE(pump(host, first, second, [&] {
    return second.snapshot().players[2].position.y > 0.1f &&
           first.snapshot().players[2].position.y > 0.1f;
  }));
  host.applyDamage(2, 10, 25);
  REQUIRE(pump(host, first, second, [&] { return second.snapshot().players[2].damageDealt == 25; }));
  second.stop();
  REQUIRE(pump(host, first, second, [&] {
    return host.snapshot().controllers[2] == SlotController::Bot &&
           first.snapshot().controllers[2] == SlotController::Bot;
  }));
  CHECK(host.snapshot().players[2].shield == 100);
  CHECK(first.connected());
}

TEST_CASE("Team session finishes and starts a fresh rematch") {
  TeamSession host;
  host.setVisibilityResolver([](std::size_t, std::size_t) { return false; });
  host.host(0);
  host.startMatch();
  for (int kill = 0; kill < fireteam::TeamMatch::kWinningScore; ++kill) {
    host.applyDamage(0, 10, 200);
    if (kill + 1 < fireteam::TeamMatch::kWinningScore) {
      for (int tick = 0; tick < 101; ++tick) host.step(0.1f);
    }

  }
  CHECK(host.snapshot().phase == MatchPhase::MatchOver);
  CHECK(host.snapshot().scores[0] == fireteam::TeamMatch::kWinningScore);
  host.restartMatch();
  CHECK(host.snapshot().phase == MatchPhase::InGame);
  CHECK(host.snapshot().scores[0] == 0);
  CHECK(host.snapshot().players[10].health == 100);
  CHECK(host.snapshot().players[10].shield == 100);
  CHECK_THROWS_AS(host.restartMatch(), std::logic_error);
}

TEST_CASE("A malformed team peer is removed without disconnecting the other player") {
  TeamSession host;
  TeamSession friendClient;
  TeamSession unused;
  host.setVisibilityResolver([](std::size_t, std::size_t) { return false; });
  host.host(0);
  friendClient.join("127.0.0.1", host.port());
  REQUIRE(pump(host, friendClient, unused, [&] { return friendClient.connected(); }));
  host.startMatch();
  auto badClient = NetworkManager::connectTo("127.0.0.1", host.port());
  bool badConnected = false;
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
  while (std::chrono::steady_clock::now() < deadline &&
         (!badConnected || host.snapshot().controllers[2] != SlotController::Human)) {
    host.step(0.01f);
    friendClient.step(0.01f);
    if (auto event = badClient.pollEvent(1);
        event && event->type == NetworkEventType::Connected) {
      badConnected = true;
      badClient.sendToServer(fireteam::NetworkProtocol::encodeJoin({1, "VISITOR"}));
      badClient.flush();
    }
  }
  REQUIRE(badConnected);
  REQUIRE(host.snapshot().controllers[2] == SlotController::Human);
  const std::array<std::uint8_t, 1> invalid{0xff};
  badClient.sendToServer(invalid);
  badClient.flush();
  bool rejected = false;
  const auto rejectionDeadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
  while (std::chrono::steady_clock::now() < rejectionDeadline && !rejected) {
    try {
      host.step(0.01f);
    } catch (const TeamPeerError&) {
      rejected = true;
    }
    friendClient.step(0.01f);
  }
  CHECK(rejected);
  CHECK(host.active());
  CHECK(friendClient.connected());
  CHECK(host.snapshot().controllers[1] == SlotController::Human);
  CHECK(host.snapshot().controllers[2] == SlotController::Bot);
}
