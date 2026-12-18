"""Model-matched derivatives never mutate or publish the sealed originals."""
from hashlib import sha256
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest

if not importlib.util.find_spec("PIL"):
    raise unittest.SkipTest("Pillow required for app mockup composition")

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/screenshots"))
import app_frame
from app_capture import SIZES, identity
from landscape_spec import device as landscape_device


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def write_json(path, value):
    path.write_text(json.dumps(value), encoding="utf-8")
    return digest(path)


def synthetic_native(profile, path):
    im = Image.new("RGB", SIZES[profile], (31, 72, 103))
    ImageDraw.Draw(im).rectangle((130, 130, 310, 350), fill=(214, 170, 56))
    im.save(path)


def sealed(tmp, profile, device=None, raw=None):
    if device is None:
        if profile in ("iphone", "ipad"):
            device = landscape_device(profile)
        elif profile == "portrait":
            device = dict(model="iPhone 17", environment="iOS Simulator", os="26.2")
        else:
            width, height = SIZES[profile]
            device = dict(model="Pixel 10", environment="Android Emulator", width=width, height=height,
                          orientation="portrait", os="16", api="36", fingerprint="google/sdk/g86",
                          avd="Journal_Pixel10_AppScreens", profile="pixel_10")
    root = tmp / "sealed"
    mode = root / "dark"
    mode.mkdir(parents=True)
    name = "dark/schedule.png"
    output = root / name
    if raw is None:
        synthetic_native(profile, output)
    else:
        output.write_bytes(raw)
    tag = "v1.1.1-beta.10"
    source, recipe, key = "a"*40, "b"*40, "c"*64
    meta = identity(tag, source, recipe, key, profile, False)
    files = {name: digest(output), "device.json": write_json(root / "device.json", device)}
    if profile == "android":
        proof = dict(tag=tag, sourceSHA=source, recipeSHA=recipe, profile="full",
                     method="adb exec-out screencap -p", deviceSHA256=files["device.json"],
                     files={name: files[name]})
        files["proof.json"] = write_json(root / "proof.json", proof)
    capture = root / "capture.json"
    write_json(capture, dict(**meta, files=files, device=device, sceneCount=1))
    return capture, output


class AppFrameTest(unittest.TestCase):
    def test_derivative_matches_all_four_validated_device_geometries(self):
        for profile, finish, point in [
            ("portrait", "sage", None),
            ("iphone", "dark", None),
            ("ipad", "silver", None),
            ("android", "indigo", (150, 150)),
        ]:
            with self.subTest(profile=profile), tempfile.TemporaryDirectory() as td:
                root = Path(td)
                capture, native = sealed(root, profile)
                before = {p: digest(p) for p in capture.parent.rglob("*") if p.is_file()}
                target = root/"schedule-framed.png"
                proof = app_frame.export(capture, native, finish, target)
                with Image.open(target) as im:
                    width, height = SIZES[profile]
                    self.assertGreater(im.width, width)
                    self.assertGreater(im.height, height)
                    self.assertEqual(im.mode, "RGBA")
                    self.assertEqual(im.getpixel((0, 0))[3], 0)
                    self.assertEqual(im.getpixel((im.width//2, im.height//2)), (31, 72, 103, 255))
                    if point:
                        x, y = point
                        self.assertEqual(im.getpixel((59+x, 55+y)), (214, 170, 56, 255))
                        self.assertEqual(im.getpixel((59, 55))[3], 0)
                        # The center lens is shell art, not screenshot pixels leaked through it.
                        self.assertNotEqual(im.getpixel((600, 124)), (31, 72, 103, 255))
                self.assertEqual(proof["derivedSHA256"], digest(target))
                self.assertEqual(proof["sourceSHA256"], digest(native))
                self.assertEqual(proof["manifestSHA256"], digest(capture))
                self.assertEqual(before, {p: digest(p) for p in capture.parent.rglob("*") if p.is_file()})

    def test_tampered_pixels_and_device_fail_closed(self):
        for target in ("image", "device", "native receipt"):
            with self.subTest(target=target), tempfile.TemporaryDirectory() as td:
                root = Path(td)
                capture, native = sealed(root, "android")
                if target == "image":
                    p = native
                elif target == "device":
                    p = capture.parent/"device.json"
                else:
                    p = capture.parent/"proof.json"
                p.write_bytes(p.read_bytes()+b" ")
                with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                    app_frame.export(capture, native, "indigo", root/"out.png")
                self.assertFalse((root/"out.png").exists())

    def test_wrong_model_orientation_size_and_finish(self):
        errors = [
            ("android", {"model":"Pixel 9", "environment":"Android Emulator"}, "indigo", "model"),
            ("iphone", dict(landscape_device("iphone"), orientation="landscapeLeft"), "light", "landscapeRight"),
            ("portrait", None, "silver", "Known finishes"),
            ("ipad", dict(landscape_device("ipad"), width=1206), "silver", "geometry"),
        ]
        for profile, device, finish, message in errors:
            with self.subTest(profile=profile), tempfile.TemporaryDirectory() as td:
                root = Path(td)
                capture, raw = sealed(root, profile, device)
                with self.assertRaisesRegex(ValueError, message):
                    app_frame.export(capture, raw, finish, root/"out.png")
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            tiny = root/"tiny.png"
            Image.new("RGB", (4, 4)).save(tiny)
            capture, raw = sealed(root, "portrait", raw=tiny.read_bytes())
            with self.assertRaisesRegex(ValueError, "geometry"):
                app_frame.export(capture, raw, "light", root/"out.png")

    def test_no_overwrites_inside_or_outside_the_native_shard(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            capture, raw = sealed(root, "portrait")
            before = digest(raw)
            for out in (raw, raw.parent/"another-frame.png"):
                with self.assertRaisesRegex(ValueError, "outside"):
                    app_frame.export(capture, raw, "light", out)
            occupied = root/"existing.png"
            occupied.write_text("do not overwrite")
            with self.assertRaises(FileExistsError):
                app_frame.export(capture, raw, "light", occupied)
            self.assertEqual(occupied.read_text(), "do not overwrite")
            self.assertEqual(before, digest(raw))

    def test_path_cannot_escape_through_a_symlink_or_be_a_widget_board(self):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            capture, raw = sealed(root, "portrait")
            external = root/"unsealed.png"
            external.write_bytes(raw.read_bytes())
            raw.unlink()
            raw.symlink_to(external)
            with self.assertRaisesRegex(ValueError, "Forbidden"):
                app_frame.export(capture, raw, "light", root/"out.png")
            nested = capture.parent/"widgets/ios/dark"
            nested.mkdir(parents=True)
            with self.assertRaisesRegex(ValueError, "normal app frame"):
                app_frame.export(capture, nested/"schedule.png", "light", root/"out.png")


if __name__ == "__main__":
    unittest.main()
