#include "fireteam/TeamSession.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <string>
#include <utility>

namespace fireteam {

TeamSession::~TeamSession() { stop(); }

void TeamSession::host(std::uint16_t port, TeamProfile profile, bool dedicated) {
  std::unique_ptr<NetworkManager> network;
  if (!dedicated) network = std::make_unique<NetworkManager>(
      NetworkManager::createServer(port, TeamLobby::kSlotCount - 1));
  auto match = std::make_unique<TeamMatch>(1, profile, dedicated);
  match->setCollisionResolver(collisionResolver_);
  match->setArenaQueries(path_, rating_);
  match->setStandResolver(standResolver_);
  match->setFireHandler(fireHandler_);
  match->setGrenadeHandler(grenadeHandler_);
  stop();
  network_ = std::move(network);
  match_ = std::move(match);
  hostSlot_ = dedicated ? TeamLobby::kSlotCount : (profile.team == 2 ? TeamLobby::kTeamSize : 0);
}

void TeamSession::join(std::string_view address, std::uint16_t port, TeamProfile profile) {
  profile.validate();
  auto network = std::make_unique<NetworkManager>(NetworkManager::connectTo(address, port));
  stop();
  joinProfile_ = profile;
  network_ = std::move(network);
}

void TeamSession::stop() {
  if (network_) network_->disconnect();
  network_.reset();
  match_.reset();
  slots_.clear();
  grenades_ = {};
  snapshot_ = {};
  connected_ = false;
  transportConnected_ = false;
}

void TeamSession::requireHost() const {
  if (!isHost() || !match_) {
    throw std::logic_error("Operation requires the authoritative team host");
  }
}

void TeamSession::startMatch() {
  requireHost();
  if (!visibilityResolver_) {
    throw std::logic_error("Team bots require a visibility resolver");
  }
  match_->start(1);
  publish();
}

void TeamSession::restartMatch() {
  requireHost();
  if (match_->lobby().phase() != MatchPhase::MatchOver) {
    throw std::logic_error("Rematch requires a completed team match");
  }
  if (!visibilityResolver_) {
    throw std::logic_error("Team bots require a visibility resolver");
  }
  match_->restart(1);
  grenades_ = {};
  publish();
}

// The browser gateway owns these IDs and never accepts a slot or peer ID from the wire.
std::size_t TeamSession::admitGuest(std::uint64_t id, TeamProfile profile, bool loading) {
  requireHost();
  if (network_ || id < 2) throw std::logic_error("Dedicated guest admission required");
  const auto seat = match_->join(id, profile, loading);
  grenades_[seat] = {};
  return seat;
}

void TeamSession::finishGuestLoading(std::size_t slot) {
  requireHost();
  match_->finishLoading(slot);
}

void TeamSession::leaveGuest(std::uint64_t id) {
  requireHost();
  const auto& seats = match_->lobby().slots();
  for (std::size_t i = 0; i < seats.size(); ++i)
    if (seats[i].peerId == id) grenades_[i] = {};
  match_->leave(id);
}

void TeamSession::guestInput(std::uint64_t id, const PlayerInput& input) {
  requireHost();
  match_->submitHumanInput(id, input);
}

void TeamSession::removePeer(std::uint64_t id) {
  const auto it = slots_.find(id);
  if (it != slots_.end()) {
    grenades_[it->second] = {};
    match_->leave(id);
    slots_.erase(it);
  }
}

void TeamSession::step(float deltaSeconds) {
  if (!std::isfinite(deltaSeconds) || deltaSeconds < 0.0f) {
    throw std::invalid_argument("Team session time must be finite and non-negative");
  }
  if (!active()) return;
  const float dt = std::min(deltaSeconds, 0.1f);
  for (int count = 0; network_ && count < 128; ++count) {
    auto event = network_->pollEvent();
    if (!event) break;
    if (isHost()) {
      if (event->type == NetworkEventType::Connected) {
        continue;  // The reliable join message supplies the team and tag.
      } else if (event->type == NetworkEventType::Disconnected) {
        removePeer(event->peerId);
      } else {
        try {
          if (!slots_.contains(event->peerId)) {
            const auto profile = NetworkProtocol::decodeJoin(event->payload);
            auto slot = match_->join(event->peerId, profile);
            grenades_[slot] = {};
            slots_.emplace(event->peerId, slot);
            snapshotElapsed_ = 1.0f;
            continue;
          }
          auto input = NetworkProtocol::decodeClientInput(event->payload);
          if (match_->lobby().phase() == MatchPhase::InGame) {
            match_->submitHumanInput(event->peerId, input);
          }
        } catch (const std::exception& error) {
          removePeer(event->peerId);
          network_->disconnectPeer(event->peerId);
          throw TeamPeerError(std::string("Invalid team peer packet: ") + error.what());
        }
      }
    } else if (event->type == NetworkEventType::Connected) {
      transportConnected_ = true;
      network_->sendToServer(NetworkProtocol::encodeJoin(joinProfile_));
      network_->flush();
    } else if (event->type == NetworkEventType::Disconnected) {
      stop();
      throw std::runtime_error("Disconnected from the team host");
    } else {
      try {
        snapshot_ = NetworkProtocol::decodeTeamSnapshot(event->payload);
        connected_ = transportConnected_;
      } catch (const std::exception& error) {
        const std::string message = std::string("Invalid team host snapshot: ") + error.what();
        stop();
        throw std::runtime_error(message);
      }
    }
  }
  if (isHost()) {
    if (match_->lobby().phase() == MatchPhase::InGame) {
      match_->updateBots(dt, visibilityResolver_);
      match_->step(dt);
    }
    snapshotElapsed_ += dt;
    if (snapshotElapsed_ >= 1.0f / 30.0f) {
      publish();
      snapshotElapsed_ = 0;
    }
  }
}

void TeamSession::submitInput(const PlayerInput& input) {
  if (!isValidPlayerInput(input)) {
    throw std::invalid_argument("Invalid team input");
  }
  if (!network_) {
    throw std::logic_error("Team input requires an active session");
  }
  if (isHost()) {
    if (match_->lobby().phase() == MatchPhase::InGame) match_->submitHumanInput(1, input);
  } else if (connected_) {
    network_->sendToServer(NetworkProtocol::encodeClientInput(input));
    network_->flush();
  }
}

TeamSnapshot TeamSession::hostSnapshot(std::size_t localSlot) const {
  TeamSnapshot result;
  result.phase = match_->lobby().phase();
  result.localSlot = static_cast<std::uint8_t>(localSlot);
  result.scores = {static_cast<std::uint8_t>(match_->score(0)),
                   static_cast<std::uint8_t>(match_->score(1))};
  result.grenades = grenades_;
  for (std::size_t i = 0; i < TeamLobby::kSlotCount; ++i) {
    result.lastAttacker[i] = match_->lastAttacker(i);
    result.tags[i] = match_->lobby().slots()[i].tag;
    result.controllers[i] = match_->lobby().slots()[i].controller;
    result.respawnRemaining[i] = match_->respawnRemaining(i);
    if (const auto* player = match_->player(i)) {
      // Always report the rifle's ammo and shots, even with the knife out,
      // so clients don't play gunshot effects when a player switches.
      const auto& weapon = player->rifle();
      result.players[i] = {static_cast<std::uint32_t>(i + 1), player->position(),
          player->yaw(), player->pitch(), player->health(), player->maxHealth(),
          weapon.ammo(), weapon.magazineSize(), weapon.reloading(),
          weapon.shotsFired(), player->shield(), player->maxShield(),
          player->crouching(), match_->damageDealt(i), player->knifeOut()};
    }
  }
  return result;
}

TeamSnapshot TeamSession::snapshot() const {
  return isHost() ? hostSnapshot(hostSlot_) : snapshot_;
}

void TeamSession::publish() {
  requireHost();
  if (!network_ || slots_.empty()) return;
  auto packet = NetworkProtocol::encodeTeamSnapshot(hostSnapshot(hostSlot_));
  for (const auto& [id, slot] : slots_) {
    packet[8] = static_cast<std::uint8_t>(slot);
    network_->sendToPeer(id, packet, false);
  }
  network_->flush();
}

void TeamSession::setCollisionResolver(TeamMatch::CollisionResolver resolver) {
  collisionResolver_ = std::move(resolver);
  if (match_) match_->setCollisionResolver(collisionResolver_);
}
void TeamSession::setArenaQueries(TeamMatch::PathResolver path, TeamMatch::SpawnRating rating) {
  path_ = std::move(path);
  rating_ = std::move(rating);
  if (match_) match_->setArenaQueries(path_, rating_);
}
void TeamSession::setStandResolver(TeamMatch::StandResolver resolver) {
  standResolver_ = std::move(resolver);
  if (match_) match_->setStandResolver(standResolver_);
}
void TeamSession::setVisibilityResolver(TeamMatch::VisibilityResolver resolver) {
  visibilityResolver_ = std::move(resolver);
}
void TeamSession::setFireHandler(TeamMatch::FireHandler handler) {
  fireHandler_ = std::move(handler);
  if (match_) match_->setFireHandler(fireHandler_);
}
void TeamSession::setGrenadeHandler(TeamMatch::GrenadeHandler handler) {
  grenadeHandler_ = std::move(handler);
  if (match_) match_->setGrenadeHandler(grenadeHandler_);
}
void TeamSession::applyDamage(std::size_t attacker, std::size_t target, int damage) {
  requireHost();
  match_->applyDamage(attacker, target, damage);
}
void TeamSession::applyBlast(
    std::size_t attacker, const std::array<int, TeamLobby::kSlotCount>& damage) {
  requireHost();
  match_->applyBlast(attacker, damage);
}
void TeamSession::setGrenadeState(std::size_t slot, bool active, Vector3 position) {
  requireHost();
  if (slot >= grenades_.size() || !std::isfinite(position.x) ||
      !std::isfinite(position.y) || !std::isfinite(position.z) ||
      std::abs(position.x) > 10000 || std::abs(position.y) > 10000 ||
      std::abs(position.z) > 10000 || (!active && position != Vector3{})) {
    throw std::invalid_argument("Invalid team grenade state");
  }
  grenades_[slot] = {active, position};
}

}  // namespace fireteam
