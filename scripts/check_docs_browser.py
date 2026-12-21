#!/usr/bin/env python3
"""Exercise the built Journal handbook in Chrome without third-party Python packages."""

from __future__ import annotations

import argparse
import base64
from contextlib import contextmanager, suppress
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess
import sys
import tempfile
from threading import Thread
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlsplit
from urllib.request import build_opener, ProxyHandler, Request


PREFIX = "/journal/docs/"
ELEMENT_KEY = "element-6066-11e4-a52e-4f735466cecf"
HTTP = build_opener(ProxyHandler({}))


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def wait_for(predicate, message, seconds=8):
    deadline = time.monotonic() + seconds
    while True:
        value = predicate()
        if value:
            return value
        if time.monotonic() >= deadline:
            raise RuntimeError(message)
        time.sleep(0.10)


@contextmanager
def serve(root):
    """Expose the built handbook alone, using the same subpath it has on Pages."""

    class Handler(SimpleHTTPRequestHandler):
        def __init__(self, *args, **kwargs):
            super().__init__(*args, directory=str(root), **kwargs)

        def send_head(self):
            path = urlsplit(self.path)
            if path.scheme or path.netloc or not path.path.startswith(PREFIX):
                self.send_error(404)
                return None
            self.path = path.path.removeprefix(PREFIX) or "/"
            translated = Path(self.translate_path(self.path)).resolve()
            if not translated.is_relative_to(root):
                self.send_error(404)
                return None
            return super().send_head()

        def list_directory(self, path):
            self.send_error(404)
            return None

        def log_message(self, fmt, *args):
            pass

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            yield f"http://127.0.0.1:{server.server_port}{PREFIX}"
        finally:
            server.shutdown()
            thread.join()


class Driver:
    def __init__(self, endpoint, chrome):
        self.endpoint = endpoint
        chrome_options = {
            "binary": chrome,
            "args": [
                "--headless", "--no-proxy-server", "--no-first-run",
                "--disable-background-networking", "--disable-dev-shm-usage",
            ],
        }
        session = self.request("POST", "/session", {
            "capabilities": {"alwaysMatch": {
                "browserName": "chrome",
                "goog:chromeOptions": chrome_options,
            }}
        })
        self.session = "/session/" + session["sessionId"]

    def request(self, method, path, body=None):
        data = json.dumps(body).encode() if body is not None else None
        request = Request(self.endpoint + path, data=data, method=method,
                          headers={"Content-Type": "application/json"})
        try:
            with HTTP.open(request, timeout=30) as reply:
                return json.load(reply)["value"]
        except HTTPError as error:
            info = json.load(error).get("value", {})
            raise RuntimeError(f"WebDriver {method} {path}: {info.get('message', info)}") from error

    def command(self, method, path, body=None):
        return self.request(method, self.session + path, body)

    def js(self, script, *args):
        return self.command("POST", "/execute/sync", {"script": script, "args": args})

    def cdp(self, command, **params):
        return self.command("POST", "/goog/cdp/execute", {"cmd": command, "params": params})

    def viewport(self, width, height):
        mobile = width < 600
        self.cdp("Emulation.setDeviceMetricsOverride",
                 width=width, height=height, deviceScaleFactor=1, mobile=mobile)
        self.cdp("Emulation.setTouchEmulationEnabled", enabled=mobile)

    def goto(self, url):
        self.command("POST", "/url", {"url": url})

    def url(self):
        return self.command("GET", "/url")

    def element(self, selector):
        return self.command("POST", "/element", {"using": "css selector", "value": selector})[ELEMENT_KEY]

    def click(self, selector):
        self.command("POST", f"/element/{self.element(selector)}/click", {})

    def press(self, selector, text):
        self.command("POST", f"/element/{self.element(selector)}/value", {"text": text})

    def screenshot(self, path):
        path.write_bytes(base64.b64decode(self.command("GET", "/screenshot"), validate=True))

    def close(self):
        self.command("DELETE", "")


@contextmanager
def driver_service(executable):
    # ChromeDriver has no way to expose an ephemeral port to the HTTP client.
    with socket.socket() as reservation:
        reservation.bind(("127.0.0.1", 0))
        port = reservation.getsockname()[1]
    endpoint = f"http://127.0.0.1:{port}"

    with tempfile.TemporaryFile() as logs:
        process = subprocess.Popen([executable, f"--port={port}", "--allowed-ips=127.0.0.1"],
                                   stdout=logs, stderr=subprocess.STDOUT)

        def ready():
            require(process.poll() is None, "ChromeDriver exited before startup")
            try:
                with HTTP.open(endpoint + "/status", timeout=1) as status:
                    return json.load(status)["value"]["ready"]
            except URLError:
                return False

        try:
            wait_for(ready, "ChromeDriver did not accept loopback connections")
            yield endpoint
        except Exception:
            logs.seek(0)
            print(logs.read().decode(errors="replace").strip(), file=sys.stderr)
            raise
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


@contextmanager
def browser(endpoint, chrome, shots, *, javascript=True):
    driver = Driver(endpoint, chrome)
    try:
        # Keep screenshots deterministic and also exercise the reduced-motion mode.
        driver.cdp("Emulation.setEmulatedMedia", features=[
            {"name": "prefers-color-scheme", "value": "light"},
            {"name": "prefers-reduced-motion", "value": "reduce"},
        ])
        if not javascript:
            driver.cdp("Emulation.setScriptExecutionDisabled", value=True)
        yield driver
    except Exception:
        if shots:
            name = "failure.png" if javascript else "failure-no-javascript.png"
            with suppress(Exception):
                driver.screenshot(shots / name)
        raise
    finally:
        with suppress(Exception):
            driver.close()


def capture(driver, shots, name):
    if shots:
        ready = driver.js("return !document.fonts || document.fonts.status === 'loaded'")
        if not ready:
            wait_for(lambda: driver.js("return document.fonts.status === 'loaded'"),
                     "Handbook fonts did not settle")
        driver.screenshot(shots / name)


def check_size(driver, width, height, page):
    """Check page scroll, not overflow inside code samples or tables."""
    dimensions = driver.js("""
        const doc = document.documentElement;
        return [innerWidth, innerHeight, doc.clientWidth, doc.scrollWidth,
                document.body.scrollWidth, visualViewport.width];
    """)
    window_width, window_height, client, scroll, body, visual = dimensions
    require(window_width == width and window_height == height and abs(visual - client) <= 1,
            f"{page} at {width}x{height}: unexpected browser viewport {dimensions}")
    require(scroll <= client + 1 and body <= client + 1,
            f"{page} at {width}x{height}: horizontal page overflow {dimensions}")


def scrollbar_style(driver):
    return driver.js("""
        const elements = [document.documentElement, document.querySelector('#journal-navigation')];
        return elements.map(element => {
            const style = getComputedStyle(element);
            return [style.scrollbarColor, style.scrollbarWidth];
        });
    """)


def check_scrollbars(driver, light, dark):
    native = ["auto", "auto"]
    require(light == [native, ["rgb(100, 113, 157) rgba(0, 0, 0, 0)", "thin"]] and
            dark == [native, ["rgb(144, 158, 202) rgba(0, 0, 0, 0)", "thin"]],
            f"Viewport must stay native; the sidebar uses a thin tonal thumb: {light}, {dark}")
    require(driver.js("""
        const rail = document.querySelector('#journal-navigation');
        const groups = Array.from(rail.querySelectorAll('details'));
        const open = groups.map(group => group.open);
        for (const group of groups) group.open = true;
        rail.scrollTop = 90;
        window.scrollTo(0, 130);
        const didScroll = rail.scrollTop > 0 && window.scrollY > 0;
        groups.forEach((group, index) => { group.open = open[index]; });
        rail.scrollTop = 0;
        window.scrollTo(0, 0);
        return didScroll;
    """), "The page and the sidebar must remain independently scrollable")
    features = [
        {"name": "prefers-color-scheme", "value": "light"},
        {"name": "prefers-reduced-motion", "value": "reduce"},
    ]
    driver.cdp("Emulation.setEmulatedMedia", features=features + [{"name": "forced-colors", "value": "active"}])
    require(scrollbar_style(driver) == [native, native],
            "Forced-colors mode must retain browser scrollbar styling")
    driver.cdp("Emulation.setEmulatedMedia", features=features)
    print("Native viewport, thin themed sidebar and forced-color fallback")




def check_home(driver, base, shots):
    for width, height in ((320, 568), (390, 844), (820, 1180), (1440, 900)):
        driver.viewport(width, height)
        driver.goto(base)
        check_size(driver, width, height, "Home")
        header, hero_top, art_width, rail_visible, rail_right, hero_left, sidebar_current = driver.js("""
            const heading = document.querySelector('main h1');
            const hero = heading.closest('.home-intro').getBoundingClientRect();
            const art = document.querySelector('.home-art');
            const rail = document.querySelector('#journal-navigation');
            return [heading.innerText, hero.top, art.getBoundingClientRect().width,
              rail.getClientRects().length > 0, rail.getBoundingClientRect().right, hero.left,
              !!rail.querySelector('a[aria-current="page"]')];
        """)
        require("Journal" in header and 0 <= hero_top < height and art_width > 100,
                f"Home at {width}: visible heading and opening illustration required")
        require(rail_visible == (width > 800) and (not rail_visible or rail_right < hero_left)
                and sidebar_current, f"Home at {width}: section menu must sit beside the cover on wide screens")
        cover = wait_for(lambda: driver.js("""
            const art = document.querySelector('.home-art');
            return art.complete && art.naturalWidth > 0 ? art.currentSrc : '';
        """), f"Home at {width}: the opening illustration did not load")
        require(cover.startswith(base), f"Home at {width}: illustration is not served locally")
        with HTTP.open(cover, timeout=5) as response:
            require(response.headers.get_content_type() == "image/svg+xml" and bool(response.read(256)),
                    "Opening illustration did not return an SVG")
        require(driver.js("""
            const logo = document.querySelector('.brand img');
            const favicon = document.querySelector('link[rel="icon"]');
            return logo.complete && logo.naturalWidth > 0 && logo.currentSrc === favicon.href
                && favicon.type === 'image/svg+xml';
        """), f"Home at {width}: header and tab must use the same local SVG icon")
        if width == 390:
            require(scrollbar_style(driver) == [["auto", "auto"]] * 2,
                    "Touch viewport must retain its native scrollbar")
            capture(driver, shots, "journal-mobile-light.png")
    capture(driver, shots, "journal-desktop-light.png")
    print("Home cover and viewport: 320×568, 390×844, 820×1180, 1440×900")


def check_controls(driver, base, shots):
    theme = "[data-theme-toggle]"
    search = "[data-search]"
    result = "[data-results]:not([hidden]) a"
    light = driver.js("return getComputedStyle(document.documentElement).backgroundColor")
    light_scrollbar = scrollbar_style(driver)
    require(driver.js("return matchMedia('(prefers-reduced-motion: reduce)').matches && "
                      "getComputedStyle(document.documentElement).scrollBehavior === 'auto' && "
                      "getComputedStyle(document.querySelector('.primary-button')).transitionDuration === '0s'"),
            "Reduced motion leaves smooth scrolling or button transitions active")
    driver.click(theme)
    require(driver.js("return document.documentElement.dataset.theme === 'dark' && "
                      "document.querySelector('[data-theme-toggle]').getAttribute('aria-pressed') === 'true'"),
            "Theme toggle did not enable dark mode")
    require(driver.js("return getComputedStyle(document.documentElement).backgroundColor") != light,
            "Dark mode did not change the page surface")
    driver.goto(base)
    require(driver.js("return document.documentElement.dataset.theme === 'dark'"),
            "Theme did not survive reopening the page")
    capture(driver, shots, "journal-desktop-dark.png")
    check_scrollbars(driver, light_scrollbar, scrollbar_style(driver))
    driver.click(theme)
    require(driver.js("return document.documentElement.dataset.theme === 'light'"),
            "Theme toggle could not restore light mode")

    driver.click(search)
    driver.press(search, "расписание")
    href = wait_for(lambda: driver.js(
        "return document.querySelector(arguments[0])?.href || ''", result), "No search results for «расписание»")
    require(href.startswith(base) and href != base, f"Search returned an unusable article URL: {href}")
    driver.press(search, "\ue015")  # ArrowDown
    require(driver.js("return document.activeElement.matches(arguments[0])", result),
            "ArrowDown did not focus a search result")
    driver.press(result, "\ue00c")  # Escape
    require(driver.js("return document.querySelector('[data-results]').hidden && "
                      "document.activeElement.matches('[data-search]')"),
            "Escape did not close search and return focus")
    driver.press(search, "\ue003")  # Backspace triggers input again.
    wait_for(lambda: driver.js("return !!document.querySelector(arguments[0])", result),
             "Search did not reopen after editing its query")
    driver.press(search, "\ue007")  # Enter follows the best result.
    require(driver.url().startswith(base) and driver.url() != base and
            driver.js("return !!document.querySelector('main h1')"), "Search result did not navigate to an article")
    for width, height in ((320, 568), (390, 844), (820, 1180), (1440, 900)):
        driver.viewport(width, height)
        check_size(driver, width, height, "Search result")

    driver.goto(base)
    driver.click("#journal-navigation a[href^='user/']")
    require(driver.url().startswith(base + "user/") and driver.js("return !!document.querySelector('main h1')"),
            "Desktop sidebar link failed to open the user guide")
    driver.viewport(1440, 900)
    driver.goto(base)
    section = '#journal-navigation details[data-section="engineering"]'
    toggle = section + " > summary"
    require(driver.js("""
        const rail = document.querySelector('#journal-navigation');
        const first = rail.querySelector('details[data-section="user"]');
        const target = document.querySelector(arguments[0]);
        return first?.open && !target?.open && rail.querySelector('a[aria-current="page"]')?.textContent === 'Главная';
    """, section), "Home should initially show user guides and keep other groups compact")
    driver.press(toggle, "\ue007")  # Native summary activates with Enter.
    require(driver.js("return document.querySelector(arguments[0]).open", section),
            "Keyboard could not expand the engineering section")
    driver.click(section + " a[href^='engineering/']")
    require(driver.url().startswith(base + "engineering/") and driver.js("""
        const current = document.querySelector('#journal-navigation a[aria-current="page"]');
        return current?.closest('details[data-section="engineering"]')?.open === true;
    """), "The current engineering route must automatically open its section")

    driver.viewport(390, 844)
    driver.goto(base)
    menu = "[data-menu-toggle]"
    driver.click(menu)
    require(driver.js("return document.querySelector(arguments[0]).getAttribute('aria-expanded') === 'true' && "
                      "document.activeElement.closest('#journal-navigation') !== null", menu),
            "Mobile navigation did not open and focus the sidebar")
    driver.press("#journal-navigation a", "\ue00c")  # Escape
    require(driver.js("return document.querySelector(arguments[0]).getAttribute('aria-expanded') === 'false' && "
                      "document.activeElement.matches(arguments[0])", menu), "Mobile sidebar did not close on Escape")
    driver.click(menu)
    driver.click("#journal-navigation a[href^='user/']")
    require(driver.url().startswith(base + "user/"), "Mobile sidebar link did not navigate")
    driver.goto(base + "reference/screen-atlas/")
    reading_position = driver.js("window.scrollTo(0, 1000); return window.scrollY;")
    require(reading_position >= 500, "Reading-position fixture must start within a long article")
    for close_with_escape in (True, False):
        driver.click(menu)
        if close_with_escape:
            driver.press("#journal-navigation a", "\ue00c")
        else:
            driver.click(menu)
        require(driver.js("return Math.abs(window.scrollY - arguments[0]) <= 1 && "
                          "document.activeElement.matches(arguments[1])", reading_position, menu),
                "Closing the mobile sidebar must return readers to their previous location")

    print("Search + keyboard, retained light/dark theme, reduced motion, section navigation")


def check_graph_gestures(driver):
    canvas = "[data-graph-canvas]"
    toggle = "[data-graph-gestures]"

    def stage_center():
        return driver.js("""
            const canvas = document.querySelector(arguments[0]);
            canvas.scrollIntoView({block:'center', behavior:'instant'});
            const rect = canvas.getBoundingClientRect();
            return [Math.round(rect.left + rect.width/2), Math.round(rect.top + rect.height/2)];
        """, canvas)

    def click(selector):
        # Wait for the browser's native fling to finish before scrolling a toolbar
        # button into the viewport; it can otherwise move under the sticky header.
        previous_y, still_frames = None, 0

        def settled():
            nonlocal previous_y, still_frames
            y = driver.js("return window.scrollY")
            still_frames = still_frames + 1 if y == previous_y else 0
            previous_y = y
            return still_frames >= 3

        wait_for(settled, "Page scroll did not settle before using the graph toolbar")
        driver.js("document.querySelector(arguments[0]).scrollIntoView({block:'center', behavior:'instant'})",
                  selector)
        driver.click(selector)

    def state():
        return driver.js("""
            return [window.scrollY, document.querySelector('[data-graph-zoom-value]').textContent];
        """)

    def wheel(x, y, dy, modifiers=0):
        driver.cdp("Input.dispatchMouseEvent", type="mouseWheel", x=x, y=y,
                   deltaX=0, deltaY=dy, modifiers=modifiers)

    def touch(points, kind):
        driver.cdp("Input.dispatchTouchEvent", type=kind, touchPoints=[
            {"x": x, "y": y, "id": index} for index, (x, y) in enumerate(points)
        ])

    def swipe(x, y):
        touch([(x, y)], "touchStart")
        for delta in (24, 48, 72, 96):
            touch([(x, y - delta)], "touchMove")
        touch([], "touchEnd")

    # A real click makes the canvas the focused element, as it does when a map node is selected.
    click("[data-graph-center]")
    x, y = stage_center()
    for kind in ("mousePressed", "mouseReleased"):
        driver.cdp("Input.dispatchMouseEvent", type=kind, x=x, y=y, button="left", clickCount=1)
    require(driver.js("return document.activeElement.matches(arguments[0])", canvas),
            "Desktop gesture test did not focus the graph canvas")
    y0, zoom0 = state()
    wheel(x, y, 122)
    wait_for(lambda: state()[0] > y0 + 10, "A focused graph swallowed normal desktop scrolling")
    require(state()[1] == zoom0, "A normal scroll changed desktop graph zoom")

    click(toggle)
    click("[data-graph-fit]")
    x, y = stage_center()
    y0, _ = state()
    wheel(x, y, -150, modifiers=2)
    wait_for(lambda: int(state()[1][:-1]) > 100, "Ctrl+wheel did not zoom in graph mode")
    require(abs(state()[0] - y0) <= 1, "Graph zoom scrolled the page")
    driver.press(canvas, "")
    require(driver.js("""
        const toggle = document.querySelector(arguments[0]);
        return toggle.getAttribute("aria-pressed") === "false" && document.activeElement === toggle;
    """, toggle), "Escape did not leave graph mode and return focus to its toggle")

    driver.viewport(390, 844)
    x, y = stage_center()
    y0, zoom0 = state()
    swipe(x, y)
    wait_for(lambda: state()[0] > y0 + 20, "A phone-size touch swipe over the graph did not scroll the page")
    require(state()[1] == zoom0, "A normal touch swipe changed graph zoom")

    click(toggle)
    click("[data-graph-fit]")
    x, y = stage_center()
    y0, _ = state()
    before = driver.js("return document.querySelector(arguments[0]).toDataURL()", canvas)
    swipe(x, y)
    wait_for(lambda: driver.js("return document.querySelector(arguments[0]).toDataURL() !== arguments[1]",
                               canvas, before), "Touch drag did not move the graph in gesture mode")
    require(abs(state()[0] - y0) <= 1 and state()[1] == "100%", "Touch drag scrolled or zoomed the page")
    touch([(x - 24, y), (x + 24, y)], "touchStart")
    for delta in (32, 40, 52):
        touch([(x - delta, y), (x + delta, y)], "touchMove")
    touch([], "touchEnd")
    wait_for(lambda: int(state()[1][:-1]) > 100, "Touch pinch did not zoom in graph mode")
    require(abs(state()[0] - y0) <= 1, "Touch pinch scrolled the page")

    click(toggle)
    x, y = stage_center()
    y0, zoom0 = state()
    swipe(x, y)
    wait_for(lambda: state()[0] > y0 + 20, "Turning off graph mode did not restore native scrolling")
    require(state()[1] == zoom0, "Turning off graph mode did not preserve the camera")
    print("Graphify wheel and touch scrolling, opt-in pan/pinch, Escape and camera retention")


def check_atlas_and_graph(driver, base, shots):
    driver.viewport(390, 844)
    driver.goto(base)
    driver.click(".home-intro .secondary-button")
    require(driver.url().startswith(base + "reference/screen-atlas/"), "Home did not open the screen atlas")
    check_size(driver, 390, 844, "Screen atlas")
    require(driver.js("""
        const app = document.querySelectorAll('#atlas-app-frames figure');
        const widgets = document.querySelectorAll('#atlas-widget-frames figure');
        return app.length >= 30 && widgets.length >= 10 &&
          [...app, ...widgets].every(frame => {
            const img = frame.querySelector('img');
            if (!img || img.loading !== 'lazy' || !frame.querySelector('figcaption strong').textContent) return false;
            const source = new URL(img.parentElement.href), preview = new URL(img.src);
            if (!source.pathname.includes('/assets/figures/') || source.origin !== preview.origin) return false;
            return frame.hasAttribute('data-device-housing')
              ? preview.pathname.includes('/assets/mockups/') &&
                source.pathname.split('/').pop() === preview.pathname.split('/').pop()
              : source.href === preview.href;
          });
    """), "The atlas lacks local full-size, captioned and lazy-loaded captures")
    driver.click('.atlas-jump a[href="#atlas-app-frames"]')
    require(wait_for(lambda: driver.js("""
        const img = document.querySelector('#atlas-app-frames img');
        return img.complete && img.naturalWidth > 0;
    """), "Atlas preview did not load"), "Atlas preview is missing")
    require(driver.js("""
        const frame = document.querySelector('#atlas-app-frames [data-device-housing="iPhone 17"] a');
        const image = frame.querySelector('img');
        const look = getComputedStyle(frame);
        const sample = document.createElement('canvas');
        sample.width = sample.height = 120;
        const ink = sample.getContext('2d');
        ink.drawImage(image, 0, 0, 120, 120);
        const cornerTransparent = ink.getImageData(0, 0, 1, 1).data[3] === 0;
        const screenOpaque = ink.getImageData(60, 60, 1, 1).data[3] === 255;
        return look.backgroundColor === 'rgba(0, 0, 0, 0)' &&
          look.borderTopWidth === '0px' && cornerTransparent && screenOpaque &&
          Math.abs(image.width / image.height - image.naturalWidth / image.naturalHeight) < 0.02;
    """), "Use the actual transparent iPhone mockup, not CSS borders or a backed card")
    capture(driver, shots, "journal-atlas-mobile.png")

    driver.goto(base + "reference/repository-map/")
    check_size(driver, 390, 844, "Dependency graph")
    require(driver.js(r"""
        const panel = document.querySelector('.repo-structure');
        const cards = panel?.querySelectorAll('.repo-card');
        const links = Array.from(panel?.querySelectorAll('a[href]') || []);
        return cards?.length >= 7 && links.some(a => /\/tree\/[a-f0-9]{40}\/lib$/.test(a.pathname)) &&
            links.some(a => /\/blob\/[a-f0-9]{40}\/README\.md$/.test(a.pathname)) &&
            document.querySelector('.repo-jump a[href="#graphify-title"]');
    """), "Live structure must expose pinned folders, root files and a separate Graphify jump")

    require(driver.js("return !!document.querySelector('.dependency-graph svg')"), "Dependency graph SVG missing")
    driver.click(".graph-layer summary")
    driver.click(".graph-layer[open] .graph-file summary")
    require(driver.js("""
        const file = document.querySelector('.graph-file[open]');
        return !!file && !!document.querySelector('.dependency-graph a[href*="/blob/"]');
    """), "Dependency graph details did not disclose source links")
    check_size(driver, 390, 844, "Expanded dependency graph")
    driver.viewport(1440, 900)
    driver.js("document.querySelector('.dependency-graph').scrollIntoView()")
    capture(driver, shots, "journal-graph-desktop.png")
    driver.goto(base + "reference/repository-map/#graphify-title")
    driver.click("[data-graph-start]")
    require(wait_for(lambda: driver.js("""
        const panel = document.querySelector('[data-graph-map]');
        const legend = panel?.querySelector('[data-graph-legend]');
        const canvas = panel?.querySelector('canvas');
        if (!panel || panel.hidden || !legend || legend.children.length < 4 || canvas?.dataset.layout !== 'ready') return false;
        const alpha = canvas.getContext('2d').getImageData(0, 0, canvas.width, canvas.height).data;
        return alpha.some((value, index) => index % 4 === 3 && value > 0) &&
          !document.querySelector('[data-graph-view]').hidden;
    """), "Full Graphify map and explorer did not load"), "Full graph unavailable")
    driver.js("document.querySelector('.graphify-map').scrollIntoView()")
    require(driver.js("""
        const map = document.querySelector('.graphify-map');
        const stage = document.querySelector('.graphify-stage');
        const chip = document.querySelector('[data-graph-zoom-value]');
        return [map, stage].every(el => getComputedStyle(el).backgroundColor === 'rgba(0, 0, 0, 0)' &&
          getComputedStyle(el).backgroundImage === 'none') &&
          getComputedStyle(chip).backgroundColor !== 'rgba(0, 0, 0, 0)' &&
          Number.parseFloat(getComputedStyle(chip).borderTopLeftRadius) >= 20;
    """), "Graph must be transparent and the zoom value must be a tonal chip")
    capture(driver, shots, "journal-full-graphify.png")
    driver.click("[data-graph-zoom-in]")
    require(wait_for(lambda: driver.js("""
        return Number.parseInt(document.querySelector('[data-graph-zoom-value]').textContent) > 100;
    """), "Graphify zoom did not change"), "Graph zoom control failed")
    driver.click("[data-graph-fit]")
    require(wait_for(lambda: driver.js("""
        return document.querySelector('[data-graph-zoom-value]').textContent === '100%';
    """), "Graphify did not reset to fit"), "Graph fit control failed")

    driver.click("[data-graph-search]")
    driver.press("[data-graph-search]", "lib/main.dart")
    require(driver.js("""
        const options = document.querySelector('[data-graph-select]').options;
        return Array.from(options).some(option => option.value === 'file:lib/main.dart');
    """), "Graphify search did not return the application entry file")
    check_graph_gestures(driver)
    driver.viewport(390, 844)
    check_size(driver, 390, 844, "Full Graphify explorer")
    print("Frameless atlas, Dart dependency graph and full Graphify")

def check_all_pages(driver, base):
    """Inspect every handbook route, not only the sample articles."""
    driver.goto(base)
    routes = driver.js("""
        const links = [...document.querySelectorAll('#journal-navigation a')];
        return [...new Set(links.map(link => link.href))];
    """)
    require(len(routes) >= 20 and all(route.startswith(base) for route in routes),
            f"Handbook sidebar must expose all pages: {len(routes)} routes")
    for width, height in ((320, 568), (390, 844), (820, 1180), (1440, 900)):
        driver.viewport(width, height)
        for route in routes:
            driver.goto(route)
            check_size(driver, width, height, route[len(base):] or "Home")
            require(driver.js("""
                const main = document.querySelector('main');
                const active = document.querySelectorAll('#journal-navigation [aria-current="page"]');
                const title = main?.querySelector('h1');
                const href = active.length === 1 ? new URL(active[0].href) : null;
                return !!title?.textContent.trim() && href?.pathname === location.pathname &&
                  (!active[0].closest('details') || active[0].closest('details').open) &&
                  [...main.querySelectorAll('img')].every(img =>
                    !img.complete || img.naturalWidth > 0) &&
                  [...document.querySelectorAll('#journal-navigation a')].length === arguments[0];
            """, len(routes)), f"{route}: title, navigation or visible image is inconsistent")
    print(f"All {len(routes)} handbook routes: valid layout, active section and visible images at four widths")


def check_without_javascript(driver, base):
    driver.viewport(390, 844)
    driver.goto(base)
    require(driver.js("return !document.documentElement.classList.contains('js')"),
            "No-JavaScript check unexpectedly ran the page script")
    check_size(driver, 390, 844, "Home without JavaScript")
    driver.click("a.menu-fallback")
    require(urlsplit(driver.url()).fragment == "journal-navigation",
            "Mobile no-JavaScript menu does not reach section links")
    driver.click("#journal-navigation a[href^='user/']")
    require(driver.url().startswith(base + "user/") and driver.js("return !!document.querySelector('main h1')"),
            "The user guide is unreachable without JavaScript")
    check_size(driver, 390, 844, "User guide without JavaScript")
    print("Mobile home menu and article navigation work without JavaScript")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", type=Path, required=True, help="directory containing the built index.html")
    parser.add_argument("--screenshot-dir", type=Path, help="optional directory for the three viewport captures")
    parser.add_argument("--chrome", default=shutil.which("google-chrome") or shutil.which("chromium"))
    driver_dir = os.environ.get("CHROMEWEBDRIVER")
    parser.add_argument("--chromedriver", default=shutil.which("chromedriver") or
                        (str(Path(driver_dir) / "chromedriver") if driver_dir else None))
    args = parser.parse_args()
    require(args.chrome and args.chromedriver, "Install Chrome and matching ChromeDriver, or pass their paths")
    site = args.site.resolve()
    require((site / "index.html").is_file(), f"Build the handbook before running the browser check: {site}")
    if args.screenshot_dir:
        args.screenshot_dir.mkdir(parents=True, exist_ok=True)
    with serve(site) as base, driver_service(args.chromedriver) as endpoint:
        with browser(endpoint, args.chrome, args.screenshot_dir) as driver:
            check_home(driver, base, args.screenshot_dir)
            check_controls(driver, base, args.screenshot_dir)
            check_atlas_and_graph(driver, base, args.screenshot_dir)
            check_all_pages(driver, base)
        with browser(endpoint, args.chrome, args.screenshot_dir, javascript=False) as driver:
            check_without_javascript(driver, base)


if __name__ == "__main__":
    try:
        main()
    except (OSError, RuntimeError) as error:
        sys.exit(f"Browser check failed: {error}")
