#include <doctest/doctest.h>

#include <stdexcept>

#include "fireteam/TeamLobby.hpp"

using fireteam::MatchPhase;
using fireteam::SlotController;
using fireteam::TeamLobby;

TEST_CASE("A host may start early and empty slots become bots") {
  TeamLobby lobby{7};
  CHECK(lobby.phase() == MatchPhase::Lobby);
  CHECK(lobby.slots()[0].peerId == 7);
  CHECK(lobby.join(8) == 1);
  CHECK_THROWS_AS(lobby.start(8), std::invalid_argument);
  for (std::size_t i = 2; i < TeamLobby::kSlotCount; ++i) {
    CHECK(lobby.slots()[i].controller == SlotController::Empty);
  }
  lobby.start(7);
  CHECK(lobby.phase() == MatchPhase::InGame);
  CHECK(lobby.slots()[1].controller == SlotController::Human);
  for (std::size_t i = 2; i < TeamLobby::kSlotCount; ++i) {
    CHECK(lobby.slots()[i].controller == SlotController::Bot);
  }
  CHECK_THROWS_AS(lobby.start(7), std::logic_error);
}

TEST_CASE("Late arrivals replace an ally bot and disconnects restore it") {
  TeamLobby lobby{7};
  lobby.start(7);
  CHECK(lobby.join(8) == 1);
  CHECK(lobby.join(9) == 2);
  for (std::size_t i = 3; i < TeamLobby::kTeamSize; ++i)
    CHECK(lobby.join(100 + i) == i);
  CHECK_THROWS_AS(lobby.join(10), std::runtime_error);
  CHECK(lobby.join(20, {0, "ORBIT"}) == TeamLobby::kTeamSize);
  CHECK(lobby.slots()[TeamLobby::kTeamSize].tag == "ORBIT");
  CHECK_THROWS_AS(lobby.join(8), std::invalid_argument);
  lobby.leave(8);
  CHECK(lobby.slots()[1].controller == SlotController::Bot);
  CHECK(lobby.slots()[1].peerId == 0);
  CHECK(lobby.join(10) == 1);
  CHECK(lobby.slots()[11].controller == SlotController::Bot);
  lobby.finish();
  CHECK_THROWS_AS(lobby.join(11), std::logic_error);
}

TEST_CASE("Invalid peers cannot occupy or remove lobby slots") {
  CHECK_THROWS_AS(TeamLobby{0}, std::invalid_argument);
  TeamLobby lobby{7};
  CHECK_THROWS_AS(lobby.join(0), std::invalid_argument);
  CHECK_THROWS_AS(lobby.leave(7), std::invalid_argument);
  CHECK_THROWS_AS(lobby.leave(8), std::invalid_argument);
  CHECK(lobby.join(8) == 1);
  lobby.leave(8);
  CHECK(lobby.slots()[1].controller == SlotController::Empty);
  CHECK_THROWS_AS(lobby.finish(), std::logic_error);
}
