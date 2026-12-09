#include <doctest/doctest.h>

#include <limits>
#include <stdexcept>

#include "fireteam/Player.hpp"

using fireteam::Player;
using fireteam::PlayerInput;
using fireteam::Vector3;

TEST_CASE("Player moves in player-relative directions at a frame-independent speed") {
  Player player{Vector3{}, 100};

  player.applyInput(PlayerInput{.moveZ = 1.0f}, 0.5f);
  CHECK(player.position() == Vector3{0.0f, 0.0f, -2.5f});

  player.applyInput(PlayerInput{.moveX = 1.0f}, 0.5f);
  CHECK(player.position() == Vector3{2.5f, 0.0f, -2.5f});
}

TEST_CASE("Player movement follows its yaw and keeps diagonal speed normalized") {
  Player player{Vector3{}, 100};

  player.applyInput(PlayerInput{.moveZ = 1.0f, .yaw = 1.57079632679f},
                    1.0f);
  CHECK(player.position().x == doctest::Approx(5.0f));
  CHECK(player.position().z == doctest::Approx(0.0f));

  player.applyInput(
      PlayerInput{.moveX = 0.70710678f, .moveZ = 0.70710678f}, 1.0f);
  CHECK(player.position().x == doctest::Approx(8.535534f));
  CHECK(player.position().z == doctest::Approx(-3.535534f));
}

TEST_CASE("Player updates aim and surfaces a fire request for combat") {
  Player player{Vector3{}, 100};
  const PlayerInput input{
      .yaw = -0.75f,
      .pitch = 0.25f,
      .firePressed = true,
  };

  CHECK(player.applyInput(input, 0.0f));
  CHECK(player.yaw() == doctest::Approx(-0.75f));
  CHECK(player.pitch() == doctest::Approx(0.25f));
  CHECK(player.position() == Vector3{});
  CHECK_FALSE(player.applyInput(PlayerInput{}, 0.0f));
}

TEST_CASE("Upward collision recovery does not cancel a jump") {
  Player player{Vector3{}, 100};
  player.applyVerticalMotion(true, 0.016f);
  const float firstHeight = player.position().y;
  player.resolveVerticalMotion(firstHeight, firstHeight + 0.0007f, 0.016f);
  player.applyVerticalMotion(false, 0.016f);
  CHECK(player.position().y > firstHeight + 0.08f);
}

TEST_CASE("Player rejects invalid movement, aim, speed, and frame time") {
  CHECK_THROWS_AS(Player(Vector3{}, 100, -1.0f), std::invalid_argument);
  CHECK_THROWS_AS(
      Player(Vector3{}, 100, std::numeric_limits<float>::infinity()),
      std::invalid_argument);

  Player player{Vector3{}, 100};
  CHECK_THROWS_AS(player.applyInput(PlayerInput{.moveX = 1.0f, .moveZ = 1.0f},
                                   0.1f),
                  std::invalid_argument);
  CHECK_THROWS_AS(
      player.applyInput(
          PlayerInput{.yaw = std::numeric_limits<float>::quiet_NaN()}, 0.1f),
      std::invalid_argument);
  CHECK_THROWS_AS(player.applyInput(PlayerInput{}, -0.1f),
                  std::invalid_argument);
  CHECK_THROWS_AS(
      player.applyInput(PlayerInput{},
                        std::numeric_limits<float>::infinity()),
      std::invalid_argument);
}

TEST_CASE("Dead players do not move aim or request fire") {
  Player player{Vector3{1.0f, 0.0f, 2.0f}, 100};
  player.applyInput(PlayerInput{.yaw = 0.5f}, 0.0f);
  player.applyDamage(200);

  CHECK_FALSE(player.applyInput(
      PlayerInput{.moveX = 1.0f, .yaw = 1.0f, .firePressed = true}, 1.0f));
  CHECK(player.position() == Vector3{1.0f, 0.0f, 2.0f});
  CHECK(player.yaw() == doctest::Approx(0.5f));
  CHECK(player.health() == 0);
}

TEST_CASE("Shield absorbs damage before health through an Entity reference") {
  Player player{Vector3{}, 100};
  fireteam::Entity& entity = player;
  entity.applyDamage(40);
  CHECK(player.shield() == 60);
  CHECK(player.health() == 100);
  entity.applyDamage(85);
  CHECK(player.shield() == 0);
  CHECK(player.health() == 75);
  entity.applyDamage(0);
  CHECK(player.health() == 75);
}

TEST_CASE("Sprint speeds up forward movement and crouch takes precedence") {
  Player player{Vector3{}, 100};
  player.applyInput(PlayerInput{.moveZ = 1.0f, .sprint = true}, 1.0f);
  CHECK(player.position().z == doctest::Approx(-7.25f));
  player.applyInput(PlayerInput{.moveZ = 1.0f, .crouch = true, .sprint = true}, 1.0f);
  CHECK(player.position().z == doctest::Approx(-10.25f));
  player.applyInput(PlayerInput{.moveZ = -1.0f, .sprint = true}, 1.0f);
  CHECK(player.position().z == doctest::Approx(-5.25f));
}

TEST_CASE("Player starts with the rifle and can switch to the knife and back") {
  fireteam::Player player({0.0f, 0.0f, 0.0f}, 100);
  CHECK_FALSE(player.knifeOut());
  CHECK(player.weapon().usesAmmo());

  REQUIRE(player.switchWeapon());
  CHECK(player.knifeOut());
  CHECK_FALSE(player.weapon().usesAmmo());
  CHECK(player.weapon().range() < player.rifle().range());

  player.update(fireteam::Player::kSwitchSeconds);
  REQUIRE(player.switchWeapon());
  CHECK_FALSE(player.knifeOut());
  CHECK(player.weapon().usesAmmo());
}

TEST_CASE("Switching to the knife keeps the rifle's ammo") {
  fireteam::Player player({0.0f, 0.0f, 0.0f}, 100);
  REQUIRE(player.weapon().fire());
  CHECK(player.rifle().ammo() == 29);
  player.switchWeapon();
  CHECK(player.rifle().ammo() == 29);
  player.update(fireteam::Player::kSwitchSeconds);
  player.switchWeapon();
  CHECK(player.weapon().ammo() == 29);
}

TEST_CASE("A dead player can't switch weapons") {
  fireteam::Player player({0.0f, 0.0f, 0.0f}, 100);
  player.applyDamage(1000);
  REQUIRE_FALSE(player.isAlive());
  CHECK_FALSE(player.switchWeapon());
  CHECK_FALSE(player.knifeOut());
}

TEST_CASE("Switching takes a moment before you can attack or switch again") {
  fireteam::Player player({0.0f, 0.0f, 0.0f}, 100);
  CHECK(player.readyToAttack());
  REQUIRE(player.switchWeapon());
  CHECK_FALSE(player.readyToAttack());
  CHECK_FALSE(player.switchWeapon());  // still pulling the knife out
  CHECK(player.knifeOut());
  player.update(0.2f);
  CHECK_FALSE(player.readyToAttack());
  player.update(0.2f);
  CHECK(player.readyToAttack());
  CHECK(player.switchWeapon());
}
