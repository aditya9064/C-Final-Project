#pragma once

#include <array>
#include <cstddef>
#include <cstdint>
#include <string>

#include "fireteam/GameState.hpp"

namespace fireteam {

enum class SlotController { Empty, Human, Bot };

struct TeamProfile {
  static constexpr std::size_t kTagLength = 10;
  std::uint8_t team = 1;  // 0 balances human counts, 1 is Teal, 2 is Orange.
  std::string tag{};
  void validate() const;
};

struct TeamSlot {
  SlotController controller = SlotController::Empty;
  std::uint64_t peerId = 0;
  std::string tag{};
};

// Host-owned roster for two ten-player teams. Peer IDs come from
// the server's transport, never from a client-supplied player ID.
class TeamLobby {
 public:
  static constexpr std::size_t kTeamSize = 10;
  static constexpr std::size_t kSlotCount = 2 * kTeamSize;

  explicit TeamLobby(std::uint64_t hostPeerId, TeamProfile profile = {}, bool dedicated = false);

  std::size_t join(std::uint64_t peerId, TeamProfile profile = {});
  void leave(std::uint64_t peerId);
  void start(std::uint64_t peerId);
  void finish();
  void resetRound(std::uint64_t peerId);

  MatchPhase phase() const { return phase_; }
  const std::array<TeamSlot, kSlotCount>& slots() const { return slots_; }

 private:
  std::uint64_t hostPeerId_;
  MatchPhase phase_ = MatchPhase::Lobby;
  std::array<TeamSlot, kSlotCount> slots_{};
};

}  // namespace fireteam
