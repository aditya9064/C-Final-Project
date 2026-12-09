#include "fireteam/TeamLobby.hpp"

#include <algorithm>
#include <stdexcept>

namespace fireteam {

void TeamProfile::validate() const {
  if (team > 2 || tag.size() > kTagLength ||
      !std::all_of(tag.begin(), tag.end(), [](char c) {
        return (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_';
      })) throw std::invalid_argument("Choose a team and a tag of up to 10 letters, numbers, - or _");
}

TeamLobby::TeamLobby(std::uint64_t hostPeerId, TeamProfile profile, bool dedicated)
    : hostPeerId_(hostPeerId) {
  if (!hostPeerId) throw std::invalid_argument("Host peer ID must be nonzero");
  if (!dedicated) join(hostPeerId, profile);
}

std::size_t TeamLobby::join(std::uint64_t peerId, TeamProfile profile) {
  profile.validate();
  if (!peerId) throw std::invalid_argument("Peer ID must be nonzero");
  if (phase_ == MatchPhase::MatchOver) throw std::logic_error("Round complete. Next round starts shortly.");
  std::array<std::size_t, 2> humans{};
  for (std::size_t i = 0; i < slots_.size(); ++i) {
    if (slots_[i].controller != SlotController::Human) continue;
    if (slots_[i].peerId == peerId) throw std::invalid_argument("Peer already joined");
    ++humans[i / kTeamSize];
  }
  const auto team = profile.team ? profile.team - 1u : (humans[1] < humans[0] ? 1u : 0u);
  if (humans[team] == kTeamSize) throw std::runtime_error("That team is full. Choose another team.");
  for (std::size_t i = team * kTeamSize; i < (team + 1) * kTeamSize; ++i) {
    if (slots_[i].controller == SlotController::Human) continue;
    slots_[i] = {SlotController::Human, peerId, profile.tag};
    return i;
  }
  throw std::logic_error("Inconsistent team roster");
}

void TeamLobby::leave(std::uint64_t peerId) {
  if (!peerId || peerId == hostPeerId_) throw std::invalid_argument("Invalid peer or host cannot leave the lobby");
  for (auto& slot : slots_) {
    if (slot.peerId == peerId) {
      slot = {};
      if (phase_ != MatchPhase::Lobby) slot.controller = SlotController::Bot;
      return;
    }
  }
  throw std::invalid_argument("Peer is not in the lobby");
}

void TeamLobby::start(std::uint64_t peerId) {
  if (peerId != hostPeerId_) throw std::invalid_argument("Only the host can start the match");
  if (phase_ != MatchPhase::Lobby) throw std::logic_error("Match has already started");
  for (auto& slot : slots_) {
    if (slot.controller == SlotController::Empty) slot.controller = SlotController::Bot;
  }
  phase_ = MatchPhase::InGame;
}

void TeamLobby::resetRound(std::uint64_t peerId) {
  if (peerId != hostPeerId_) throw std::invalid_argument("Only the host can reset the round");
  if (phase_ != MatchPhase::MatchOver) throw std::logic_error("Round is still in progress");
  for (auto& slot : slots_) {
    if (slot.controller == SlotController::Bot) slot = {};
  }
  phase_ = MatchPhase::Lobby;
}

void TeamLobby::finish() {
  if (phase_ != MatchPhase::InGame) throw std::logic_error("Only a running match can finish");
  phase_ = MatchPhase::MatchOver;
}

}  // namespace fireteam
