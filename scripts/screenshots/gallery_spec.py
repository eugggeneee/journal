"""Shared public gallery layout; deliberately no renderer dependencies."""
from pathlib import Path

FRAMES = Path(__file__).with_name('frames')
MODES = ('light', 'dark')
# Mid-tone and main highlight for the three painted-metal mockups.
FINISH_TONES = {
    'mist-blue': ((104, 132, 150), (177, 200, 214)),
    'sage': ((101, 129, 111), (175, 198, 180)),
    'lavender': ((126, 112, 156), (208, 192, 230)),
}
FINISHES = (*MODES, *FINISH_TONES)
JOURNEYS = ('first-run', 'interactive-tour')
POSTERS = ('overview', 'day', 'schedule', 'journal', 'teacher', 'personalization', *JOURNEYS)


def poster_path(name, mode):
    # Keep the established public filename for the original appearance of each poster.
    original = 'dark' if name == 'schedule' else 'light'
    suffix = '' if mode == original else '-' + mode
    return f'mockups/{name}{suffix}.webp'
