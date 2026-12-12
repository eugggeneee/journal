"""Public paths and exact capture geometry for landscape-v1."""
from pathlib import Path

PROFILES = {
    'iphone': {'model': 'iPhone 17', 'width': 2622, 'height': 1206},
    'ipad': {'model': 'iPad (A16)', 'width': 2360, 'height': 1640},
}
SCENES = ('home', 'schedule', 'teacher-schedule', 'grades', 'absences')
MODES = ('light', 'dark')
CAPTURE_RECIPE = 'landscape-v1'
POSTER_SIZE = (2560, 1740)
FRAME_SOURCE = Path(__file__).with_name('frames') / 'ipad-a16.json'


def device(name):
    return {**PROFILES[name], 'environment': 'iOS Simulator', 'os': '26.2',
            'orientation': 'landscapeRight'}


def landscape_media():
    return ({f'ios-landscape/{profile}/{mode}/{scene}-{kind}.webp'
             for profile in PROFILES for mode in MODES for scene in SCENES
             for kind in ('raw', 'framed')}
            | {f'frames/{profile}-landscape-{mode}.png'
               for profile in PROFILES for mode in MODES}
            | {f'mockups/landscape-{mode}.webp' for mode in MODES})
