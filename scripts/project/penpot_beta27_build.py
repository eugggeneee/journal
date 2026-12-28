"""Standalone beta.27 builder using the exact pinned capture recipe."""
from pathlib import Path
import argparse
import json

import append_beta25 as builder

TAG = "v1.1.1-beta.27"
BASE_SHA = "9e5130f3be8f7c55e1bd367d953f4614e534515f020b59f57eabd5cdfc9d8021"
BASE_PAGES = 76


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("base", "app", "recipe-root", "root", "widgets", "output", "manifest"):
        parser.add_argument("--" + name, type=Path, required=True)
    for name in ("source", "recipe", "key"):
        parser.add_argument("--" + name, required=True)
    args = parser.parse_args()
    captures, receipts = builder.verified_inputs(args.app, args.recipe_root, args.root, TAG,
                                                 args.source, args.recipe, args.key,
                                                 expected_tag=TAG, expected_source=args.source)
    from penpot_beta25_widgets import load_widgets
    rows, proofs = load_widgets(args.widgets, args.source, app=args.app, require_motif_editor=True)
    result = builder.append(args.base, args.output, args.manifest, captures, receipts,
                            dict(tag=TAG, source=args.source, recipe=args.recipe, releaseKey=args.key),
                            widget_rows=rows, widget_receipts=proofs, expected_sha=BASE_SHA,
                            expected_base_pages=BASE_PAGES, expected_tag=TAG, expected_source=args.source)
    print(json.dumps({k: result[k] for k in ("nativeImageCount", "widgetImageCount", "outputBytes",
                                           "outputSHA256", "newPages")}, sort_keys=True))


if __name__ == "__main__":
    main()
