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
  match.applyDamage(1, 3, 125);
  match.applyDamage(0, 3, 500);
  CHECK(match.damageDealt(1) == 125);
  CHECK(match.damageDealt(0) == 75);
  match.applyBlast(1, {0, 0, 0, 100, 30, 50});
  CHECK(match.damageDealt(1) == 205);
  match.step(10.0f);
  CHECK(match.damageDealt(1) == 205);
  CHECK(match.join(11) == 1);
  CHECK(match.damageDealt(1) == 0);
}

TEST_CASE("Team match starts with three players on each team") {
  TeamMatch match{10};
  CHECK(match.join(11) == 1);
  match.start(10);
  for (std::size_t i = 0; i < 6; ++i) {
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
  match.applyDamage(0, 3, 125);
  CHECK(match.player(3)->shield() == 0);
  CHECK(match.player(3)->health() == 75);
  match.applyDamage(0, 3, 75);
  CHECK(match.score(0) == 1);
  CHECK(match.respawnRemaining(3) == doctest::Approx(4.0f));
  match.applyDamage(0, 3, 200);
  CHECK(match.score(0) == 1);
  match.step(3.9f);
  CHECK_FALSE(match.player(3)->isAlive());
  match.step(0.11f);
  CHECK(match.player(3)->health() == 100);
  CHECK(match.player(3)->shield() == 100);
}

TEST_CASE("Late joining replaces a bot without resetting the player") {
  TeamMatch match{10};
  match.start(10);
  match.applyDamage(3, 1, 30);
  CHECK(match.join(11) == 1);
  CHECK(match.player(1)->shield() == 70);
  match.leave(11);
  CHECK(match.lobby().slots()[1].controller == SlotController::Bot);
  CHECK(match.player(1)->shield() == 70);
}

TEST_CASE("Team match ends on the thirtieth elimination") {
  TeamMatch match{10};
  match.start(10);
  for (int i = 0; i < TeamMatch::kWinningScore; ++i) {
    match.applyDamage(0, 3, 200);
    if (i + 1 < TeamMatch::kWinningScore) {
      match.step(10.0f);
    }
  }
  CHECK(match.score(0) == 30);
  CHECK(match.winner() == 0);
  CHECK(match.lobby().phase() == MatchPhase::MatchOver);
  match.step(10.0f);
  CHECK_FALSE(match.player(3)->isAlive());
  CHECK_THROWS_AS(match.applyDamage(0, 3, 1), std::logic_error);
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
  match.step(0.1f);
  CHECK(match.player(1)->position() == botPosition);
  CHECK_THROWS_AS(match.submitBotInput(1, move), std::invalid_argument);
  match.submitHumanInput(11, move);
  match.step(0.1f);
  CHECK(match.player(1)->position().z == doctest::Approx(-1.0f));
  match.leave(11);
  match.step(0.1f);
  CHECK(match.player(1)->position().z == doctest::Approx(-1.0f));
  CHECK_THROWS_AS(match.submitHumanInput(11, move), std::invalid_argument);
  match.submitBotInput(1, move);
  match.step(0.3f);
  CHECK(match.player(1)->position().z == doctest::Approx(-1.0f));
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
  match.applyDamage(3, 0, 200);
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
  const auto enemyStart = match.player(3)->position();
  auto unseen = [](std::size_t bot, std::size_t target) {
    CHECK((bot < 3) != (target < 3));
    return false;
  };
  for (int i = 0; i < 10; ++i) {
    match.updateBots(0.1f, unseen);
    match.step(0.1f);
  }

  CHECK(match.player(1)->position().x > alliedStart.x);
  CHECK(match.player(3)->position().x < enemyStart.x);
  CHECK(match.player(1)->weapon().shotsFired() == 0);
  CHECK(match.player(3)->weapon().shotsFired() == 0);

  // Bring both teams into visible rifle range after the patrol assertions.
  match.setCollisionResolver([](std::size_t slot, Vector3) {
    return Vector3{slot < 3 ? -12.0f : 12.0f, 0, static_cast<float>(slot % 3)};
  });
  match.step(0.01f);
  auto seen = [](std::size_t bot, std::size_t target) {
    CHECK((bot < 3) != (target < 3));
    return true;
  };
  for (int i = 0; i < 9; ++i) {
    match.updateBots(0.1f, seen);
    match.step(0.1f);
  }
  for (std::size_t i = 1; i < 6; ++i) {
    CHECK(match.player(i)->weapon().shotsFired() == 1);
  }
  CHECK(match.player(0)->weapon().shotsFired() == 0);
  CHECK_THROWS_AS(match.updateBots(0.1f, {}), std::invalid_argument);
}

TEST_CASE("Allied and opposing bots request rifles and grenades in range") {
  TeamMatch match{10};
  match.start(10);
  match.setCollisionResolver([](std::size_t slot, Vector3) {
    return Vector3{slot < 3 ? 0.0f : 15.0f, 0, static_cast<float>(slot % 3)};
  });
  int shots[2]{};
  int grenades[2]{};
  match.setFireHandler([&](std::size_t slot, float, float, int, float) {
    ++shots[slot / 3];
  });
  match.setGrenadeHandler([&](std::size_t slot, float, float) {
    ++grenades[slot / 3];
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
  match.applyDamage(3, 0, 200);
  match.applyBlast(0, {200, 200, 200, 200, 100, 0});
  CHECK(match.score(0) == 1);
  CHECK(match.player(1)->health() == 100);
  CHECK(match.player(1)->shield() == 100);
  CHECK_FALSE(match.player(3)->isAlive());
  CHECK(match.player(4)->shield() == 0);
  CHECK(match.player(4)->health() == 100);
  CHECK_THROWS_AS(match.applyBlast(0, {0, 0, 0, -1, 0, 0}), std::invalid_argument);
}
