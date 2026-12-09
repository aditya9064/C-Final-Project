#include <doctest/doctest.h>

#include "fireteam/Knife.hpp"
#include "fireteam/Rifle.hpp"

TEST_CASE("Knife hits hard at short range") {
  fireteam::Knife knife;
  CHECK(knife.damage() == 55);
  CHECK(knife.range() == doctest::Approx(2.5f));

  fireteam::Rifle rifle;
  CHECK(knife.damage() > rifle.damage());
  CHECK(knife.range() < rifle.range());
}

TEST_CASE("Knife never runs out and never reloads") {
  fireteam::Knife knife;
  CHECK_FALSE(knife.usesAmmo());
  for (int i = 0; i < 50; ++i) {
    REQUIRE(knife.fire());
    knife.update(fireteam::Knife::kSwingCooldown);
  }
  CHECK(knife.shotsFired() == 50);
  CHECK_FALSE(knife.reload());
  CHECK_FALSE(knife.reloading());
}

TEST_CASE("Knife has to wait between swings") {
  fireteam::Knife knife;
  REQUIRE(knife.fire());
  CHECK_FALSE(knife.fire());
  knife.update(0.3f);
  CHECK_FALSE(knife.fire());
  knife.update(0.3f);
  CHECK(knife.fire());
}
