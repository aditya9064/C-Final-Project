#include "fireteam/TeamSession.hpp"

#include <algorithm>
#include <cmath>
#include <stdexcept>
#include <string>
#include <utility>

namespace fireteam {

TeamSession::~TeamSession() { stop(); }

void TeamSession::host(std::uint16_t port) {
  auto network = std::make_unique<NetworkManager>(NetworkManager::createServer(port, 2));
  auto match = std::make_unique<TeamMatch>(1);
  match->setCollisionResolver(collisionResolver_);
  match->setStandResolver(standResolver_);
  match->setFireHandler(fireHandler_);
  match->setGrenadeHandler(grenadeHandler_);
  stop();
  network_ = std::move(network);
  match_ = std::move(match);
}

void TeamSession::join(std::string_view address, std::uint16_t port) {
  auto network = std::make_unique<NetworkManager>(NetworkManager::connectTo(address, port));
  stop();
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
  auto next = std::make_unique<TeamMatch>(1);
  next->setCollisionResolver(collisionResolver_);
  next->setStandResolver(standResolver_);
  next->setFireHandler(fireHandler_);
  next->setGrenadeHandler(grenadeHandler_);
  for (std::size_t oldSlot = 1; oldSlot < TeamLobby::kTeamSize; ++oldSlot) {
    for (auto& [id, slot] : slots_) {
      if (slot == oldSlot) slot = next->join(id);
    }
  }
  next->start(1);
  match_ = std::move(next);
  grenades_ = {};
  publish();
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
  if (!network_) return;
  const float dt = std::min(deltaSeconds, 0.1f);
  for (int count = 0; count < 128; ++count) {
    auto event = network_->pollEvent();
    if (!event) break;
    if (isHost()) {
      if (event->type == NetworkEventType::Connected) {
        try {
          const auto slot = match_->join(event->peerId);
          grenades_[slot] = {};
          slots_.emplace(event->peerId, slot);
        } catch (const std::exception& error) {
          network_->disconnectPeer(event->peerId);
          throw TeamPeerError(std::string("Team peer rejected: ") + error.what());
        }
      } else if (event->type == NetworkEventType::Disconnected) {
        removePeer(event->peerId);
      } else {
        try {
          if (!slots_.contains(event->peerId)) {
            throw std::invalid_argument("Peer has no assigned team slot");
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
    publish();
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
    result.controllers[i] = match_->lobby().slots()[i].controller;
    result.respawnRemaining[i] = match_->respawnRemaining(i);
    if (const auto* player = match_->player(i)) {
      const auto& weapon = player->weapon();
      result.players[i] = {static_cast<std::uint32_t>(i + 1), player->position(),
          player->yaw(), player->pitch(), player->health(), player->maxHealth(),
          weapon.ammo(), weapon.magazineSize(), weapon.reloading(),
          weapon.shotsFired(), player->shield(), player->maxShield(),
          player->crouching(), match_->damageDealt(i)};
    }
  }
  return result;
}

TeamSnapshot TeamSession::snapshot() const {
  return isHost() ? hostSnapshot(0) : snapshot_;
}

void TeamSession::publish() {
  requireHost();
  for (const auto& [id, slot] : slots_) {
    network_->sendToPeer(id, NetworkProtocol::encodeTeamSnapshot(hostSnapshot(slot)), false);
  }
  network_->flush();
}

void TeamSession::setCollisionResolver(TeamMatch::CollisionResolver resolver) {
  collisionResolver_ = std::move(resolver);
  if (match_) match_->setCollisionResolver(collisionResolver_);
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
