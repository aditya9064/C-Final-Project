#include "net_probe.h"

// The REAL teammate NetworkManager (PR #17), reused unchanged.
#include "fireteam/NetworkManager.hpp"

using namespace fireteam;

int net_selftest() {
    try {
        const std::uint16_t port = 37777;
        NetworkManager server = NetworkManager::createServer(port, 4);
        NetworkManager client = NetworkManager::connectTo("127.0.0.1", port);

        bool client_connected = false;
        bool server_saw_peer = false;
        // Pump both hosts; ENet completes the handshake over a few service cycles.
        for (int i = 0; i < 200 && !(client_connected && server_saw_peer); ++i) {
            if (auto e = server.pollEvent(5)) {
                if (e->type == NetworkEventType::Connected) server_saw_peer = true;
            }
            if (auto e = client.pollEvent(5)) {
                if (e->type == NetworkEventType::Connected) client_connected = true;
            }
        }
        return (client_connected && server_saw_peer) ? 1 : 0;
    } catch (...) {
        return -1;  // threw (e.g. ENet init failed) -- surfaced, not crashed
    }
}
