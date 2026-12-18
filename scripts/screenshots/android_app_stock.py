"""Optional Pixel 10 stock-display check of the actual published APK, outside the app gallery."""
import argparse
import hashlib
from io import BytesIO
import json
import os
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

from android_app import AVD, PACKAGE, PHYSICAL_DPI, SIZE, check_png, ensure_focus, parse_device, put_json, read, require, sha
from app_release import SHA, TAGS, identify

APK_SHA = re.compile(r"[0-9a-f]{64}")
PACKAGE_PATH = re.compile(r"package:/data/app/[\w./=+~-]+/base\.apk")
REMOTE_XML = "/data/local/tmp/journal-stock-control.xml"
WELCOME = ("Дневник студента", "Расписание, отметки и пропуски")
RELEASE_CERT = "ee7b10435966fb6bfc490dad3a22b906c06ad8d4fe05901e53071e3f516c8677"


class IsolationError(RuntimeError):
    """The actual capture must not continue with a contaminated emulator."""


def archive_digest(apk):
    require(apk.is_file() and 0 < apk.stat().st_size <= 500 * 1024**2, "wrong or missing APK")
    result = hashlib.sha256()
    with apk.open("rb") as file:
        for chunk in iter(lambda: file.read(1024*1024), b""):
            result.update(chunk)
    return result.hexdigest()


def isolated_runner():
    require(os.getenv("GITHUB_ACTIONS") == "true" and os.getenv("RUNNER_ENVIRONMENT") == "github-hosted",
            "stock control is restricted to the disposable hosted emulator")


def unavailable(path, step, exc):
    detail = str(exc).splitlines()[0][:400] if str(exc).strip() else type(exc).__name__
    print(f"Pixel 10 stock APK control not verified ({step}): {detail}", flush=True)
    put_json(path, dict(status="unavailable", step=step, detail=detail))


def acquire(tag, source, out):
    isolated_runner()
    out.mkdir(parents=True, exist_ok=False)
    receipt = out/"download.json"
    try:
        require(SHA.fullmatch(source), "expected exact source SHA")
        channel = next((name for name, fmt in TAGS.items() if fmt.fullmatch(tag)), None)
        require(channel, "unsupported tag")
        release = identify(channel, tag, source)
        apk_name = f"Journal-{tag}-android.apk"
        signed = release["assets"][apk_name]
        subprocess.run(["gh", "release", "download", tag, "--repo", os.environ["GITHUB_REPOSITORY"],
                        "--pattern", apk_name, "--dir", str(out)], timeout=120, check=True)
        apk = out/apk_name
        require(f"sha256:{archive_digest(apk)}" == signed, "published APK digest disagrees with Release API")
        put_json(receipt, dict(status="verified", **release, filename=apk_name, apkSHA256=signed.removeprefix("sha256:")))
    except (OSError, KeyError, TypeError, ValueError, subprocess.SubprocessError) as exc:
        unavailable(receipt, "download", exc)


def verify_release_signer(output):
    """Match the Release workflow's checks for both Android Build Tools output dialects."""
    required = {
        "Number of signers: 1",
        "Verified using v2 scheme (APK Signature Scheme v2): true",
        "Verified using v3 scheme (APK Signature Scheme v3): true",
    }
    require(required <= {line.strip() for line in output.splitlines()}, "published APK v2/v3 or signer count mismatch")
    signers = re.findall(
        r"(?m)^[ 	]*(?:Signer #(\d+)|V\d+\.\d+ Signer:)[ 	]+certificate SHA-256 digest:[ 	]*"
        r"([a-fA-F0-9]{64})[ 	]*$", output
    )
    require(bool(signers) and all(index in ("", "1") for index, _ in signers)
            and {value.lower() for _, value in signers} == {RELEASE_CERT},
            "published Journal signing certificate mismatch")
    return RELEASE_CERT


def stock_density(report):
    """No Android Display Size override may be set for this control."""
    require(report.strip() == f"Physical density: {PHYSICAL_DPI}", "stock density not active")


def launcher_ready(data):
    require(1 < len(data) < 1024 * 1024, "incomplete app accessibility tree")
    root = ET.fromstring(data)
    witnessed = set()
    for node in root.iter("node"):
        if node.get("package") != PACKAGE:
            continue
        bounds = re.fullmatch(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]", node.get("bounds",""))
        if not bounds:
            continue
        x1, y1, x2, y2 = map(int, bounds.groups())
        if not (x1 < x2 <= SIZE[0] and y1 < y2 <= SIZE[1]):
            continue
        title = node.get("text", "") + " " + node.get("content-desc", "")
        for marker in WELCOME:
            if marker in title:
                witnessed.add(marker)
    require(witnessed, "welcome text not present in the visible Journal accessibility tree")
    return sorted(witnessed)


def wait_welcome(adb, shell):
    until = time.monotonic()+50
    while time.monotonic() < until:
        try:
            ensure_focus(shell)
            shell("rm","-f",REMOTE_XML)
            read(*adb, "shell", "uiautomator", "dump", REMOTE_XML, timeout=9)
            xml = subprocess.check_output([*adb,"exec-out","cat",REMOTE_XML],timeout=9)
            return xml, launcher_ready(xml)
        except (OSError, ValueError, ET.ParseError, subprocess.SubprocessError):
            time.sleep(.65)
    raise ValueError("published APK opened but the first app screen was not verified")


def capture(inputs, out):
    isolated_runner()
    out.mkdir(parents=True, exist_ok=False)
    status = out/"status.json"
    try:
        download = json.loads((inputs/"download.json").read_text())
        require(download["status"] == "verified", download.get("detail", "published APK not verified"))
        require(download["tag"] == os.environ["TAG"] and download["sha"] == os.environ["SOURCE_SHA"],
                "download belongs to a different source")
        apk_name = f"Journal-{download['tag']}-android.apk"
        apk = inputs/apk_name
        digest = download["apkSHA256"]
        require(download["filename"] == apk_name and APK_SHA.fullmatch(digest) and
                download["assets"][apk_name] == "sha256:"+digest and archive_digest(apk) == digest,
                "APK receipt or downloaded bytes changed")
        builds = Path(os.environ["ANDROID_HOME"])/"build-tools"
        signers = sorted(builds.glob("*/apksigner"), key=lambda p: tuple(map(int, re.findall(r"\d+",p.parent.name))))
        require(signers, "Android SDK signature verifier unavailable")
        cert = read(str(signers[-1]), "verify", "--verbose", "--print-certs", str(apk), timeout=30)
        signing_certificate = verify_release_signer(cert)
        devices = [line.split()[0] for line in read("adb", "devices").splitlines() if line.strip().endswith("device")]
        require(len(devices)==1 and re.fullmatch(r"emulator-\d+", devices[0]), "not one disposable emulator")
        serial = devices[0]
        adb = ["adb","-s",serial]
        def shell(*args): return read(*adb,"shell",*args,timeout=12)
        name = shell("getprop","ro.boot.qemu.avd_name")
        avd_roots = [Path(os.environ["ANDROID_USER_HOME"]), Path.home()/".android"]
        if os.getenv("ANDROID_AVD_HOME"):
            avd_roots.append(Path(os.environ["ANDROID_AVD_HOME"]))
        config_files = {p.resolve() for r in avd_roots for p in r.rglob(f"{AVD}.avd/config.ini")}
        require(len(config_files) == 1, "ambiguous stock AVD config")
        config = config_files.pop().read_bytes()
        api = shell("getprop","ro.build.version.sdk")
        fingerprint = shell("getprop","ro.build.fingerprint")
        console = read(*adb,"emu","avd","name")
        def stock_display():
            size = shell("wm", "size")
            parse_device(config.decode(),name,console,size,api,fingerprint)
            require(size == "Physical size: 1080x2424", "stock framebuffer overridden")
            stock_density(shell("wm","density"))
        stock_display()
        def installed():
            return f"package:{PACKAGE}" in shell("pm","list","packages",PACKAGE).splitlines()
        if installed():
            raise IsolationError("Pristine stock emulator already contained Journal; not modifying it")
        try:
            read(*adb,"install",str(apk),timeout=90)
            base = shell("pm","path",PACKAGE)
            require(PACKAGE_PATH.fullmatch(base), "not a single installed app APK")
            actual = shell("sha256sum",base.removeprefix("package:")).split()[0]
            require(actual == digest, "installed build differs from the published byte stream")
            start = shell("am","start","-W","-n",f"{PACKAGE}/.MainActivity")
            require("Status: ok" in start and f"{PACKAGE}/" in start, "Android did not start Journal MainActivity")
            shell("rm","-f",REMOTE_XML)
            xml, witnesses = wait_welcome(adb, shell)
            stock_display()
            ensure_focus(shell)
            png = subprocess.check_output([*adb,"exec-out","screencap","-p"],timeout=20)
            ensure_focus(shell)
            stock_display()
            check_png(png)
            from PIL import Image, ImageStat
            with Image.open(BytesIO(png)) as image:
                patch = image.crop((90,260,990,2140)).convert("L")
                require(ImageStat.Stat(patch).stddev[0] >= 2, "stock APK framebuffer is blank")
            witness = dict(status="verified", purpose="single-stock-control-not-a-gallery",
                     releaseTag=download["tag"], releaseID=download["release_id"], sourceSHA=download["sha"],
                     publishedAPKSHA256=digest, installedAPKSHA256=actual, certificateSHA256=signing_certificate,
                     model="Pixel 10", avd=name, configSHA256=sha(config), api=api, fingerprint=fingerprint,
                     deviceSerial=serial, width=SIZE[0], height=SIZE[1],
                     physicalDensityDpi=PHYSICAL_DPI, effectiveDensityDpi=PHYSICAL_DPI,
                     densityOverride=False, resolutionOverride=False,
                     screen="stock-welcome", visibleWitnesses=witnesses,
                     method="adb exec-out screencap -p, after native foreground/UIAutomator verification",
                     originalSHA256=sha(png), accessibilitySHA256=sha(xml))
        finally:
            # Even a timed-out install can leave the package present. Check after
            # cleanup and never run the instrumented gallery on a dirty emulator.
            try:
                shell("rm","-f",REMOTE_XML)
                if installed():
                    read(*adb,"uninstall",PACKAGE,timeout=45)
                if installed():
                    raise ValueError("uninstall did not remove the package")
                stock_display()
            except (OSError, ValueError, subprocess.SubprocessError) as exc:
                put_json(status,dict(status="isolation_failed",step="cleanup",detail=str(exc)[:400]))
                raise IsolationError("Could not verify clean Android emulator after stock control") from exc
        (out/"stock-welcome.png").write_bytes(png)
        (out/"stock-welcome.xml").write_bytes(xml)
        put_json(status,witness)
        print("Pixel 10 stock control verified: published APK, 1080×2424, physical/effective 420 dpi.",flush=True)
    except (ImportError, OSError, KeyError, TypeError, ValueError, subprocess.SubprocessError) as exc:
        unavailable(status, "native-control", exc)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="step", required=True)
    download = commands.add_parser("download")
    download.add_argument("--tag", required=True)
    download.add_argument("--source", required=True)
    download.add_argument("--out", type=Path, required=True)
    native = commands.add_parser("capture")
    native.add_argument("--input", type=Path, required=True)
    native.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    if args.step == "download":
        acquire(args.tag, args.source, args.out)
    else:
        capture(args.input, args.out)


if __name__ == "__main__":
    main()
