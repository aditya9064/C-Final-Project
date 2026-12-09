#pragma once

#include <array>
#include <chrono>
#include <cstddef>
#include <cstdint>
#include <functional>
#include <memory>
#include <string_view>
#include <vector>

#include "fireteam/NetworkManager.hpp"
#include "fireteam/NetworkProtocol.hpp"
#include "fireteam/Bot.hpp"

namespace fireteam {

struct SessionOptions {
  float maxStepSeconds = 0.1f;
  float inputTimeoutSeconds = 0.25f;
  float connectionTimeoutSeconds = 5.0f;
  float peerTimeoutSeconds = 10.0f;
};

// One authoritative host (ID 1) and one input-only client (ID 2).
// Call step regularly on both peers, even in Lobby and MatchOver.
class MatchSession {
 public:
  using CollisionResolver = std::function<Vector3(std::uint32_t, Vector3)>;
  using StandResolver = std::function<bool(std::uint32_t, Vector3)>;
  using FireHandler = std::function<void(std::uint32_t, float, float, int, float)>;
  using GrenadeHandler = std::function<void(std::uint32_t, float, float)>;

  explicit MatchSession(SessionOptions options = {});
  ~MatchSession();
  MatchSession(const MatchSession&) = delete;
  MatchSession& operator=(const MatchSession&) = delete;

  void host(std::uint16_t port);
  void hostSolo();
  void join(std::string_view host, std::uint16_t port);
  void stop();
  // Host-owned time only: clamp simulation to maxStepSeconds, discard excess.
  // Timeouts/malformed packets disconnect the peer and throw runtime_error.
  void step(float deltaSeconds);
  // Valid input during Lobby/connecting/MatchOver is ignored, not buffered.
  void submitInput(const PlayerInput& input);
  void applyDamage(std::uint32_t playerId, int amount, std::uint32_t attackerId = 0);
  void applyBlast(int firstDamage, int secondDamage, std::uint32_t attackerId = 0);
  void setGrenadeState(std::uint32_t playerId, bool active, Vector3 position);
  void rematch();

  const GameSnapshot& snapshot() const { return snapshot_; }
  std::uint32_t localPlayerId() const { return localPlayerId_; }
  // Host's bound port, or the client's destination port; zero when stopped.
  std::uint16_t boundPort() const { return network_ ? network_->port() : 0; }
  std::uint16_t port() const { return boundPort(); }
  bool active() const { return network_ != nullptr || solo_; }
  bool connected() const { return connected_; }
  bool isHost() const { return solo_ || (network_ && network_->isServer()); }
  bool solo() const { return solo_; }
  void setBotTargetVisible(bool visible) { botTargetVisible_ = visible; }
  std::uint32_t winnerId() const;

  // Invoked only on the host. Fire may synchronously call applyDamage().
  void setCollisionResolver(CollisionResolver resolver);
  void setStandResolver(StandResolver resolver);
  void setFireHandler(FireHandler handler);
  void setGrenadeHandler(GrenadeHandler handler);

 private:
  using Clock = std::chrono::steady_clock;
  struct PendingInput {
    PlayerInput input;
    float age = 0.0f;
    Clock::time_point received{};
    bool fire = false;
    bool reload = false;
    bool grenade = false;
    bool jump = false;
    float fireYaw = 0.0f;
    float firePitch = 0.0f;
    float grenadeYaw = 0.0f;
    float grenadePitch = 0.0f;
  };

  void resetPlayers(bool includeClient);
  void refreshSnapshot(MatchPhase phase);
  void publishSnapshot();
  void lostPeer();
  void receivePacket(const std::vector<std::uint8_t>& payload);
  void rememberInput(std::size_t slot, const PlayerInput& input);
  void simulate(float deltaSeconds);
  void requireHost() const;

  SessionOptions options_;
  std::unique_ptr<NetworkManager> network_;
  std::array<std::unique_ptr<Player>, 2> players_;
  std::array<PendingInput, 2> inputs_{};
  GameSnapshot snapshot_;
  std::uint32_t localPlayerId_ = 0;
  bool connected_ = false;
  bool solo_ = false;
  bool botTargetVisible_ = false;
  Bot bot_;
  Clock::time_point started_{};
  Clock::time_point lastPacket_{};
  CollisionResolver collisionResolver_;
  StandResolver standResolver_;
  FireHandler fireHandler_;
  GrenadeHandler grenadeHandler_;
  std::array<GameSnapshot::GrenadeState, 2> grenades_{};
  std::array<std::uint32_t, 2> damageDealt_{};
};

}  // namespace fireteam
