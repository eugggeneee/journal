"""Capture 1–4 configured palettes without rebooting for each appearance or orientation."""
import argparse
import json
import os
import plistlib
import re
import struct
import subprocess
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Thread

from app_prepare import capture_clock, capture_artwork_args
from landscape_spec import PROFILES, device as landscape_device
from record import allowed_scenes, create_device
from frame_orientation import NativeFrame
from rotate_device import prepare_rotation, rotate_device


def replace(text, old, new):
    if text.count(old) != 1:
        raise ValueError(f'The tagged capture recipe does not contain one {old!r}')
    return text.replace(old, new)


def fixture(app, palettes, landscape, *, keep_home_variants=False):
    path = app / 'integration_test/journal_screens_test.dart'
    text = path.read_text(encoding='utf-8')
    init = '  IntegrationTestWidgetsFlutterBinding.ensureInitialized();'
    text = replace(text, 'void main() {\n' + init,
                   'void registerPortrait(String palette) {')
    text = replace(text, "testWidgets('Каталог экранов Journal'", "testWidgets('Каталог экранов Journal $palette'")
    text = replace(text, "'/$name'", "'/palette/$palette/$name'")
    text = replace(text, "const Duration(seconds: 30)", "const Duration(seconds: 150)")
    old_timeout = ("const Timeout(Duration(minutes: 40))"
                   if "const Timeout(Duration(minutes: 40))" in text
                   else "const Timeout(Duration(minutes: 25))")
    text = replace(text, old_timeout, "const Timeout(Duration(minutes: 45))")
    if not keep_home_variants:
        start = text.index('      for (final theme in AppPalette.choices) {')
        end = text.index("      store.setThemeColor('default');", start) + len("      store.setThemeColor('default');")
        text = text[:start] + """      store.setThemeColor(palette);
      await shot('$brightness/home-default');""" + text[end:]
    text = replace(text, "..themeColor = 'default'\n        ..followThemeIcon",
                          '..themeColor = palette\n        ..followThemeIcon')
    if 'AppPalette' not in text:
        text = text.replace("import 'package:journal/core/palette.dart';\n", '')
    entries = [f'  registerPortrait({json.dumps(p)});' for p in palettes]
    if landscape:
        source = Path(__file__).with_name('landscape.dart.in').read_text(encoding='utf-8')
        source = replace(source, 'void main() {\n' + init, 'void registerLandscape(String palette) {')
        source = replace(source, "'Пак Journal · landscape'", "'Пак Journal · landscape $palette'")
        source = replace(source, "'/$mode/$name'", "'/palette/$palette/landscape/$mode/$name'")
        source = replace(source, '      store.setThemeMode(theme);',
                                  '      store.setThemeMode(theme);\n      store.setThemeColor(palette);')
        source = replace(source, "import 'package:integration_test/integration_test.dart';\n", '')
        (path.parent / 'journal_palette_landscape_test.dart').write_text(source, encoding='utf-8')
        text = "import 'journal_palette_landscape_test.dart' show registerLandscape;\n" + text
        entries += [f'  registerLandscape({json.dumps(p)});' for p in palettes]
        config = app / 'ios/Runner/Info.plist'
        with config.open('rb') as file:
            preferences = plistlib.load(file)
        for key in ('UISupportedInterfaceOrientations', 'UISupportedInterfaceOrientations~ipad'):
            directions = preferences.setdefault(key, [])
            if 'UIInterfaceOrientationLandscapeRight' not in directions:
                directions.append('UIInterfaceOrientationLandscapeRight')
        preferences['UIRequiresFullScreen'] = True
        with config.open('wb') as file:
            plistlib.dump(preferences, file)
    text += '\nvoid main() {\n' + init + "\n  print('JOURNAL_DART_STARTED');\n" + '\n'.join(entries) + '\n}\n'
    path.write_text(text, encoding='utf-8')


def native_size(path):
    with path.open('rb') as image:
        header = image.read(24)
    if len(header) != 24 or header[:8] != b'\x89PNG\r\n\x1a\n' or header[12:16] != b'IHDR':
        raise ValueError('Simulator did not produce PNG')
    return struct.unpack('>II', header[16:])


class LaunchTimeout(TimeoutError):
    """Only a successful Xcode build with no Dart activity is retryable."""


def run_capture(command, app, log, *, launch_timeout=180, total_timeout=6000):
    import signal
    from queue import Empty, Queue

    messages = Queue()
    with log.open('w', encoding='utf-8') as trace, subprocess.Popen(
            command, cwd=app, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, errors='replace', start_new_session=True) as process:
        def read():
            for line in process.stdout:
                messages.put(line)
            messages.put(None)

        reader = Thread(target=read, daemon=True)
        reader.start()
        deadline = time.monotonic() + total_timeout
        launch = None
        started = False
        try:
            while True:
                now = time.monotonic()
                if now >= deadline:
                    raise subprocess.TimeoutExpired(command, total_timeout)
                if launch is not None and now >= launch and process.poll() is None:
                    raise LaunchTimeout(f'No Dart event after Xcode. See {log}')
                try:
                    line = messages.get(timeout=.1)
                except Empty:
                    continue
                if line is None:
                    break
                print(line, end='', flush=True)
                trace.write(line)
                trace.flush()
                if any(marker in line for marker in (
                        'JOURNAL_DART_STARTED', 'Каталог экранов Journal',
                        'Пак Journal · landscape', '[E]', 'Error:', 'Test failed')):
                    started = True
                    launch = None
                if not started and launch is None and 'Xcode build done' in line:
                    launch = time.monotonic() + launch_timeout
            code = process.wait(timeout=max(0, deadline-time.monotonic()))
            if code:
                raise subprocess.CalledProcessError(code, command)
        finally:
            if process.poll() is None:
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
            reader.join(timeout=3)


def capture(app, output, palettes, model, landscape):
    for attempt in (1, 2):
        try:
            return capture_once(app, output, palettes, model, landscape, attempt)
        except LaunchTimeout as error:
            if model != 'iphone' or attempt != 1:
                raise
            print(f'{error}. Retrying once with a fresh simulator.', flush=True)


def capture_once(app, output, palettes, model, landscape, attempt):
    allowed = allowed_scenes(app, palette=True)
    wide_allowed = allowed_scenes(app, wide=True)
    began = time.monotonic()
    if landscape and model == 'ipad':
        prepare_rotation()
    udid, info = create_device(PROFILES[model]['model'])
    portrait = model == 'iphone'
    roots = {palette: output / palette for palette in palettes}
    for base in roots.values():
        if portrait:
            base.mkdir(parents=True, exist_ok=True)
            (base / 'device.json').write_text(json.dumps(info, ensure_ascii=False), encoding='utf-8')
        if landscape:
            folder = base / 'landscape' / model
            folder.mkdir(parents=True, exist_ok=True)
            (folder / 'device.json').write_text(json.dumps(landscape_device(model)), encoding='utf-8')
    durations = []
    orientation = (NativeFrame((PROFILES[model]['width'], PROFILES[model]['height']),
                               verify_display_edges=model == 'ipad') if landscape else None)

    class Capture(BaseHTTPRequestHandler):
        def do_POST(self):
            route = re.fullmatch(r'/palette/([A-Za-z0-9-]+)/(landscape/)?(light|dark)/([A-Za-z0-9-]+)', self.path)
            if (not route or route[1] not in roots or
                    route[4] not in (wide_allowed if route[2] else allowed) or
                    (route[2] and not landscape) or (not route[2] and not portrait)):
                self.send_error(400)
                return
            palette, wide, mode, name = route.groups()
            size = (PROFILES[model]['width'], PROFILES[model]['height']) if wide else (1206, 2622)
            base = roots[palette]
            dest = (base / 'landscape' / model if wide else base) / mode / f'{name}.png'
            probe = bool(wide and name == 'orientation-probe')
            try:
                if os.environ.get("JOURNAL_APP_DEVICE_RECEIPT"):
                    from app_ios_evidence import observe
                    observe(udid,app)
                if wide:
                    orientation.confirm_view(self.headers.get('x-journal-view'))
                if dest.exists():
                    raise ValueError(f'Duplicate capture: {dest}')
                dest.parent.mkdir(exist_ok=True)
                start = time.monotonic()
                # Allow SpringBoard to present the frame signalled by Flutter.
                def take():
                    subprocess.run(['xcrun', 'simctl', 'io', udid, 'screenshot', str(dest)],
                                   check=True, timeout=25 if probe else 130)
                if probe:
                    rotate = (lambda: rotate_device(udid)) if model == 'ipad' and orientation.raw_size is None else None
                    orientation.capture_probe(dest, take, rotate=rotate)
                else:
                    time.sleep(.25)
                    take()
                    if wide:
                        orientation.normalize(dest)
                    if native_size(dest) != size:
                        raise ValueError(f'{PROFILES[model]["model"]} capture is not {size}')
                    durations.append(time.monotonic() - start)
                self.send_response(204)
                self.end_headers()
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                self.send_error(500, str(error))

    server = HTTPServer(('127.0.0.1', 8765), Capture)
    Thread(target=server.serve_forever, daemon=True).start()
    try:
        # Keep the same Dart entry point and defines for the incremental iPad build.
        only = ['--name', 'Пак Journal · landscape'] if not portrait else []
        version = '--dart-define=JOURNAL_VERSION=' + os.environ['TAG'][1:]
        run_capture(['flutter', 'test', '--no-pub', '-d', udid, '--reporter', 'expanded', version,
                        '--dart-define=JOURNAL_CLOCK=' + capture_clock(app), *capture_artwork_args(app), *only,
                        'integration_test/journal_screens_test.dart'], app, output.parent / f'capture-{model}-{attempt}.log')
    finally:
        server.shutdown()
        server.server_close()
        subprocess.run(['xcrun', 'simctl', 'shutdown', udid])
        subprocess.run(['xcrun', 'simctl', 'delete', udid])
    print(f'{model}: {len(durations)} PNGs, {sum(durations):.1f}s capture; '
          f'{time.monotonic()-began:.1f}s including simulator/Flutter', flush=True)


if __name__ == '__main__':
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('app', type=Path)
    p.add_argument('output', type=Path)
    p.add_argument('palettes')
    p.add_argument('--landscape', action='store_true')
    a = p.parse_args()
    palettes = a.palettes.split(',')
    available = json.loads((a.app / 'assets/icons/icons.json').read_text(encoding='utf-8'))
    if len(palettes) > 4 or len(palettes) != len(set(palettes)) or not set(palettes) <= set(available):
        p.error('Expected 1–4 distinct themes of the exact tag')
    fixture(a.app, palettes, a.landscape)
    capture(a.app, a.output, palettes, 'iphone', a.landscape)
    if a.landscape:
        capture(a.app, a.output, palettes, 'ipad', True)
