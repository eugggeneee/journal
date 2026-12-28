"""Resolve poster artwork exclusively from the pinned application checkout."""
from pathlib import Path


def source_logo(app: Path) -> Path:
    """Return the light logo; the renderer finds the matching dark sibling.

    Historical application tags keep their original logo location. Never
    substitute artwork from the current recipe checkout for a tagged source.
    """
    modern = app / 'assets/brand/logo.png'
    legacy = app / 'docs/logo.png'
    dark = modern.with_name('logo-dark.png')
    if modern.is_file() or dark.is_file():
        if not modern.is_file() or not dark.is_file():
            raise FileNotFoundError(f'Incomplete brand artwork pair in source: {modern.parent}')
        return modern
    if legacy.is_file():
        return legacy
    raise FileNotFoundError(f'Missing brand artwork in source: {app}')
