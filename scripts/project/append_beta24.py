"""Append the exact beta.24 app and widget originals to the historical Penpot archive.

Both receipt verifiers run before assembly. This does not publish an atlas.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path

from append_beta23 import append, verified_inputs

TAG="v1.1.1-beta.24"


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    for name in ("base","app","root","native-root","output","manifest"):
        parser.add_argument("--"+name,type=Path,required=True)
    parser.add_argument("--recipe-root",type=Path)
    for name in ("tag","source","recipe","key"):
        parser.add_argument("--"+name,required=True)
    args=parser.parse_args()
    app=args.app.resolve()
    recipe_root=(args.recipe_root or app).resolve()
    captures,receipts=verified_inputs(app,recipe_root,args.root.resolve(),args.tag,args.source,args.recipe,args.key,expected_tag=TAG)
    # Native release receipts are independent from app-gallery receipts.
    from penpot_native_receipts import verified_widget_inputs
    widgets,native_receipts=verified_widget_inputs(args.native_root.resolve(),args.source)
    result=append(args.base,args.output,args.manifest,captures,receipts,
                  dict(tag=args.tag,source=args.source,recipe=args.recipe,releaseKey=args.key),
                  widget_rows=widgets,native_receipts=native_receipts,native_root=args.native_root.resolve(),current_first=True)
    print(json.dumps({k:result[k] for k in ("nativeImageCount","appImageCount","widgetImageCount",
                                           "newPages","outputSHA256","outputBytes")},sort_keys=True))


if __name__=="__main__":
    main()
