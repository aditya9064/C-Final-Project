#include <doctest/doctest.h>

#include <stdexcept>
#include <limits>

#include "fireteam/TeamMatch.hpp"

using fireteam::MatchPhase;
using fireteam::SlotController;
using fireteam::TeamMatch;
using fireteam::PlayerInput;
using fireteam::Vector3;
using fireteam::Bot;

TEST_CASE("Bots strafe while engaging and reverse when stuck") {
  Bot bot;
  const Vector3 position{18, 0, 0};
  const Vector3 target{-18, 0, 0};
  auto input = bot.think(position, target, true, 0.1f);
  CHECK(input.moveX > 0.0f);
  CHECK(input.moveZ > 0.0f);
  for (int i = 0; i < 7; ++i) {
    input = bot.think(position, target, true, 0.1f);
  }
  CHECK(input.moveX < 0.0f);
  CHECK(fireteam::isValidPlayerInput(input));
}

TEST_CASE("Teammates independently strafe and hold when facing the same opponent") {
  Bot left{{}, 7, 2};
  Bot right{{}, 7, 3};
  int opposite = 0;
  int heldAlone = 0;
  for (int tick = 0; tick < 300; ++tick) {
    const Vector3 position{0.02f * tick, 0, 0};
    const Vector3 target{position.x, 0, -12};
    const auto a = left.think(position, target, true, 0.05f);
    const auto b = right.think(position, target, true, 0.05f);
    opposite += a.moveX * b.moveX < 0;
    heldAlone += (a.moveX == 0) != (b.moveX == 0);
  }
  CHECK(opposite > 20);
  CHECK(heldAlone > 20);
}

TEST_CASE("Bots throw grenades only at suitable visible targets with a cooldown") {
  Bot bot;
  int grenades = 0;
  for (int i = 0; i < 80; ++i) {
    grenades += bot.think({0, 0, 0}, {0, 0, -15}, true, 0.1f).grenadePressed;
  }
  CHECK(grenades == 1);
  for (int i = 0; i < 200; ++i) {
    CHECK_FALSE(bot.think({0, 0, 0}, {0, 0, -5}, true, 0.1f).grenadePressed);
    CHECK_FALSE(bot.think({0, 0, 0}, {0, 0, -15}, false, 0.1f).grenadePressed);
  }
  CHECK(bot.think({0, 0, 0}, {0, 0, -15}, true, 1.5f).grenadePressed);
}

TEST_CASE("Crouching slows movement and respects authoritative standing clearance") {
  TeamMatch match{10};
  match.start(10);
  bool clear = false;
  match.setStandResolver([&](std::size_t slot, Vector3) {
    CHECK(slot == 0);
    return clear;
  });
  PlayerInput input{.moveZ = 1.0f, .crouch = true};
  match.submitHumanInput(10, input);
  match.step(0.1f);
  CHECK(match.player(0)->crouching());
  CHECK(match.player(0)->position().z == doctest::Approx(-1.8f));
  input.crouch = false;
  match.submitHumanInput(10, input);
  match.step(0.1f);
  CHECK(match.player(0)->crouching());
  clear = true;
  match.step(0.1f);
  CHECK_FALSE(match.player(0)->crouching());
  CHECK(match.player(0)->position().z == doctest::Approx(-2.6f));
}

TEST_CASE("Team damage credit counts actual enemy damage and follows ownership") {
  TeamMatch match{10};
  match.start(10);
  match.applyDamage(1, 2, 100);
  CHECK(match.damageDealt(1) == 0);
  match.applyDamage(1, 10, 125);
  match.applyDamage(0, 10, 500);
  CHECK(match.damageDealt(1) == 125);
  CHECK(match.damageDealt(0) == 75);
  std::array<int, fireteam::TeamLobby::kSlotCount> damage{};
  damage[10] = 100;
  damage[11] = 30;
  damage[12] = 50;
  match.applyBlast(1, damage);
  CHECK(match.damageDealt(1) == 205);
  match.step(10.0f);
  CHECK(match.damageDealt(1) == 205);
  CHECK(match.join(11) == 1);
  CHECK(match.damageDealt(1) == 0);
}

TEST_CASE("Team match starts with ten players on each team") {
  TeamMatch match{10};
  CHECK(match.join(11) == 1);
  match.start(10);
  for (std::size_t i = 0; i < fireteam::TeamLobby::kSlotCount; ++i) {
    REQUIRE(match.player(i) != nullptr);
    CHECK(match.player(i)->health() == 100);
    CHECK(match.player(i)->shield() == 100);
  }
  CHECK(match.lobby().slots()[2].controller == SlotController::Bot);
  CHECK(match.lobby().slots()[3].controller == SlotController::Bot);
}

TEST_CASE("Team damage ignores allies and respawns with full health and shield") {
  TeamMatch match{10};
  match.start(10);
  match.applyDamage(0, 1, 200);
  CHECK(match.player(1)->health() == 100);
  CHECK(match.player(1)->shield() == 100);
  match.applyDamage(0, 10, 125);
  CHECK(match.player(10)->shield() == 0);
  CHECK(match.player(10)->health() == 75);
  match.applyDamage(0, 10, 75);
  CHECK(match.score(0) == 1);
  CHECK(match.respawnRemaining(10) == doctest::Approx(4.0f));
  match.applyDamage(0, 10, 200);
  CHECK(match.score(0) == 1);
  match.step(3.9f);
  CHECK_FALSE(match.player(10)->isAlive());
  match.step(0.11f);
  CHECK(match.player(10)->health() == 100);
  CHECK(match.player(10)->shield() == 100);
}

TEST_CASE("Late joining deploys a fresh player at a safe team spawn") {
  TeamMatch match{10};
  match.start(10);
  const Vector3 screened{-45, 0, -19};
  match.setArenaQueries({}, [screened](std::size_t, Vector3 point) {
    return point == screened ? 1000.0f : 0.0f;
  });
  match.applyDamage(10, 1, 30);
  CHECK(match.lastAttacker(1) == 11);
  CHECK(match.join(11) == 1);
  CHECK(match.player(1)->position() == screened);
  CHECK(match.player(1)->health() == 100);
  CHECK(match.player(1)->weapon().ammo() == 30);
  CHECK(match.lastAttacker(1) == 0);
  CHECK(match.player(1)->shield() == 100);
  match.leave(11);
  CHECK(match.lobby().slots()[1].controller == SlotController::Bot);
  CHECK(match.player(1)->shield() == 100);
}

TEST_CASE("A browser reserves a seat while its arena loads and deploys once") {
  TeamMatch match{10};
  const auto seat = match.join(11, {}, true);
  match.start(10);
  match.step(TeamMatch::kRespawnSeconds + 1.0f);
  CHECK_FALSE(match.player(seat)->isAlive());
  CHECK(match.score(1) == 0);
  match.finishLoading(seat);
  CHECK(match.player(seat)->isAlive());
  CHECK(match.player(seat)->shield() == 100);
  match.applyDamage(10, seat, 40);
  match.finishLoading(seat);
  CHECK(match.player(seat)->shield() == 60);
}

TEST_CASE("Team match ends on the winning elimination") {
  TeamMatch match{10};
  const auto visitorSlot = match.join(11, {2, "ORBIT"});
  match.start(10);
  for (int i = 0; i < TeamMatch::kWinningScore; ++i) {
    match.applyDamage(0, 10, 200);
    if (i + 1 < TeamMatch::kWinningScore) {
      match.step(10.0f);
    }
  }
  CHECK(match.score(0) == TeamMatch::kWinningScore);
  CHECK(match.winner() == 0);
  CHECK(match.lobby().phase() == MatchPhase::MatchOver);
  match.step(10.0f);
  CHECK_FALSE(match.player(10)->isAlive());
  CHECK_THROWS_AS(match.applyDamage(0, 10, 1), std::logic_error);
  CHECK_THROWS_AS(match.restart(11), std::invalid_argument);
  CHECK(match.lobby().phase() == MatchPhase::MatchOver);
  match.restart(10);
  CHECK(match.score(0) == 0);
  CHECK(match.lobby().slots()[visitorSlot].tag == "ORBIT");
  CHECK(match.lobby().slots()[visitorSlot].peerId == 11);
  CHECK(match.player(visitorSlot)->health() == 100);
}

TEST_CASE("Team controls follow assigned ownership and expire") {
  TeamMatch match{10};
  PlayerInput move;
  move.moveZ = 1.0f;
  CHECK_THROWS_AS(match.submitHumanInput(10, move), std::logic_error);
  match.start(10);
  CHECK_THROWS_AS(match.submitHumanInput(11, move), std::invalid_argument);
  CHECK_THROWS_AS(match.submitBotInput(0, move), std::invalid_argument);
  match.submitBotInput(1, move);
  match.step(0.1f);
  const auto botPosition = match.player(1)->position();
  CHECK(botPosition.z == doctest::Approx(-0.5f));
  CHECK(match.join(11) == 1);
  const auto fresh = match.player(1)->position();
  CHECK_FALSE(fresh == botPosition);
  match.step(0.1f);
  CHECK(match.player(1)->position() == fresh);
  CHECK_THROWS_AS(match.submitBotInput(1, move), std::invalid_argument);
  match.submitHumanInput(11, move);
  match.step(0.1f);
  CHECK(match.player(1)->position().z == doctest::Approx(fresh.z - 0.5f));
  match.leave(11);
  match.step(0.1f);
  CHECK(match.player(1)->position().z == doctest::Approx(fresh.z - 0.5f));
  CHECK_THROWS_AS(match.submitHumanInput(11, move), std::invalid_argument);
  match.submitBotInput(1, move);
  match.step(0.3f);
  CHECK(match.player(1)->position().z == doctest::Approx(fresh.z - 0.5f));
}

TEST_CASE("Team controls validate input and resolve movement and firing") {
  TeamMatch match{10};
  match.start(10);
  PlayerInput input;
  input.moveX = std::numeric_limits<float>::quiet_NaN();
  CHECK_THROWS_AS(match.submitHumanInput(10, input), std::invalid_argument);
  const auto original = match.player(0)->position();
  match.setCollisionResolver([](std::size_t, Vector3) {
    return Vector3{std::numeric_limits<float>::infinity(), 0, 0};
  });
  input = {};
  input.moveZ = 1.0f;
  match.submitHumanInput(10, input);
  CHECK_THROWS_AS(match.step(0.1f), std::invalid_argument);
  CHECK(match.player(0)->position() == original);

  int shots = 0;
  int grenades = 0;
  match.setCollisionResolver([&](std::size_t, Vector3) { return original; });
  match.setFireHandler([&](std::size_t slot, float yaw, float, int damage, float) {
    CHECK(slot == 0);
    CHECK(yaw == doctest::Approx(0.5f));
    CHECK(damage > 0);
    ++shots;
  });
  match.setGrenadeHandler([&](std::size_t slot, float yaw, float) {
    CHECK(slot == 0);
    CHECK(yaw == doctest::Approx(0.5f));
    ++grenades;
  });
  input.firePressed = true;
  input.grenadePressed = true;
  input.yaw = 0.5f;
  match.submitHumanInput(10, input);
  input.firePressed = false;
  input.grenadePressed = false;
  input.yaw = 0.0f;
  match.submitHumanInput(10, input);
  match.step(0.1f);
  CHECK(match.player(0)->position() == original);
  CHECK(shots == 1);
  CHECK(grenades == 1);
  match.step(0.1f);
  CHECK(shots == 1);
  CHECK(grenades == 1);
}

TEST_CASE("Dead players do not carry inputs through respawn") {
  TeamMatch match{10};
  match.start(10);
  PlayerInput input;
  input.moveZ = 1.0f;
  input.firePressed = true;
  match.submitHumanInput(10, input);
  match.applyDamage(10, 0, 200);
  match.submitHumanInput(10, input);
  match.step(10.0f);
  const auto spawnPosition = match.player(0)->position();
  match.step(0.1f);
  CHECK(match.player(0)->position() == spawnPosition);
  CHECK(match.player(0)->weapon().shotsFired() == 0);
}

TEST_CASE("Team bots independently patrol and engage only opponents") {
  TeamMatch match{10};
  match.start(10);
  const auto alliedStart = match.player(1)->position();
  const auto enemyStart = match.player(10)->position();
  auto unseen = [](std::size_t bot, std::size_t target) {
    CHECK((bot < fireteam::TeamLobby::kTeamSize) != (target < fireteam::TeamLobby::kTeamSize));
    return false;
  };
  for (int i = 0; i < 10; ++i) {
    match.updateBots(0.1f, unseen);
    match.step(0.1f);
  }

  CHECK(match.player(1)->position().x > alliedStart.x);
  CHECK(match.player(10)->position().x < enemyStart.x);
  CHECK(match.player(1)->weapon().shotsFired() == 0);
  CHECK(match.player(10)->weapon().shotsFired() == 0);

  // Bring both teams into visible rifle range after the patrol assertions.
  match.setCollisionResolver([](std::size_t slot, Vector3) {
    return Vector3{slot < fireteam::TeamLobby::kTeamSize ? -12.0f : 12.0f, 0, static_cast<float>(slot % 3)};
  });
  match.step(0.01f);
  auto seen = [](std::size_t bot, std::size_t target) {
    CHECK((bot < fireteam::TeamLobby::kTeamSize) != (target < fireteam::TeamLobby::kTeamSize));
    return true;
  };
  for (int i = 0; i < 11; ++i) {
    match.updateBots(0.1f, seen);
    match.step(0.1f);
  }
  for (std::size_t i = 1; i < fireteam::TeamLobby::kSlotCount; ++i) {
    CHECK(match.player(i)->weapon().shotsFired() == 1);
  }
  CHECK(match.player(0)->weapon().shotsFired() == 0);
  CHECK_THROWS_AS(match.updateBots(0.1f, {}), std::invalid_argument);
}

TEST_CASE("Allied and opposing bots request rifles and grenades in range") {
  TeamMatch match{10};
  match.start(10);
  match.setCollisionResolver([](std::size_t slot, Vector3) {
    return Vector3{slot < fireteam::TeamLobby::kTeamSize ? 0.0f : 15.0f, 0, static_cast<float>(slot % 3)};
  });
  int shots[2]{};
  int grenades[2]{};
  match.setFireHandler([&](std::size_t slot, float, float, int, float) {
    ++shots[slot / fireteam::TeamLobby::kTeamSize];
  });
  match.setGrenadeHandler([&](std::size_t slot, float, float) {
    ++grenades[slot / fireteam::TeamLobby::kTeamSize];
  });
  for (int i = 0; i < 170; ++i) {
    match.updateBots(0.1f, [](std::size_t, std::size_t) { return true; });
    match.step(0.1f);
  }
  CHECK(shots[0] > 0);
  CHECK(shots[1] > 0);
  CHECK(grenades[0] > 0);
  CHECK(grenades[1] > 0);
}

TEST_CASE("Team blast affects opponents even if its thrower has died") {
  TeamMatch match{10};
  match.start(10);
  match.applyDamage(10, 0, 200);
  std::array<int, fireteam::TeamLobby::kSlotCount> damage{};
  damage[0] = damage[1] = damage[2] = damage[10] = 200;
  damage[11] = 100;
  match.applyBlast(0, damage);
  CHECK(match.score(0) == 1);
  CHECK(match.player(1)->health() == 100);
  CHECK(match.player(1)->shield() == 100);
  CHECK_FALSE(match.player(10)->isAlive());
  CHECK(match.player(11)->shield() == 0);
  CHECK(match.player(11)->health() == 100);
  CHECK_THROWS_AS(match.applyBlast(0, {0, 0, 0, -1, 0, 0}), std::invalid_argument);
}

TEST_CASE("A player can switch to the knife and attack with knife damage and reach") {
  TeamMatch match{10};
  match.start(10);
  const auto spot = match.player(0)->position();
  match.setCollisionResolver([&](std::size_t, Vector3) { return spot; });
  int lastDamage = 0;
  float lastRange = 0.0f;
  int attacks = 0;
  match.setFireHandler([&](std::size_t slot, float, float, int damage, float range) {
    CHECK(slot == 0);
    lastDamage = damage;
    lastRange = range;
    ++attacks;
  });

  PlayerInput input;
  input.switchPressed = true;
  match.submitHumanInput(10, input);
  match.step(0.1f);
  CHECK(match.player(0)->knifeOut());

  // Still pulling the knife out: the attack is ignored.
  input = {};
  input.firePressed = true;
  match.submitHumanInput(10, input);
  match.step(0.1f);
  CHECK(attacks == 0);

  match.step(0.3f);
  match.submitHumanInput(10, input);
  match.step(0.1f);
  CHECK(attacks == 1);
  CHECK(lastDamage == 55);
  CHECK(lastRange == doctest::Approx(2.5f));
}

TEST_CASE("A player who dies holding the knife respawns with the rifle") {
  TeamMatch match{10};
  match.start(10);
  PlayerInput input;
  input.switchPressed = true;
  match.submitHumanInput(10, input);
  match.step(0.1f);
  REQUIRE(match.player(0)->knifeOut());

  match.applyDamage(10, 0, 200);
  REQUIRE_FALSE(match.player(0)->isAlive());
  match.step(TeamMatch::kRespawnSeconds + 0.1f);
  REQUIRE(match.player(0)->isAlive());
  CHECK_FALSE(match.player(0)->knifeOut());
}

TEST_CASE("Bots always fight with the rifle") {
  TeamMatch match{10};
  match.start(10);
  for (int tick = 0; tick < 200; ++tick) {
    match.updateBots(0.05f, [](std::size_t, std::size_t) { return true; });
    match.step(0.05f);
  }
  for (std::size_t slot = 1; slot < fireteam::TeamLobby::kSlotCount; ++slot) {
    CHECK_FALSE(match.player(slot)->knifeOut());
  }
}
