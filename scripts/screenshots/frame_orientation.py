"""Normalize simctl display pixels only after a real landscape viewport proves them."""
from pathlib import Path
import subprocess
import time

MARKS = ((237,25,25), (33,233,52), (35,73,237), (230,212,43))
POSITIONS = ((.23,.23), (.77,.23), (.23,.77), (.77,.77))
FULLSCREEN_POSITIONS = ((.10,.14), (.90,.14), (.10,.86), (.90,.86))


class NativeFrame:
    def __init__(self, target, *, verify_display_edges=False):
        self.target = target
        self.positions = FULLSCREEN_POSITIONS if verify_display_edges else POSITIONS
        self.raw_size = None
        self.rotation = None

    def confirm_view(self, header):
        width, height = self.target
        if width <= height or header != f'{width}x{height}':
            raise ValueError(f'Native Flutter viewport is {header!r}, expected {width}x{height}')

    def calibrate(self, path: Path):
        from PIL import Image

        with Image.open(path) as raw:
            if raw.size == self.target:
                candidates = [(None, raw)]
            elif raw.size == self.target[::-1]:
                candidates = [(direction, raw.transpose(direction)) for direction in (
                    Image.Transpose.ROTATE_90, Image.Transpose.ROTATE_270)]
            else:
                raise ValueError(f'Unexpected simulator framebuffer: {raw.size}')
            observed = {}
            for turn, frame in candidates:
                rgb = frame.convert('RGB')
                observed[turn] = [
                    rgb.getpixel((round(x*(rgb.width-1)), round(y*(rgb.height-1))))
                    for x, y in self.positions
                ]
            results = [turn for turn, colors in observed.items()
                       if all(max(abs(a-b) for a,b in zip(actual, expected)) <= 45
                              for actual, expected in zip(colors, MARKS))]
            if len(results) != 1:
                samples = {turn.name if turn else 'identity': colors for turn, colors in observed.items()}
                raise ValueError(f'Could not prove native orientation of {raw.size} framebuffer; '
                                 f'probe RGB samples: {samples}')
            self.rotation = results[0]
            self.raw_size = raw.size
        print(f'Landscape pixel order: {self.raw_size} → {self.target}, '
              f'{self.rotation.name if self.rotation else "identity"}', flush=True)

    def capture_probe(self, path, take, *, rotate=None):
        # Only iPad needs to change the hardware orientation. The helper can
        # time out after posting the rotation; independently prove the result.
        for _ in range(2 if rotate else 1):
            if rotate:
                try:
                    rotate()
                except subprocess.SubprocessError as exc:
                    print(f'Simulator rotation not confirmed: {exc}; checking live framebuffer', flush=True)
            for delay in (.25, .6, 1.2):
                time.sleep(delay)
                try:
                    take()
                    self.calibrate(path)
                except (ValueError, subprocess.SubprocessError) as exc:
                    print(str(exc), flush=True)
                    continue
                path.unlink()
                return
        raise ValueError('Native landscape probe did not converge. See RGB samples and probe PNG.')

    def normalize(self, path: Path):
        from PIL import Image

        with Image.open(path) as raw:
            if self.raw_size is None or raw.size != self.raw_size:
                raise ValueError(f'Unexpected framebuffer {raw.size}; calibrated {self.raw_size}')
            if self.rotation is None:
                return
            upright = raw.transpose(self.rotation)
            if upright.size != self.target:
                raise ValueError(f'Invalid normalized size {upright.size}')
        # A quarter turn preserves all device pixels and system chrome.
        upright.save(path, format='PNG', compress_level=1)
