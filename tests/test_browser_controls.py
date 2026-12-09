"""Play a private round using the original Godot arena on the Laptop profile.

Usage: python tests/test_browser_controls.py http://127.0.0.1:8080
Requires Python Playwright and Chromium. Set CHROME_BIN to use installed Chrome.
"""

import argparse
import os

from playwright.sync_api import sync_playwright


def main():
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("server")
    url = args.parse_args().server
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(
            executable_path=os.environ.get("CHROME_BIN"),
            args=["--use-angle=swiftshader", "--enable-unsafe-swiftshader"],
        )
        page = browser.new_page(viewport={"width": 1366, "height": 768})
        page.set_default_timeout(150000)
        presets = []
        page.on("console", lambda message: presets.append(message.text)
                if "GRAPHICS_PRESET" in message.text else None)
        # Observe authoritative frames. All inputs below use real keyboard events.
        page.add_init_script("""
            if (window === top) {
                window.poses = [];
                window.WebSocket = class extends WebSocket {
                    constructor(...args) {
                        super(...args);
                        let seat;
                        this.addEventListener('message', ({data}) => {
                            const msg = JSON.parse(data);
                            if (msg.type === 'seat') seat = msg.id;
                            if (msg.type === 'frame' && msg.phase === 1 && seat)
                                poses.push(msg.players[seat - 1]);
                        });
                    }
                };
            }
        """)
        page.goto(url)
        page.locator("#graphics").select_option("laptop")
        page.get_by_role("button", name="Create lobby").click()
        page.wait_for_function("document.querySelector('#readiness').textContent.startsWith('1 of 1')")
        assert "GRAPHICS_PRESET: laptop / textured Strike Yard" in presets, presets
        page.locator("#start").click()
        page.wait_for_function("poses.length >= 3")
        arena = page.frames[-1]
        assert arena.url.endswith("/index.html?graphics=laptop")
        arena.wait_for_function("document.activeElement.id === 'canvas'")
        page.context.new_cdp_session(page).send("Emulation.setCPUThrottlingRate", {"rate": 4})
        for key in ["w", "f", "ArrowRight"]:
            page.keyboard.down(key)
        try:
            page.wait_for_function("""
                poses.some(p => p[9] > poses[0][9] &&
                    Math.hypot(p[0] - poses[0][0], p[2] - poses[0][2]) > 50 &&
                    Math.abs(p[3] - poses[0][3]) > 100)
            """, timeout=10000)
        finally:
            for key in ["w", "f", "ArrowRight"]:
                page.keyboard.up(key)
        browser.close()
        print("Textured Laptop profile, keyboard movement, turning and firing passed.")


if __name__ == "__main__":
    main()
