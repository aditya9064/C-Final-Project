#include <doctest/doctest.h>

#include <array>
#include <chrono>
#include <cstdint>
#include <stdexcept>
#include <string_view>
#include <utility>
#include <vector>

#include "fireteam/NetworkManager.hpp"

using fireteam::NetworkEventType;
using fireteam::NetworkManager;

namespace {

bool waitForConnection(NetworkManager& server, NetworkManager& client) {
  bool serverConnected = false;
  bool clientConnected = false;
  const auto deadline =
      std::chrono::steady_clock::now() + std::chrono::seconds(3);

  while (std::chrono::steady_clock::now() < deadline &&
         (!serverConnected || !clientConnected)) {
    if (auto event = server.pollEvent(2)) {
      serverConnected |= event->type == NetworkEventType::Connected;
    }
    if (auto event = client.pollEvent(2)) {
      clientConnected |= event->type == NetworkEventType::Connected;
    }
  }
  return serverConnected && clientConnected;
}

bool waitForPayload(NetworkManager& receiver,
                    const std::vector<std::uint8_t>& expected) {
  const auto deadline =
      std::chrono::steady_clock::now() + std::chrono::seconds(3);
  while (std::chrono::steady_clock::now() < deadline) {
    if (auto event = receiver.pollEvent(2);
        event && event->type == NetworkEventType::PacketReceived) {
      return event->payload == expected;
    }
  }
  return false;
}

}  // namespace

TEST_CASE("Server and client connect over loopback and exchange packets") {
  auto server = NetworkManager::createServer(0);
  auto client = NetworkManager::connectTo("127.0.0.1", server.port());

  REQUIRE(server.isServer());
  CHECK_FALSE(client.isServer());
  CHECK(server.port() != 0);
  REQUIRE(waitForConnection(server, client));

  const std::array<std::uint8_t, 4> clientMessage{0x50, 0x49, 0x4E, 0x47};
  client.sendToServer(clientMessage);
  client.flush();
  CHECK(waitForPayload(
      server, std::vector<std::uint8_t>(clientMessage.begin(),
                                        clientMessage.end())));

  const std::array<std::uint8_t, 4> serverMessage{0x50, 0x4F, 0x4E, 0x47};
  server.broadcast(serverMessage);
  server.flush();
  CHECK(waitForPayload(
      client, std::vector<std::uint8_t>(serverMessage.begin(),
                                        serverMessage.end())));
}

TEST_CASE("NetworkManager safely transports a short opaque payload") {
  auto server = NetworkManager::createServer(0);
  auto client = NetworkManager::connectTo("127.0.0.1", server.port());
  REQUIRE(waitForConnection(server, client));

  // The transport does not parse application messages. It returns the exact
  // bytes so a future protocol decoder can validate them without unsafe reads.
  const std::array<std::uint8_t, 1> shortPayload{0x01};
  client.sendToServer(shortPayload);
  client.flush();
  CHECK(waitForPayload(
      server, std::vector<std::uint8_t>(shortPayload.begin(),
                                        shortPayload.end())));
}

TEST_CASE("Client cannot send before connection and wrong roles are rejected") {
  auto server = NetworkManager::createServer(0);
  auto client = NetworkManager::connectTo("127.0.0.1", server.port());
  const std::array<std::uint8_t, 1> payload{0x01};

  CHECK_THROWS_AS(client.sendToServer(payload), std::logic_error);
  CHECK_THROWS_AS(server.sendToServer(payload), std::logic_error);
  CHECK_THROWS_AS(client.broadcast(payload), std::logic_error);
  CHECK_THROWS_AS(NetworkManager::createServer(0, 0), std::invalid_argument);
  CHECK_THROWS_AS(NetworkManager::connectTo("", server.port()),
                  std::invalid_argument);
}

TEST_CASE("Moving a NetworkManager transfers ownership of its ENet host") {
  auto source = NetworkManager::createServer(0);
  const auto sourcePort = source.port();
  auto destination = NetworkManager::createServer(0);
  destination = std::move(source);

  CHECK(destination.isServer());
  CHECK(destination.port() == sourcePort);
  CHECK_THROWS_AS(source.pollEvent(), std::logic_error);
  CHECK_THROWS_AS(source.flush(), std::logic_error);
  CHECK_THROWS_AS(source.disconnect(), std::logic_error);
}

TEST_CASE("Explicit disconnect notifies the peer and permits reconnect") {
  auto server = NetworkManager::createServer(0, 1);
  auto client = NetworkManager::connectTo("127.0.0.1", server.port());
  REQUIRE(waitForConnection(server, client));

  server.disconnect();
  bool disconnected = false;
  const auto deadline =
      std::chrono::steady_clock::now() + std::chrono::seconds(3);
  while (std::chrono::steady_clock::now() < deadline && !disconnected) {
    if (auto event = client.pollEvent(2)) {
      disconnected = event->type == NetworkEventType::Disconnected;
    }
  }
  REQUIRE(disconnected);
  const std::array<std::uint8_t, 1> payload{0x01};
  CHECK_THROWS_AS(client.sendToServer(payload), std::logic_error);

  auto replacement = NetworkManager::connectTo("127.0.0.1", server.port());
  CHECK(waitForConnection(server, replacement));
}

TEST_CASE("Transport rejects zero destination ports and embedded null addresses") {
  CHECK_THROWS_AS(NetworkManager::connectTo("127.0.0.1", 0),
                  std::invalid_argument);
  CHECK_THROWS_AS(
      NetworkManager::connectTo(std::string_view{"127.0.0.1\0bad", 13}, 1234),
      std::invalid_argument);
}

TEST_CASE("Server identifies peers and can address or disconnect one client") {
  auto server = NetworkManager::createServer(0, 2);
  auto first = NetworkManager::connectTo("127.0.0.1", server.port());
  auto second = NetworkManager::connectTo("127.0.0.1", server.port());
  std::vector<std::uint64_t> ids;
  bool firstConnected = false;
  bool secondConnected = false;
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
  while (std::chrono::steady_clock::now() < deadline &&
         (ids.size() < 2 || !firstConnected || !secondConnected)) {
    if (auto event = server.pollEvent(1);
        event && event->type == NetworkEventType::Connected) {
      ids.push_back(event->peerId);
    }
    if (auto event = first.pollEvent(1);
        event && event->type == NetworkEventType::Connected) {
      firstConnected = true;
      CHECK(event->peerId == 1);
    }
    if (auto event = second.pollEvent(1);
        event && event->type == NetworkEventType::Connected) {
      secondConnected = true;
    }
  }
  REQUIRE(ids.size() == 2);
  REQUIRE(firstConnected);
  REQUIRE(secondConnected);
  CHECK(ids[0] != ids[1]);
  CHECK(ids[0] > 1);
  CHECK(ids[1] > 1);

  const std::array<std::uint8_t, 1> firstMessage{0x11};
  const std::array<std::uint8_t, 1> secondMessage{0x22};
  first.sendToServer(firstMessage);
  second.sendToServer(secondMessage);
  first.flush();
  second.flush();
  std::uint64_t firstId = 0;
  std::uint64_t secondId = 0;
  const auto payloadDeadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
  while (std::chrono::steady_clock::now() < payloadDeadline &&
         (firstId == 0 || secondId == 0)) {
    if (auto event = server.pollEvent(2);
        event && event->type == NetworkEventType::PacketReceived) {
      REQUIRE(event->payload.size() == 1);
      if (event->payload[0] == firstMessage[0]) firstId = event->peerId;
      if (event->payload[0] == secondMessage[0]) secondId = event->peerId;
    }
  }
  REQUIRE(firstId != 0);
  REQUIRE(secondId != 0);
  CHECK(firstId != secondId);
  server.sendToPeer(firstId, firstMessage);
  server.sendToPeer(secondId, secondMessage);
  server.flush();
  CHECK(waitForPayload(first, {firstMessage.begin(), firstMessage.end()}));
  CHECK(waitForPayload(second, {secondMessage.begin(), secondMessage.end()}));
  CHECK_THROWS_AS(server.sendToPeer(0, firstMessage), std::invalid_argument);
  CHECK_THROWS_AS(first.sendToPeer(firstId, firstMessage), std::logic_error);
  server.disconnectPeer(firstId);
  CHECK_THROWS_AS(server.sendToPeer(firstId, firstMessage), std::invalid_argument);
  server.sendToPeer(secondId, firstMessage);
  server.flush();
  CHECK(waitForPayload(second, {firstMessage.begin(), firstMessage.end()}));
}
