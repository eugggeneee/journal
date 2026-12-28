"""App-only originals; release, recipe, geometry and route must all match before reuse.

On a read-only runner: seal <source staging> into <clean output>. On every restore,
assembly and write-enabled job: verify the exact file set and raw hashes again.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import stat
from pathlib import Path
from app_prepare import extra_routes, capture_artwork_variant
from app_release import SHA, TAGS
from landscape_spec import PROFILES, SCENES as WIDE
from pack import names as legacy_names

MODES = ("light", "dark")
SIZES = {"portrait":(1206,2622), "iphone":(2622,1206), "ipad":(2360,1640), "android":(1080,2424)}
DIRS = {"portrait":"ios/portrait", "iphone":"ios/landscape/iphone", "ipad":"ios/landscape/ipad", "android":"android/portrait"}
ANDROID_WIDE = {"pixel": (2424,1080), "tablet": (2560,1600)}
SIZES.update(ANDROID_WIDE)
DIRS.update({model: f"android/landscape/{model}" for model in ANDROID_WIDE})
ANDROID = {"android", *ANDROID_WIDE}
FONTS = {f"fonts/roboto-{v}.ttf" for v in ("black","bold","medium")}
LIMIT = 48*1024*1024


def digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file,"sha256").hexdigest() if hasattr(hashlib,"file_digest") else hashlib.sha256(file.read()).hexdigest()


def scenes(app):
    from app_supplement_identity import shard
    n = shard()
    if n is not None:
        from app_home_supplement import scenes as supplement_scenes
        return sorted(supplement_scenes(n))
    ids = json.loads((app / "assets/icons/icons.json").read_text())
    if not ids or not all(isinstance(s,str) and re.fullmatch(r"[A-Za-z0-9-]+",s) for s in ids):
        raise ValueError("Invalid app palette")
    from app_states import extra_scenes
    catalog = set(legacy_names(ids)) | set(extra_routes(app)) | set(extra_scenes(app))
    if any(re.search(r"widget|launcher|springboard|lock-screen", name, re.I) for name in catalog):
        raise ValueError("Only Journal app screens can be captured")
    return sorted(catalog)


def required(app, profile, smoke):
    from app_supplement_identity import shard, scene_set
    n = shard()
    if n is not None:
        if smoke or profile not in ('portrait','android'):
            raise ValueError('Supplement requires isolated full portrait capture')
        return set(scene_set(n))
    if smoke and profile not in ("android","portrait"):
        raise ValueError("Smoke only supports portrait phones")
    if smoke:
        return {"light/home-default.png"}
    suite = WIDE if profile in PROFILES or profile in ANDROID_WIDE else scenes(app)
    return {f"{m}/{scene}.png" for m in MODES for scene in suite}


def identity(tag, source, recipe, key, profile, smoke):
    if (not any(p.fullmatch(tag) for p in TAGS.values()) or not SHA.fullmatch(source)
            or not SHA.fullmatch(recipe) or not re.fullmatch("[0-9a-f]{64}",key) or profile not in DIRS):
        raise ValueError("Invalid capture identity")
    from app_supplement_identity import scope
    extra_scope=scope(tag, source, recipe, key, profile, smoke)
    return dict(schema="journal-app-originals-v1",tag=tag,source=source,recipe=recipe,releaseKey=key,
                profile=profile,scope=extra_scope or ("smoke" if smoke else "full"))


def walk(root):
    if root.is_symlink() or not root.is_dir():
        raise ValueError("Missing or linked root")
    found=set()
    for path in root.rglob("*"):
        mode=path.lstat().st_mode
        if stat.S_ISREG(mode):
            if not 0 < path.stat().st_size <= LIMIT:
                raise ValueError(f"Unreasonable size: {path.name}")
            found.add(path.relative_to(root).as_posix())
        elif not stat.S_ISDIR(mode):
            raise ValueError(f"Forbidden file type: {path.name}")
    return found


def png(path, size, decode):
    import struct
    with path.open("rb") as f:
        h=f.read(24)
    if len(h)!=24 or h[:16]!=bytes.fromhex("89504e470d0a1a0a0000000d49484452") or struct.unpack(">II",h[16:])!=size:
        raise ValueError(f"Wrong native PNG size or format: {path.name}")
    if decode:
        from PIL import Image, ImageStat
        with Image.open(path) as im:
            im.verify()
        with Image.open(path) as im:
            im.load()
            # Status bars alone don't qualify a blank screen.
            w,h=im.size
            patch=im.crop((w//12,h//8,11*w//12,7*h//8)).convert("L")
            if ImageStat.Stat(patch).stddev[0] < 2:
                raise ValueError(f"Blank app content: {path.name}")


def verify_device(root, profile):
    device=json.loads((root / "device.json").read_text())
    if profile in ANDROID_WIDE:
        tablet = profile == "tablet"
        width, height = SIZES[profile]
        view = device.get("flutterView", {})
        if (device.get("model") != ("Pixel Tablet" if tablet else "Pixel 10")
                or device.get("profile") != ("pixel_tablet" if tablet else "pixel_10")
                or device.get("environment") != "Android Emulator" or device.get("api") != "36"
                or device.get("orientation") != "landscape"
                or (device.get("width"),device.get("height")) != (width,height)
                or view.get("widthPixels") != width or view.get("heightPixels") != height
                or view.get("devicePixelRatio") != 2.0):
            raise ValueError("Wrong landscape Android profile or viewport")
    elif profile=="android":
        if (device.get("model") not in {"Pixel 10","Google Pixel 10"} or device.get("environment")!="Android Emulator"
            or device.get("profile")!="pixel_10" or not device.get("os") or
            (device.get("width"),device.get("height")) != SIZES[profile]):
            raise ValueError("Unverified Pixel emulator profile")
        settings=device.get("screenSettings",{})
        view=device.get("flutterView",{})
        if (settings!={"setting":"android-window-manager-display-size","physicalDensityDpi":420,"effectiveDensityDpi":400}
                or view.get("widthPixels")!=1080 or view.get("logicalWidthDp")!=432
                or view.get("devicePixelRatio")!=2.5):
            raise ValueError("Missing or mislabeled system display-size/Flutter viewport proof")
    else:
        model="iPad (A16)" if profile=="ipad" else "iPhone 17"
        if device.get("model")!=model or device.get("environment")!="iOS Simulator" or device.get("os")!="26.2":
            raise ValueError("Wrong model/runtime for the supplied gallery frames")
        if profile in PROFILES and ((device.get("width"),device.get("height")) != SIZES[profile]
                                    or device.get("orientation")!="landscapeRight"):
            raise ValueError("Wrong landscape geometry")
    return device


def directories(root, expected):
    allowed={str(p) for name in expected for p in Path(name).parents}
    if any(p.is_dir() and p.relative_to(root).as_posix() not in allowed for p in root.rglob("*")):
        raise ValueError("Unexpected directory in app archive")


def artwork_context_proof(root, images):
    """All ten motifs must change actual app pixels in each fixed context/theme.

    Compare decoded RGBA, not encoded PNG bytes or file metadata. Exclude
    system status/navigation chrome so their incidental repaint cannot stand
    in for a visible decorative change in the real screen.
    """
    from PIL import Image
    from app_states import ARTWORK_CONTEXTS
    variants=tuple(range(1,11))
    expected={f"{mode}/{context}-{index:02d}.png" for mode in MODES
              for context in ARTWORK_CONTEXTS for index in variants}
    if not expected <= set(images):
        raise ValueError("Incomplete native artwork catalogue: "+str(sorted(expected-set(images))))
    for mode in MODES:
        for context in ARTWORK_CONTEXTS:
            pixels=set()
            for index in variants:
                path=root/f"{mode}/{context}-{index:02d}.png"
                with Image.open(path) as im:
                    im.load()
                    width,height=im.size
                    area=im.convert("RGBA").crop((0,round(height*.075),width,round(height*.88)))
                    pixels.add(hashlib.sha256(area.tobytes()).hexdigest())
            if len(pixels)!=len(variants):
                raise ValueError(f"Duplicate visible native artwork: {mode}/{context}")
    return dict(variantsPerContext=len(variants),contexts=list(ARTWORK_CONTEXTS),
                themes=list(MODES),verifiedScreens=len(expected),
                comparison="decoded RGBA content excluding system chrome")


def contents(root, app, ident, decode):
    profile=ident["profile"]
    smoke=ident["scope"]=="smoke"
    from app_supplement_identity import scope, proof_fields
    supplement=scope(ident['tag'],ident['source'],ident['recipe'],ident['releaseKey'],profile,smoke)
    if ident['scope'] != (supplement or ('smoke' if smoke else 'full')):
        raise ValueError('Mismatched or missing supplement scope')
    images=required(app,profile,smoke)
    extras={"device.json","proof.json"}
    if profile in ("portrait","android") and not smoke:
        extras |= FONTS
    actual=walk(root) - {"capture.json"}
    directories(root,images|extras)
    if actual != images | extras:
        raise ValueError(f"{profile}: missing={sorted((images|extras)-actual)} unexpected={sorted(actual-(images|extras))}")
    device=verify_device(root,profile)
    for name in sorted(images):
        png(root / name,SIZES[profile],decode)
    hashes={name:digest(root/name) for name in sorted(actual)}
    if profile in ANDROID:
        proof=json.loads((root/"proof.json").read_text())
        if (proof.get("tag")!=ident["tag"] or proof.get("sourceSHA")!=ident["source"] or
            proof.get("recipeSHA")!=ident["recipe"] or proof.get("deviceSHA256")!=hashes["device.json"]
                or proof.get("method")!="adb exec-out screencap -p" or proof.get("files")!={n:hashes[n] for n in images}):
            raise ValueError("Android native receipts do not match")
    else:
        proof=json.loads((root/"proof.json").read_text())
        if (proof.get("tag")!=ident["tag"] or proof.get("sourceSHA")!=ident["source"]
                or proof.get("recipeSHA")!=ident["recipe"] or proof.get("model")!=device["model"]
                or proof.get("bundleID")!="eugggeneee.journal" or proof.get("runtime")!="com.apple.CoreSimulator.SimRuntime.iOS-26-2"
                or proof.get("method")!="simctl io after settled app test callback" or
                not re.fullmatch(r"[a-fA-F0-9-]{36}",proof.get("udid","")) or
                not isinstance(proof.get("installedSHA256"),dict) or len(proof["installedSHA256"])<3 or
                not all(re.fullmatch(r"[a-f0-9]{64}",v) for v in proof["installedSHA256"].values())):
            raise ValueError("iOS native session/install receipt does not match")
    supplement_proof=proof_fields(app)
    if supplement is not None:
        if not supplement_proof or any(proof.get(k)!=v for k,v in supplement_proof.items()) or proof.get('fixtureSHA256')!=supplement_proof['supplementFixtureSha256']:
            raise ValueError('Actual native fixture or supplement registry does not match exact recipe')
    elif any(k in proof for k in ('supplementShard','supplementSceneSetSha256','supplementFixtureSha256')):
        raise ValueError('Supplement evidence cannot be used as ordinary native gallery')
    variant = capture_artwork_variant(app)
    if variant is not None and (type(proof.get("artworkVariant")) is not int or proof["artworkVariant"] != variant):
        raise ValueError("Native gallery capture lacks exact deterministic artwork variant proof")
    if not smoke:
        for rel in images:
            if rel.startswith("light/") and hashes[rel]==hashes["dark/"+rel[6:]]:
                raise ValueError("Light/dark native captures are identical: "+rel)
    if supplement is None and not smoke and profile in ("portrait", "android"):
        for mode in MODES:
            keys=[f"{mode}/{s}.png" for s in ("schedule","weekend-strip","weekend-strip-selected")]
            if len({hashes[n] for n in keys})!=3:
                raise ValueError(f"{mode}: duplicate ordinary, Sunday or Saturday state")
    data={**ident,"device":device,"sceneCount":len(images),"files":hashes}
    if supplement is not None:
        data['supplementProof']=supplement_proof
    if supplement is None and not smoke and profile in ("portrait","android"):
        from app_states import available
        if "artwork" in available(app):
            data["artworkProof"]=artwork_context_proof(root,images)
    return data


def seal(raw, out, app, ident):
    if out.exists():
        raise ValueError("Destination must be new")
    data=contents(raw,app,ident,True)
    out.mkdir(parents=True)
    for rel in data["files"]:
        target=out/rel
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(raw/rel,target)
    (out/"capture.json").write_text(json.dumps(data,sort_keys=True,ensure_ascii=False,indent=2)+"\n")
    verify(out,app,ident)


def verify(root, app, ident):
    data=contents(root,app,ident,False)
    if data!=json.loads((root/"capture.json").read_text()):
        raise ValueError("Sealed raw hashes or identity do not match: "+str(root))
    return data


def complete(root, app, base_id, profiles):
    expected=set()
    summary={}
    for profile in profiles:
        prefix=DIRS[profile]
        item=verify(root/prefix,app,{**base_id,"profile":profile})
        expected |= {prefix+"/"+name for name in set(item["files"])|{"capture.json"}}
        summary[profile]=item["sceneCount"]
    directories(root,expected)
    if walk(root)!=expected:
        raise ValueError("Unexpected data outside verified platform shards")
    print(json.dumps(summary,sort_keys=True))
    return summary


def legacy_view(root,out,app,has_wide):
    # A legacy consumer deliberately receives only its published layout, never extra routes.
    portrait=root/DIRS["portrait"]
    ids=json.loads((app/"assets/icons/icons.json").read_text())
    rels={"device.json"}|FONTS|{f"{mode}/{scene}.png" for mode in MODES for scene in legacy_names(ids)}
    mappings=[(portrait/n,out/n) for n in rels]
    if has_wide:
        from landscape_spec import COMPACT_MODE,COMPACT_SCENES
        for profile,name in COMPACT_SCENES.items():
            for n in ("device.json",f"{COMPACT_MODE}/{name}.png"):
                mappings.append((root/DIRS[profile]/n,out/"landscape"/profile/n))
    for src,dst in mappings:
        dst.parent.mkdir(parents=True,exist_ok=True)
        os.link(src,dst) if src.stat().st_dev==dst.parent.stat().st_dev else shutil.copyfile(src,dst)


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("verb",choices=("plan","seal","verify","complete","legacy"))
    parser.add_argument("--app",type=Path,required=True)
    parser.add_argument("--root",type=Path)
    parser.add_argument("--out",type=Path)
    parser.add_argument("--profile",choices=DIRS,default="portrait")
    parser.add_argument("--smoke",action="store_true")
    parser.add_argument("--platform",choices=("ios","android"))
    parser.add_argument("--wide",action="store_true")
    parser.add_argument("--tag",default=os.getenv("TAG",""))
    parser.add_argument("--source",default=os.getenv("SOURCE_SHA",""))
    parser.add_argument("--recipe",default=os.getenv("RECIPE_SHA",""))
    parser.add_argument("--key",default=os.getenv("RELEASE_KEY",""))
    args=parser.parse_args()
    ident=identity(args.tag,args.source,args.recipe,args.key,args.profile,args.smoke)
    profiles=["portrait","android"]+ (["iphone","ipad",*ANDROID_WIDE] if args.wide and not args.smoke else [])
    if args.platform:
        profiles = [p for p in profiles if (p in ANDROID) == (args.platform=="android")]
    if args.verb=="plan":
        print(json.dumps({DIRS[p]:sorted(required(args.app,p,args.smoke)) for p in profiles},indent=2)); return
    if not args.root:
        parser.error("--root required")
    if args.verb in ("seal","legacy") and not args.out:
        parser.error("--out required")
    if args.verb=="seal":
        seal(args.root,args.out,args.app,ident)
    elif args.verb=="verify":
        verify(args.root,args.app,ident)
    elif args.verb=="complete":
        complete(args.root,args.app,ident,profiles)
    elif args.verb=="legacy":
        if ident['scope'].startswith('motif-supplement-'):
            parser.error('An isolated supplement must never produce a public gallery')
        complete(args.root,args.app,ident,profiles)
        legacy_view(args.root,args.out,args.app,args.wide)
if __name__=="__main__":
    main()
