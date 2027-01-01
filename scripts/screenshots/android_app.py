"""Capture only a foreground Journal app from the real, identified Pixel 10 AVD framebuffer."""
import argparse
import hashlib
from http.server import BaseHTTPRequestHandler, HTTPServer
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import threading
import time
import xml.etree.ElementTree as ET
import zlib

PACKAGE = 'eugggeneee.journal'
AVD = 'Journal_Pixel10_AppScreens'
SIZE = (1080, 2424)
PHYSICAL_DPI = 420
# Use Android's real system Display Size override, not a Flutter test dpr override.
# 400 dpi = 2.5 exactly (also in float32) and 432 dp of logical width.
CAPTURE_DPI = 400
CAPTURE_DPR = CAPTURE_DPI / 160
VIEW_HEADER = 'x-journal-native-view'
DPR_HEADER = 'x-journal-native-dpr'
SETTINGS_SOURCE = 'android-window-manager-display-size'
METHOD = 'adb exec-out screencap -p'
ANDROID = 'http://schemas.android.com/apk/res/android'
DIGEST = re.compile(r'[0-9a-f]{64}')


def require(ok, message):
    if not ok:
        raise ValueError(message)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def read(*cmd, timeout=30):
    return subprocess.check_output(cmd, timeout=timeout, text=True).strip()


def put_json(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2, sort_keys=True) + '\n',
                    encoding='utf-8')


def attest_view(harness):
    anchor = '      final response = await request.close().timeout(const Duration(seconds: 30));'
    source = harness.read_text(encoding='utf-8')
    if f"request.headers.set('{VIEW_HEADER}'," in source:
        return
    require(source.count(anchor) == 1, 'cannot instrument exact-source Android test callback')
    witness = f"""      final nativeView = tester.view.physicalSize;
      request.headers.set('{VIEW_HEADER}', '${{nativeView.width.round()}}x${{nativeView.height.round()}}');
      request.headers.set('{DPR_HEADER}', tester.view.devicePixelRatio.toString());
"""
    harness.write_text(source.replace(anchor, witness + anchor), encoding='utf-8')


def prepare(app):
    """Debug-only callback: do not enable global cleartext in the app's production manifest."""
    ET.register_namespace('android', ANDROID)
    debug = app / 'android/app/src/debug'
    path = debug / 'AndroidManifest.xml'
    tree = ET.parse(path)
    applications = tree.findall('application')
    require(len(applications) <= 1, 'ambiguous debug manifest')
    node = applications[0] if applications else ET.SubElement(tree.getroot(), 'application')
    key = f'{{{ANDROID}}}networkSecurityConfig'
    config = '@xml/journal_app_capture_network'
    require(node.get(key, config) == config, 'existing debug network configuration')
    node.set(key, config)
    tree.write(path, encoding='utf-8', xml_declaration=True)
    net = debug / 'res/xml/journal_app_capture_network.xml'
    net.parent.mkdir(parents=True, exist_ok=True)
    net.write_text('<network-security-config><base-config cleartextTrafficPermitted="false"/>'
                   '<domain-config cleartextTrafficPermitted="true"><domain>127.0.0.1</domain>'
                   '</domain-config></network-security-config>\n', encoding='utf-8')
    attest_view(app / 'integration_test/journal_screens_test.dart')


def check_png(raw, dimensions=SIZE):
    require(raw.startswith(b'\x89PNG\r\n\x1a\n') and 33 < len(raw) < 40_000_000, 'invalid PNG')
    off, end, size, data_bytes, first_idat = 8, False, None, 0, False
    while off < len(raw):
        require(off + 12 <= len(raw), 'truncated PNG block')
        n, kind = struct.unpack_from('>I4s', raw, off)
        start = off + 8
        require(start + n + 4 <= len(raw), 'truncated PNG data')
        payload = memoryview(raw)[start:start+n]
        stored = struct.unpack_from('>I', raw, start+n)[0]
        require(zlib.crc32(payload, zlib.crc32(kind)) == stored, 'invalid PNG CRC')
        if off == 8:
            require(kind == b'IHDR' and n == 13, 'invalid PNG header')
            x, y, depth, colour, compression, filtering, interlace = struct.unpack('>IIBBBBB', payload)
            require((x, y) == dimensions and depth == 8 and colour in (2, 6)
                    and (compression, filtering, interlace) == (0, 0, 0), 'wrong framebuffer or pixel format')
            size = y * (1 + x * (3 if colour == 2 else 4))
        elif kind == b'IHDR':
            raise ValueError('repeated PNG header')
        if kind == b'IDAT':
            if not first_idat:
                decoder = zlib.decompressobj()
                first_idat = True
            try:
                raw_chunk = decoder.decompress(payload, size - data_bytes + 1)
            except zlib.error as exc:
                raise ValueError('invalid pixel stream') from exc
            data_bytes += len(raw_chunk)
            require(data_bytes <= size and not decoder.unused_data and not decoder.unconsumed_tail,
                    'oversized pixel stream')
        off = start + n + 4
        if kind == b'IEND':
            require(n == 0 and off == len(raw), 'invalid PNG trailer')
            end = True
            break
    require(end and first_idat and decoder.eof and data_bytes == size, 'incomplete pixel stream')


def focus_is_journal(text):
    rows = [s for s in text.splitlines() if 'mCurrentFocus=' in s or 'topResumedActivity=' in s]
    needle = re.compile(r'(?:^|[\s{])' + re.escape(PACKAGE) + r'/[^\s}]+')
    return bool(rows) and all(needle.search(s) for s in rows)


def parse_device(ini, avd, console, size, api, fingerprint, *, tablet=False):
    expected_avd = "Journal_PixelTablet_AppScreens" if tablet else AVD
    physical = (2560,1600) if tablet else SIZE
    require(avd == expected_avd and console.splitlines()[:1] == [avd], 'wrong live AVD')
    vals = dict(x.strip().split('=', 1) for x in ini.splitlines() if '=' in x)
    key = {a.strip(): b.strip() for a, b in vals.items()}
    require(key.get('hw.device.name', '').lower() in ({'pixel_tablet','pixel tablet'} if tablet else {'pixel_10', 'pixel 10'}), 'wrong AVD profile')
    require(key.get('hw.device.manufacturer', '').lower() == 'google', 'wrong AVD manufacturer')
    sizes = re.findall(r'(?m)^\s*(Physical|Override) size:\s*(\d+)x(\d+)\s*$', size)
    require(any(k == 'Physical' for k, _, _ in sizes) and
            all((int(x), int(y)) == physical for _, x, y in sizes), 'scaled or wrong native display')
    require(api == '36' and bool(fingerprint) and '/' in fingerprint, 'unexpected Android system image')


def display_settings(report):
    rows = re.findall(r'(?m)^\s*(Physical|Override) density:\s*(\d+)\s*$', report)
    require(rows == [('Physical', str(PHYSICAL_DPI)), ('Override', str(CAPTURE_DPI))],
            f'unexpected Android display-size setting: {report!r}')
    return dict(setting=SETTINGS_SOURCE, physicalDensityDpi=PHYSICAL_DPI, effectiveDensityDpi=CAPTURE_DPI)


def view_metrics(size_header, dpr_header):
    # The AVD framebuffer contains Android status/navigation bars. The Flutter
    # content may have a shorter usable height but cannot be wider or rotated.
    match = re.fullmatch(r'(\d+)x(\d+)', size_header or '')
    require(match and dpr_header == str(CAPTURE_DPR), 'Flutter did not adopt the configured display size')
    w, h = map(int, match.groups())
    require(w == SIZE[0] and w < h <= SIZE[1], 'wrong live Flutter viewport')
    return dict(widthPixels=w, heightPixels=h, devicePixelRatio=CAPTURE_DPR,
                logicalWidthDp=int(w / CAPTURE_DPR), logicalHeightDp=h / CAPTURE_DPR)


def ensure_focus(shell):
    deadline = time.monotonic() + 4
    while True:
        focus = shell('dumpsys', 'window', 'displays')
        if 'mCurrentFocus=' not in focus:
            focus = shell('dumpsys', 'activity', 'activities')
        if focus_is_journal(focus):
            return
        if time.monotonic() >= deadline:
            raise ValueError('Journal not the unique foreground activity')
        time.sleep(.15)


def wide_settings(report, tablet):
    physical = 320 if tablet else 420
    rows = re.findall(r"(?m)^(Physical|Override) density: (\d+)$",report)
    expected = [("Physical",str(physical)),("Override","320")]
    require(rows == expected or (tablet and rows == expected[:1]), "Wrong native display density")
    return dict(setting=SETTINGS_SOURCE, physicalDensityDpi=physical, effectiveDensityDpi=320)


def wide_metrics(headers, size):
    width,height = size
    require(headers.get("x-journal-view")==f"{width}x{height}" and headers.get(DPR_HEADER)=="2.0",
            "Wrong live Android landscape viewport")
    return dict(widthPixels=width,heightPixels=height,devicePixelRatio=2.0,
                logicalWidthDp=width//2,logicalHeightDp=height//2)


def prepare_wide(target):
    # The AVD reports its native framebuffer directly. The iOS calibration probe is unnecessary.
    source = Path(__file__).with_name("landscape.dart.in").read_text()
    start = source.index("    // A non-public probe")
    source = source[:start] + source[source.index("    const posterScene",start):]
    start = source.index("      if (!calibrated)")
    source = source[:start] + source[source.index("      await settle();\n      for (var i", start):]
    source = source.replace("    var calibrated = false;\n","")
    source = source.replace("DeviceOrientation.landscapeRight","DeviceOrientation.landscapeLeft")
    anchor = "      final size = tester.view.physicalSize;"
    require(source.count(anchor)==1, "Unknown landscape fixture")
    target.write_text(source.replace(anchor,anchor + f"\n      request.headers.set('{DPR_HEADER}', tester.view.devicePixelRatio.toString());"))


def run(app, out):
    from app_prepare import capture_clock, capture_artwork_args, capture_artwork_variant
    from app_capture import required, SIZES, ANDROID_WIDE
    from app_supplement_identity import shard, proof_fields
    supplement=shard()
    model = os.environ.get("ANDROID_PROFILE", "android")
    tablet = model == "tablet"
    wide = model in ANDROID_WIDE
    avd = "Journal_PixelTablet_AppScreens" if tablet else AVD
    dimensions = SIZES[model]
    require(os.getenv('GITHUB_ACTIONS') == 'true' and os.getenv('RUNNER_ENVIRONMENT') == 'github-hosted',
            'use the disposable hosted AVD, not a connected phone')
    profile, tag, source, recipe = [os.environ[k] for k in ('PROFILE', 'TAG', 'SOURCE_SHA', 'RECIPE_SHA')]
    require(profile in ('full', 'smoke') and read('git', '-C', str(app), 'rev-parse', 'HEAD') == source
            and read('git', '-C', str(Path(__file__).resolve().parents[2]), 'rev-parse', 'HEAD') == recipe,
            'wrong source/recipe/profile')
    expected = {key.removesuffix(".png") for key in required(app, model, profile=="smoke")}
    target = "integration_test/journal_screens_test.dart"
    if wide:
        target = "integration_test/journal_landscape_test.dart"
        prepare_wide(app / target)
    if supplement is None:  # Historical captured-supplement fixture identities are immutable.
        from capture_input import prepare_gallery_input
        prepare_gallery_input(app / target)
    require(expected and all(re.fullmatch(r'(light|dark)/[a-zA-Z0-9-]+', k) for k in expected), 'bad scene registry')
    devices = [line.split()[0] for line in read('adb', 'devices').splitlines() if line.strip().endswith('device')]
    require(len(devices) == 1 and re.fullmatch(r'emulator-[0-9]+', devices[0]), 'not one disposable emulator')
    serial = devices[0]
    adb = ['adb', '-s', serial]
    def shell(*args): return read(*adb, 'shell', *args)
    system = lambda name: shell('getprop', name)
    name = system('ro.boot.qemu.avd_name')
    require(name == avd, 'wrong AVD name')
    roots = [Path(os.environ['ANDROID_USER_HOME']), Path.home()/'.android']
    if os.getenv('ANDROID_AVD_HOME'): roots.append(Path(os.environ['ANDROID_AVD_HOME']))
    configs = {p.resolve() for r in roots for p in r.rglob(f'{avd}.avd/config.ini')}
    require(len(configs) == 1, 'ambiguous AVD config')
    config = configs.pop().read_bytes()
    api, finger = system('ro.build.version.sdk'), system('ro.build.fingerprint')
    console = read(*adb, 'emu', 'avd', 'name')
    parse_device(config.decode(), name, console, shell('wm', 'size'), api, finger, tablet=tablet)
    shell('wm', 'user-rotation', 'lock', '1' if model=='pixel' else '0')
    # Both landscape viewports are integral at 2x, including the 2424px Pixel display.
    dpi = 320 if wide else CAPTURE_DPI
    shell('wm', 'density', str(dpi))
    density = shell('wm','density')
    settings = wide_settings(density,tablet) if wide else display_settings(density)
    device = dict(model='Pixel Tablet' if tablet else 'Pixel 10', environment='Android Emulator',
                  width=dimensions[0], height=dimensions[1], orientation='landscape' if wide else 'portrait',
                  profile='pixel_tablet' if tablet else 'pixel_10', avd=name, os=system('ro.build.version.release'), api=api,
                  fingerprint=finger, reportedModel=system('ro.product.model'), configSHA256=sha(config),
                  screenSettings=settings)
    require(device['os'], 'missing OS version')
    shell('settings', 'put', 'system', 'system_locales', 'ru-BY')
    shell('settings', 'put', 'global', 'sysui_demo_allowed', '1')
    for args in [('enter',), ('clock', '-e', 'hhmm', '1110'), ('battery', '-e', 'level', '100', '-e', 'plugged', 'false')]:
        shell('am', 'broadcast', '-a', 'com.android.systemui.demo', '-e', 'command', *args)
    out.mkdir(parents=True, exist_ok=False)
    captured, package, viewport = {}, {}, {}
    class Capture(BaseHTTPRequestHandler):
        def do_POST(self):
            key = self.path.removeprefix('/')
            if key not in expected or key in captured:
                self.send_error(400, 'Unexpected or repeated app scene')
                return
            try:
                metrics = (wide_metrics(self.headers, dimensions) if wide else
                           view_metrics(self.headers.get(VIEW_HEADER), self.headers.get(DPR_HEADER)))
                if not viewport:
                    print(f'Flutter view after Android Display Size: {metrics}', flush=True)
                    viewport.update(metrics)
                require(viewport == metrics, 'viewport changed during capture')
                ensure_focus(shell)
                if not package:
                    base = shell('pm', 'path', PACKAGE)
                    require(re.fullmatch(r'package:/data/app/[\w./=+~-]+/base\.apk', base), 'unrecognized installed APK')
                    pkgsha = shell('sha256sum', base.removeprefix('package:')).split()[0]
                    require(DIGEST.fullmatch(pkgsha), 'installed package unreadable')
                    package['installedSHA256'] = pkgsha
                time.sleep(.2)  # Test has settled; allow native presentation to complete.
                raw = subprocess.check_output([*adb, 'exec-out', 'screencap', '-p'], timeout=20)
                ensure_focus(shell)
                check_png(raw, dimensions)
                dest = out / (key + '.png')
                dest.parent.mkdir(exist_ok=True)
                dest.write_bytes(raw)
                captured[key] = sha(raw)
                self.send_response(204)
                self.end_headers()
            except (OSError, ValueError, subprocess.SubprocessError) as exc:
                print(f'Capture {key}: {exc}', flush=True)
                self.send_error(500, 'Native capture failed')
    server = HTTPServer(('127.0.0.1', 8765), Capture)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    start = time.monotonic()
    try:
        read(*adb, 'reverse', 'tcp:8765', 'tcp:8765')
        result = subprocess.run(['flutter', 'test', '--no-pub', '-d', serial, '--reporter', 'expanded',
                '--dart-define=JOURNAL_VERSION=' + tag[1:], '--dart-define=JOURNAL_CLOCK=' + capture_clock(app),
                '--dart-define=JOURNAL_APP_SMOKE=' + str(profile == 'smoke').lower(),
                *capture_artwork_args(app),
                # Every motif is a real settled native callback. Keep the
                # historical/wide/smoke bound and allow the larger current
                # portrait catalogue one bounded hour, not an endless loop.
                target], cwd=app, timeout=3600 if profile == 'full' and not wide and capture_artwork_variant(app) is not None else 2700)
        result.check_returncode()
    finally:
        server.shutdown()
        server.server_close()
        subprocess.run([*adb, 'reverse', '--remove', 'tcp:8765'], timeout=15, check=False)
    require(captured.keys() == expected, 'missing scenes: ' + str(sorted(expected - captured.keys())))
    parse_device(config.decode(), name, console, shell('wm', 'size'), api, finger, tablet=tablet)
    require(density == shell('wm', 'density'), 'display size changed during capture')
    device['flutterView'] = viewport
    if profile == 'full' and not wide:
        if supplement is None:
            for mode in ('light', 'dark'):
                checks = [captured[f'{mode}/{k}'] for k in ('schedule', 'weekend-strip', 'weekend-strip-selected')]
                require(len(set(checks)) == 3, 'weekend frame alias')
        for key in expected:
            if key.startswith('light/'):
                require(captured[key] != captured['dark/' + key.split('/', 1)[1]], 'theme alias: '+key)
    # Flutter's installed instrumentation APK is not the downloadable Play/release binary.
    apk = app / 'build/app/outputs/flutter-apk/app-debug.apk'
    require(sha(apk.read_bytes()) == package['installedSHA256'], 'wrong APK/installation')
    put_json(out / 'device.json', device)
    variant = capture_artwork_variant(app)
    artwork_proof = {"artworkVariant": variant} if variant is not None else {}
    artwork_proof.update(proof_fields(app))
    put_json(out / 'proof.json', dict(tag=tag, sourceSHA=source, recipeSHA=recipe, **artwork_proof,
             profile=profile, method=METHOD, run=os.environ['GITHUB_RUN_ID'], attempt=os.environ['GITHUB_RUN_ATTEMPT'],
             fixtureSHA256=sha((app/target).read_bytes()),
             sourceLockSHA256=sha((Path(os.environ['RUNNER_TEMP'])/'tag.lock').read_bytes()),
             debugLockSHA256=sha((app/'pubspec.lock').read_bytes()), deviceSHA256=sha((out/'device.json').read_bytes()),
             binary='Источник выпуска; временный отладочный Flutter integration APK, не магазинный APK.',
             elapsedSeconds=round(time.monotonic()-start, 3), **package,
             files={k+'.png': v for k, v in sorted(captured.items())}))


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    subs = p.add_subparsers(dest='command', required=True)
    prep = subs.add_parser('prepare')
    prep.add_argument('app', type=Path)
    capt = subs.add_parser('run')
    capt.add_argument('app', type=Path)
    capt.add_argument('out', type=Path)
    args = p.parse_args()
    if args.command == 'prepare': prepare(args.app.resolve())
    else: run(args.app.resolve(), args.out.resolve())
