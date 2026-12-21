"""Publish docs-only lossless derivatives using Journal's existing hardware artwork.

The linked source WebP stays identical to the capture manifest. The body and its
native cutout only change the visual derivative; no card backdrop is rendered.
"""

from contextlib import contextmanager
from hashlib import sha256
from pathlib import Path
import re
import shutil
import sys

SCREENSHOTS = Path(__file__).resolve().with_name("screenshots")
FILENAME = re.compile(r"[a-z0-9][a-z0-9-]*\.webp\Z")
MODELS = {
    "iPhone 17 Simulator": ("iPhone 17", {(1206, 2622): "portrait", (2622, 1206): "iphone"}),
    "iPad Simulator": ("iPad (A16)", {(2360, 1640): "ipad"}),
    "Pixel 10 Emulator": ("Pixel 10", {(1080, 2424): "android", (2424, 1080): "pixel"}),
    "Pixel Tablet Emulator": ("Pixel Tablet", {(2560, 1600): "tablet"}),
    "Системный хост виджетов · Pixel Tablet Emulator": ("Pixel Tablet", {(2560, 1600): "tablet"}),
}


def capture_housing(entry: dict) -> tuple[str, str, str] | None:
    """Return exact native profile, finish and model; no inferred device substitutes."""
    if entry.get("kind") != "device-capture":
        return None
    device = MODELS.get(entry.get("platform"))
    if device is None:
        return None
    model, profiles = device
    profile = profiles.get((entry.get("width"), entry.get("height")))
    if profile is None:
        return None
    dark = entry.get("theme") == "dark"
    if profile in {"portrait", "iphone"}:
        finish = "dark" if dark else "light"
    elif profile == "ipad":
        finish = "blue" if dark else "silver"
    elif profile == "tablet":
        finish = "porcelain"
    else:
        finish = "indigo"
    return profile, finish, model


@contextmanager
def screenshot_renderer():
    # Keep the existing screenshot modules lazy and avoid adding their path to
    # management/validation commands that never build a website.
    sys.path.insert(0, str(SCREENSHOTS))
    try:
        from app_frame import render
        from PIL import Image

        if Path(sys.modules["app_frame"].__file__).resolve().parent != SCREENSHOTS:
            raise RuntimeError("Unexpected Journal screenshot renderer module")
        yield render, Image
    finally:
        sys.path.pop(0)


def publish_capture_housings(output: Path, manifest: dict) -> dict[str, dict]:
    """Build matching mockups and return article/atlas metadata keyed by source filename."""
    candidates = []
    for entry in manifest["app_frames"] + manifest["widget_frames"]:
        spec = capture_housing(entry)
        if spec is not None:
            candidates.append((entry, *spec))
    if not candidates:
        return {}

    frames = output / "assets" / "mockups"
    frames.mkdir(parents=True, exist_ok=True)
    elements = {}
    android = False
    with screenshot_renderer() as (render, image):
        for entry, profile, finish, model in candidates:
            name = entry["file"]
            if not isinstance(name, str) or not FILENAME.fullmatch(name) or name in elements:
                raise ValueError(f"Invalid frame filename: {name!r}")
            original = output / "assets" / "figures" / name
            original_hash = sha256(original.read_bytes()).hexdigest()
            if original_hash != entry["sha256"]:
                raise ValueError(f"Frame source differs from capture manifest: {name}")
            with image.open(original) as source:
                if source.format != "WEBP" or source.size != (entry["width"], entry["height"]):
                    raise ValueError(f"Unexpected native frame geometry or format: {name}")
                native = source.convert("RGB")
            derivative = render(native, profile, finish)
            if derivative.mode != "RGBA" or derivative.getchannel("A").getextrema() != (0, 255):
                raise ValueError(f"Frame lost its transparent outside area: {name}")
            derivative.save(frames / name, format="WEBP", lossless=True, quality=91, method=3, exact=True)
            elements[name] = {
                "file": name,
                "width": derivative.width,
                "height": derivative.height,
                "model": model,
            }
            android |= profile in {"android", "pixel", "tablet"}
    if android:
        for name in ("NOTICE.txt", "LICENSE.txt"):
            shutil.copyfile(SCREENSHOTS / "frames" / "pixel-10" / name, frames / name)
    return elements
