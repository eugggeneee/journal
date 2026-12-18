"""Create a model-matched derivative from one already-sealed native app screenshot.

This is an offline transform. It checks the selected original and device against
the supplied seal; keep seals from your trusted capture run or verified archive.
It never updates the original, its manifest, or the published gallery.
"""

import argparse
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import re
import stat
from tempfile import NamedTemporaryFile

from PIL import Image, ImageDraw

import landscape
import mockups
import pixel_frames
import pixel_tablet
from functools import lru_cache
from app_capture import ANDROID, ANDROID_WIDE, LIMIT, SIZES, identity
from gallery_spec import FINISHES as IPHONE_FINISHES
from landscape_spec import IPAD_FINISHES, SCENES as LANDSCAPE_SCENES

DIGEST = re.compile(r"[0-9a-f]{64}")
APP_SCREEN = re.compile(r"(light|dark)/([a-zA-Z0-9-]+)\.png")
FINISHES = {
    "portrait": IPHONE_FINISHES,
    "iphone": IPHONE_FINISHES,
    "ipad": tuple(IPAD_FINISHES),
    "android": tuple(pixel_frames.FINISHES),
    "pixel": tuple(pixel_frames.FINISHES),
    "tablet": pixel_tablet.FINISHES,
}
DEVICE_MODELS = {
    "portrait": ("iPhone 17", "iOS Simulator"),
    "iphone": ("iPhone 17", "iOS Simulator"),
    "ipad": ("iPad (A16)", "iOS Simulator"),
    "android": ("Pixel 10", "Android Emulator"),
    "pixel": ("Pixel 10", "Android Emulator"),
    "tablet": ("Pixel Tablet", "Android Emulator"),
}


def read_regular(root, name, limit):
    path = root / name
    parts = Path(name).parts
    parent = root
    for part in parts[:-1]:
        parent /= part
        if not stat.S_ISDIR(parent.lstat().st_mode):
            raise ValueError(f"Forbidden linked or non-directory path: {name}")
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or not 0 < info.st_size <= limit:
        raise ValueError(f"Forbidden or oversized file: {name}")
    with path.open("rb") as file:
        data = file.read(limit + 1)
    if not 0 < len(data) <= limit:
        raise ValueError(f"Forbidden or oversized file: {name}")
    return data


def verified_file(root, name, files, limit):
    value = files.get(name, "")
    if not isinstance(value, str) or not DIGEST.fullmatch(value):
        raise ValueError(f"No sealed SHA-256 for {name}")
    data = read_regular(root, name, limit)
    if sha256(data).hexdigest() != value:
        raise ValueError(f"SHA-256 mismatch: {name}")
    return data


def verify_device(profile, data):
    model, environment = DEVICE_MODELS[profile]
    names = (model, "Google Pixel 10") if profile == "android" else (model,)
    if data.get("model") not in names or data.get("environment") != environment:
        raise ValueError("No matching verified model frame")
    width, height = SIZES[profile]
    geometry = (data.get("width", width), data.get("height", height))
    if geometry != (width, height):
        raise ValueError("Sealed device has incompatible geometry")
    if profile == "tablet":
        if data.get("profile") != "pixel_tablet" or data.get("api") != "36" or data.get("avd") != "Journal_PixelTablet_AppScreens":
            raise ValueError("No matching Pixel Tablet AVD identity")
    elif profile in ("android","pixel"):
        if (data.get("profile") != "pixel_10" or data.get("os") != "16" or
                data.get("api") != "36" or not data.get("fingerprint") or
                data.get("avd") != "Journal_Pixel10_AppScreens" or
                (data.get("width"), data.get("height")) != (width, height)):
            raise ValueError("No matching Pixel 10 AVD identity")
    elif data.get("os") != "26.2":
        raise ValueError("Only validated iOS 26.2 simulator geometry is supported")
    if profile in ("iphone", "ipad") and (
        data.get("orientation") != "landscapeRight" or
        (data.get("width"), data.get("height")) != (width, height)
    ):
        raise ValueError("Expected a validated landscapeRight display")
    if profile in ANDROID_WIDE and data.get("orientation") != "landscape":
        raise ValueError("Expected Android landscape display")
    if profile in ("portrait", "android") and data.get("orientation", "portrait") != "portrait":
        raise ValueError("Expected a portrait display")


def verified_original(manifest, raw):
    root = manifest.parent
    if manifest.name != "capture.json" or root.is_symlink() or not root.is_dir():
        raise ValueError("Provide the original platform shard's capture.json")
    try:
        name = raw.relative_to(root).as_posix()
    except ValueError as exc:
        raise ValueError("Choose a raw PNG inside the same sealed shard") from exc
    scene = APP_SCREEN.fullmatch(name)
    if not scene:
        raise ValueError("Expected a normal app frame path: light|dark/<scene>.png")
    manifest_bytes = read_regular(root, manifest.name, 131072)
    meta = json.loads(manifest_bytes)
    if not isinstance(meta, dict):
        raise ValueError("Invalid app capture manifest")
    profile = meta.get("profile")
    scope = meta.get("scope")
    common = identity(meta["tag"], meta["source"], meta["recipe"], meta["releaseKey"], profile,
                      scope == "smoke")
    if any(meta.get(k) != v for k, v in common.items()):
        raise ValueError("Unsupported screenshot seal")
    if scope == "smoke" and (profile not in ("portrait", "android") or name != "light/home-default.png"):
        raise ValueError("Scene is outside the verified smoke profile")
    if profile in ("iphone", "ipad", *ANDROID_WIDE) and scene[2] not in LANDSCAPE_SCENES:
        raise ValueError("Scene is outside the verified landscape profile")
    files = meta["files"]
    if not isinstance(files, dict):
        raise ValueError("Invalid sealed SHA-256 inventory")
    device_bytes = verified_file(root, "device.json", files, 32768)
    device = json.loads(device_bytes)
    if not isinstance(device, dict) or device != meta["device"]:
        raise ValueError("Sealed device and its receipt disagree")
    verify_device(profile, device)
    raw_bytes = verified_file(root, name, files, LIMIT)
    if profile in ANDROID:
        proof = json.loads(verified_file(root, "proof.json", files, 131072))
        if (not isinstance(proof, dict) or not isinstance(proof.get("files"), dict) or
                proof.get("tag") != meta["tag"] or proof.get("sourceSHA") != meta["source"] or
                proof.get("recipeSHA") != meta["recipe"] or proof.get("profile") != scope or
                proof.get("method") != "adb exec-out screencap -p" or
                proof.get("deviceSHA256") != sha256(device_bytes).hexdigest() or
                proof.get("files", {}).get(name) != files[name]):
            raise ValueError("Native Android receipt does not match the selected original")
    with Image.open(BytesIO(raw_bytes)) as im:
        if im.format != "PNG" or im.size != SIZES[profile] or getattr(im, "n_frames", 1) != 1:
            raise ValueError("Wrong native PNG geometry or format")
        im.verify()
    with Image.open(BytesIO(raw_bytes)) as im:
        native = im.convert("RGB")
    provenance = {
        "tag": meta["tag"],
        "source": meta["source"],
        "profile": profile,
        "model": device["model"],
        "scene": name,
        "sourceSHA256": files[name],
        "manifestSHA256": sha256(manifest_bytes).hexdigest(),
    }
    return native, profile, provenance


@lru_cache(maxsize=1)
def pixel_shells():
    return dict(pixel_frames.render())


@lru_cache(maxsize=1)
def pixel_mask():
    # Pixel 10 finishes all share the original alpha channel.
    housing = pixel_shells()["indigo"]
    left, top, width, height = pixel_frames.DISPLAY
    # Use the connected interior cutout, not every transparent pixel in the
    # shell. Pixels outside the rounded glass remain transparent; the sealed
    # screenshot is pasted at exactly 1:1, including its stock status/nav bars.
    open_mask = housing.getchannel("A").point(lambda a: 255 if a < 128 else 0)
    ImageDraw.floodfill(open_mask, (left + width // 2, top + height // 2), 128)
    open_mask = open_mask.point(lambda a: 255 if a == 128 else 0)
    if open_mask.getbbox() != (left, top, left + width, top + height):
        raise ValueError("The Pixel 10 housing has a different screen cutout")
    return open_mask


def pixel_framed(native, finish):
    left, top, width, height = pixel_frames.DISPLAY
    if native.size != (width,height) or finish not in pixel_shells():
        raise ValueError("Invalid Pixel 10 finish or geometry")
    housing = pixel_shells()[finish]
    open_mask = pixel_mask()
    display = Image.new("RGBA", housing.size)
    display.paste(native, (left, top))
    display.putalpha(open_mask)
    return Image.alpha_composite(display, housing)


def render(native, profile, finish):
    if finish not in FINISHES[profile]:
        raise ValueError(f"Known finishes for {DEVICE_MODELS[profile][0]}: {', '.join(FINISHES[profile])}")
    if profile == "android":
        return pixel_framed(native, finish)
    if profile == "tablet":
        return pixel_tablet.framed(native, finish)
    if profile == "pixel":
        return pixel_framed(native.transpose(Image.Transpose.ROTATE_270), finish).transpose(Image.Transpose.ROTATE_90)
    if profile == "portrait":
        return mockups.framed(native, finish)
    return landscape.framed(native, profile, IPAD_FINISHES[finish] if profile == "ipad" else finish)


def export(manifest, raw, finish, out):
    manifest, raw, out = (Path(os.path.abspath(p)) for p in (manifest, raw, out))
    if out.suffix != ".png" or not out.parent.is_dir():
        raise ValueError("Set --out to a new .png in an existing output directory")
    if out.resolve().is_relative_to(manifest.parent.resolve()):
        raise ValueError("Write derivatives outside the sealed originals folder")
    if os.path.lexists(out):
        raise FileExistsError(out)
    native, model, proof = verified_original(manifest, raw)
    image = render(native, model, finish)
    # Link the completed temp file atomically, never overwriting an existing
    # derivative even if a concurrent invocation reaches --out first.
    with NamedTemporaryFile(dir=out.parent, suffix=".png") as tmp:
        image.save(tmp, format="PNG", compress_level=6)
        tmp.flush()
        tmp.seek(0)
        proof.update(finish=finish, derivedSize=list(image.size), derivedSHA256=sha256(tmp.read()).hexdigest())
        os.link(tmp.name, out)
    return proof


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, required=True, help="capture.json in a verified platform shard")
    parser.add_argument("--raw", type=Path, required=True, help="native PNG from that same shard")
    parser.add_argument("--finish", required=True, help="approved model-specific frame finish (not the app theme)")
    parser.add_argument("--out", type=Path, required=True, help="new PNG path outside the original shard")
    args = parser.parse_args()
    try:
        proof = export(args.manifest, args.raw, args.finish, args.out)
    except (OSError, KeyError, TypeError, ValueError) as exc:
        parser.exit(1, f"Frame rejected: {exc}\n")
    print(json.dumps(proof, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
