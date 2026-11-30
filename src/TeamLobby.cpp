#include "fireteam/TeamLobby.hpp"

#include <stdexcept>

namespace fireteam {

TeamLobby::TeamLobby(std::uint64_t hostPeerId) : hostPeerId_(hostPeerId) {
  if (hostPeerId == 0) {
    throw std::invalid_argument("Host peer ID must be nonzero");
  }
  slots_[0] = {SlotController::Human, hostPeerId};
}

std::size_t TeamLobby::join(std::uint64_t peerId) {
  if (peerId == 0) {
    throw std::invalid_argument("Peer ID must be nonzero");
  }
  if (phase_ == MatchPhase::MatchOver) {
    throw std::logic_error("Cannot join a completed match");
  }
  for (const auto& slot : slots_) {
    if (slot.controller == SlotController::Human && slot.peerId == peerId) {
      throw std::invalid_argument("Peer already joined");
    }
  }
  for (std::size_t i = 1; i < kTeamSize; ++i) {
    const auto controller = slots_[i].controller;
    if (controller == SlotController::Empty ||
        (phase_ == MatchPhase::InGame && controller == SlotController::Bot)) {
      slots_[i] = {SlotController::Human, peerId};
      return i;
    }
  }
  throw std::runtime_error("The allied team is full");
}

void TeamLobby::leave(std::uint64_t peerId) {
  if (peerId == 0 || peerId == hostPeerId_) {
    throw std::invalid_argument("Invalid peer or host cannot leave the lobby");
  }
  for (std::size_t i = 1; i < kTeamSize; ++i) {
    if (slots_[i].controller == SlotController::Human && slots_[i].peerId == peerId) {
      slots_[i] = {phase_ == MatchPhase::InGame ? SlotController::Bot
                                                : SlotController::Empty, 0};
      return;
    }
  }
  throw std::invalid_argument("Peer is not in the lobby");
}

void TeamLobby::start(std::uint64_t peerId) {
  if (peerId != hostPeerId_) {
    throw std::invalid_argument("Only the host can start the match");
  }
  if (phase_ != MatchPhase::Lobby) {
    throw std::logic_error("Match has already started");
  }
  for (auto& slot : slots_) {
    if (slot.controller == SlotController::Empty) {
      slot = {SlotController::Bot, 0};
    }
  }
  phase_ = MatchPhase::InGame;
}

void TeamLobby::finish() {
  if (phase_ != MatchPhase::InGame) {
    throw std::logic_error("Only a running match can finish");
  }
  phase_ = MatchPhase::MatchOver;
}

}  // namespace fireteam
