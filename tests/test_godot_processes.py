"""Import and exercise the C++ extension, then test independent peers."""

import pathlib
import subprocess
import sys
import tempfile
import time


def main():
    project = pathlib.Path(__file__).resolve().parents[1] / "godot"
    engine = [sys.argv[1], "--headless", "--path", str(project)]
    imported = subprocess.run(
        engine + ["--editor", "--import", "--quit"],
        capture_output=True, text=True, timeout=180,
    )
    if imported.returncode or "ERROR:" in imported.stdout + imported.stderr:
        raise RuntimeError("Godot import failed:\n" + imported.stdout + imported.stderr)
    for script, marker in [
        ("session_smoke.gd", "FIRETEAM_GODOT_SMOKE PASS"),
        ("game_smoke.gd", "FIRETEAM_GAME_SMOKE PASS"),
        ("team_game_smoke.gd", "FIRETEAM_TEAM_GAME_SMOKE PASS"),
        ("terminal_routes.gd", "FIRETEAM_TERMINAL_ROUTES PASS"),
        ("web_multiplayer_smoke.gd", "FIRETEAM_WEB_MULTIPLAYER PASS"),
        ("knife_smoke.gd", "FIRETEAM_KNIFE_SMOKE PASS"),
        ("health_bar_smoke.gd", "FIRETEAM_HEALTH_BAR_SMOKE PASS"),
    ]:
        result = subprocess.run(
            engine + ["--script", "res://tests/" + script],
            capture_output=True, text=True, timeout=45,
        )
        print(result.stdout, end="")
        print(result.stderr, end="", file=sys.stderr)
        # Godot can exit zero on a script parse error; require the assertion marker.
        if result.returncode or marker not in result.stdout or "ERROR:" in result.stdout + result.stderr:
            raise RuntimeError("Godot integration test failed: " + script)
    command = [
        sys.argv[1], "--headless", "--path", str(project),
        "--script", "res://tests/session_process.gd",
    ]
    with tempfile.TemporaryDirectory(prefix="fireteam-loopback-") as directory:
        log_path = pathlib.Path(directory) / "host.log"
        with log_path.open("w") as log:
            host = subprocess.Popen(command + ["--", "--test-host"], stdout=log,
                                    stderr=subprocess.STDOUT)
            try:
                deadline = time.monotonic() + 30
                port = None
                while time.monotonic() < deadline:
                    for line in log_path.read_text().splitlines():
                        if line.startswith("FIRETEAM_HOST_READY "):
                            port = line.split()[-1]
                    if port or host.poll() is not None:
                        break
                    time.sleep(0.05)
                if port is None:
                    raise RuntimeError("Host failed to start:\n" + log_path.read_text())
                client = subprocess.run(
                    command + ["--", "--test-port", port],
                    capture_output=True, text=True, timeout=45,
                )
                print(client.stdout, end="")
                print(client.stderr, end="", file=sys.stderr)
                if client.returncode or "FIRETEAM_PROCESS_CLIENT PASS" not in client.stdout or "ERROR:" in client.stdout + client.stderr:
                    raise RuntimeError("Client process test failed")
                if host.wait(timeout=30):
                    raise RuntimeError("Host process test failed")
                output = log_path.read_text()
                print(output, end="")
                if "FIRETEAM_PROCESS_HOST PASS" not in output or "ERROR:" in output:
                    raise RuntimeError("Host did not complete its assertions")
                print("FIRETEAM_TWO_PROCESS PASS")
            finally:
                if host.poll() is None:
                    host.terminate()
                    try:
                        host.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        host.kill()
                        host.wait()

    team_command = [
        sys.argv[1], "--headless", "--path", str(project),
        "--script", "res://tests/team_process.gd",
    ]
    with tempfile.TemporaryDirectory(prefix="fireteam-team-loopback-") as directory:
        log_path = pathlib.Path(directory) / "host.log"
        with log_path.open("w") as log:
            host = subprocess.Popen(team_command + ["--", "--host"], stdout=log,
                                    stderr=subprocess.STDOUT)
            clients = []
            try:
                def wait_for_host(marker):
                    deadline = time.monotonic() + 30
                    while time.monotonic() < deadline:
                        for line in log_path.read_text().splitlines():
                            if line.startswith(marker):
                                return line
                        if host.poll() is not None:
                            break
                        time.sleep(0.05)
                    raise RuntimeError("Team host failed:\n" + log_path.read_text())

                port = wait_for_host("FIRETEAM_TEAM_HOST_READY ").split()[-1]
                for player_id in (2, 3):
                    if player_id == 3:
                        wait_for_host("FIRETEAM_TEAM_MATCH_READY")
                    clients.append(subprocess.Popen(
                        team_command + ["--", "--port", port, "--id", str(player_id)],
                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                    ))
                for player_id, client in zip((2, 3), clients):
                    output, _ = client.communicate(timeout=45)
                    print(output, end="")
                    if client.returncode or f"FIRETEAM_TEAM_CLIENT PASS {player_id}" not in output or "ERROR:" in output:
                        raise RuntimeError("Team client process test failed")
                if host.wait(timeout=30):
                    raise RuntimeError("Team host process test failed")
                output = log_path.read_text()
                print(output, end="")
                if "FIRETEAM_TEAM_HOST PASS" not in output or "ERROR:" in output:
                    raise RuntimeError("Team host did not complete its assertions")
                print("FIRETEAM_THREE_PROCESS PASS")
            finally:
                for process in [*clients, host]:
                    if process.poll() is None:
                        process.terminate()
                        try:
                            process.wait(timeout=5)
                        except subprocess.TimeoutExpired:
                            process.kill()
                            process.wait()


if __name__ == "__main__":
    main()
