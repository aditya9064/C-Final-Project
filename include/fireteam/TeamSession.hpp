#pragma once

#include <array>
#include <cstdint>
#include <memory>
#include <stdexcept>
#include <string_view>
#include <unordered_map>

#include "fireteam/NetworkManager.hpp"
#include "fireteam/NetworkProtocol.hpp"
#include "fireteam/TeamMatch.hpp"

namespace fireteam {

class TeamPeerError : public std::runtime_error {
 public:
  using std::runtime_error::runtime_error;
};

// LAN team session. Only the host owns and advances the match.
class TeamSession {
 public:
  ~TeamSession();
  void host(std::uint16_t port, TeamProfile profile = {}, bool dedicated = false);
  void join(std::string_view address, std::uint16_t port, TeamProfile profile = {});
  std::size_t admitGuest(std::uint64_t id, TeamProfile profile, bool loading = false);
  void finishGuestLoading(std::size_t slot);
  void leaveGuest(std::uint64_t id);
  void guestInput(std::uint64_t id, const PlayerInput& input);
  const Player* hostPlayer(std::size_t slot) const { return match_ ? match_->player(slot) : nullptr; }
  void stop();
  void startMatch();
  void restartMatch();
  void step(float deltaSeconds);
  void submitInput(const PlayerInput& input);

  bool active() const { return network_ || match_; }
  bool isHost() const { return match_ != nullptr; }
  bool connected() const { return connected_; }
  std::uint16_t port() const { return network_ ? network_->port() : 0; }
  TeamSnapshot snapshot() const;

  void setArenaQueries(TeamMatch::PathResolver path, TeamMatch::SpawnRating rating);
  void setCollisionResolver(TeamMatch::CollisionResolver resolver);
  void setStandResolver(TeamMatch::StandResolver resolver);
  void setVisibilityResolver(TeamMatch::VisibilityResolver resolver);
  void setFireHandler(TeamMatch::FireHandler handler);
  void setGrenadeHandler(TeamMatch::GrenadeHandler handler);
  void applyDamage(std::size_t attacker, std::size_t target, int damage);
  void applyBlast(std::size_t attacker,
                  const std::array<int, TeamLobby::kSlotCount>& damage);
  void setGrenadeState(std::size_t slot, bool active, Vector3 position);

 private:
  void requireHost() const;
  TeamSnapshot hostSnapshot(std::size_t localSlot) const;
  void publish();
  void removePeer(std::uint64_t id);

  std::unique_ptr<NetworkManager> network_;
  std::unique_ptr<TeamMatch> match_;
  std::unordered_map<std::uint64_t, std::size_t> slots_;
  std::array<GameSnapshot::GrenadeState, TeamLobby::kSlotCount> grenades_{};
  TeamSnapshot snapshot_{};
  std::size_t hostSlot_ = 0;
  TeamProfile joinProfile_{};
  float snapshotElapsed_ = 0;
  bool connected_ = false;
  bool transportConnected_ = false;
  TeamMatch::CollisionResolver collisionResolver_;
  TeamMatch::StandResolver standResolver_;
  TeamMatch::PathResolver path_;
  TeamMatch::SpawnRating rating_;
  TeamMatch::VisibilityResolver visibilityResolver_;
  TeamMatch::FireHandler fireHandler_;
  TeamMatch::GrenadeHandler grenadeHandler_;
};

}  // namespace fireteam
