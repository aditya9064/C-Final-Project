"""Play a private round on a running server with WebGL disabled.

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
            executable_path=os.environ.get("CHROME_BIN"), args=["--disable-webgl"]
        )
        page = browser.new_page(viewport={"width": 1366, "height": 768})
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
        page.get_by_role("button", name="Create lobby").click()
        page.wait_for_function("document.querySelector('#readiness').textContent.startsWith('1 of 1')")
        page.locator("#start").click()
        page.wait_for_function("poses.length >= 2")
        arena = page.frame_locator("iframe")
        arena.locator("#canvas").wait_for()
        assert page.frames[-1].url.endswith("/laptop.html")
        page.context.new_cdp_session(page).send("Emulation.setCPUThrottlingRate", {"rate": 4})
        assert page.frames[-1].evaluate("document.activeElement.id === 'canvas'")
        for key in ["w", "f", "ArrowRight"]:
            page.keyboard.down(key)
        try:
            page.wait_for_function("""
                poses.some(p => p[9] > poses[0][9] &&
                    Math.hypot(p[0] - poses[0][0], p[2] - poses[0][2]) > 50 &&
                    Math.abs(p[3] - poses[0][3]) > 100)
            """, timeout=8000)
        finally:
            for key in ["w", "f", "ArrowRight"]:
                page.keyboard.up(key)
        page.keyboard.press("Escape")
        arena.get_by_role("button", name="Resume").click()
        page.keyboard.press("Escape")
        arena.get_by_role("button", name="Leave match").click()
        page.locator("#entry").wait_for(state="visible")
        browser.close()
        print("Automatic laptop mode, keyboard movement, turning, firing and menu controls passed.")


if __name__ == "__main__":
    main()
