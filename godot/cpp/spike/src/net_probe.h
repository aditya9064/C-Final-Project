#pragma once
// Isolated from godot-cpp on purpose: NetworkManager pulls in <enet.h> -> <windows.h>,
// whose macros collide with Godot headers. This TU never includes godot-cpp.
// Returns 1 if a client connects to a localhost server via the real C++ NetworkManager, else 0.
int net_selftest();
