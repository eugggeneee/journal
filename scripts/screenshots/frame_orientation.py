"""Normalize simctl display pixels only after a real landscape viewport proves them."""
from pathlib import Path

MARKS = ((237,25,25), (33,233,52), (35,73,237), (230,212,43))
POSITIONS = ((.23,.23), (.77,.23), (.23,.77), (.77,.77))


class NativeFrame:
    def __init__(self, target):
        self.target = target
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
            def matches(frame):
                rgb = frame.convert('RGB')
                for (x,y), expected in zip(POSITIONS, MARKS):
                    actual = rgb.getpixel((round(x*(rgb.width-1)),round(y*(rgb.height-1))))
                    if max(abs(a-b) for a,b in zip(actual,expected)) > 45:
                        return False
                return True
            results = [turn for turn, frame in candidates if matches(frame)]
            if len(results) != 1:
                raise ValueError(f'Could not prove native orientation of {raw.size} framebuffer')
            self.rotation = results[0]
            self.raw_size = raw.size
        print(f'Landscape pixel order: {self.raw_size} → {self.target}, '
              f'{self.rotation.name if self.rotation else "identity"}', flush=True)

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
