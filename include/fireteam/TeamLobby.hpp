#pragma once

#include <array>
#include <cstddef>
#include <cstdint>

#include "fireteam/GameState.hpp"

namespace fireteam {

enum class SlotController { Empty, Human, Bot };

struct TeamSlot {
  SlotController controller = SlotController::Empty;
  std::uint64_t peerId = 0;
};

// Host-owned roster for three allies and three opponents. Peer IDs come from
// the server's transport, never from a client-supplied player ID.
class TeamLobby {
 public:
  static constexpr std::size_t kTeamSize = 3;
  static constexpr std::size_t kSlotCount = 2 * kTeamSize;

  explicit TeamLobby(std::uint64_t hostPeerId);

  std::size_t join(std::uint64_t peerId);
  void leave(std::uint64_t peerId);
  void start(std::uint64_t peerId);
  void finish();

  MatchPhase phase() const { return phase_; }
  const std::array<TeamSlot, kSlotCount>& slots() const { return slots_; }

 private:
  std::uint64_t hostPeerId_;
  MatchPhase phase_ = MatchPhase::Lobby;
  std::array<TeamSlot, kSlotCount> slots_{};
};

}  // namespace fireteam
