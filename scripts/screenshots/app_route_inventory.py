"""Audit Journal route additions against a reviewed registry; independent of screenshot counts.

Run: python scripts/screenshots/app_route_inventory.py --app /path/to/clean/tag.
Optional --verify-archive checks the protected, unmodified historical .penpot file.
"""
import argparse
import hashlib
import json
from pathlib import Path
import re
from app_states import extra_scenes

REGISTRY=Path(__file__).with_name("app_route_catalog.json")
PAGES=re.compile(r"(?m)^class (\w+Page|OnboardingFlow|WeekView) extends (?:Stateful|Stateless)Widget\b")
ENTRIES=re.compile(r"(?m)^(?:Future<[^\n{]+?>|void) (show[A-Z]\w+|open[A-Z]\w+|pick[A-Z]\w+)\(")

def current(app):
    entries={}
    for file in sorted((app/"lib/ui").rglob("*.dart")):
        text=file.read_text()
        for symbol in PAGES.findall(text)+ENTRIES.findall(text):
            where=file.relative_to(app).as_posix()
            if symbol in entries: raise ValueError(f"Ambiguous route symbol: {symbol}, {entries[symbol]}, {where}")
            entries[symbol]=where
    return entries

def verify_historical_archive(app, record):
    """Use a historical checkout's own catalog only if the archive has moved."""
    root = app.resolve()
    path = root / record["path"]
    if not path.exists():
        historical_catalog = root / "scripts/screenshots/app_route_catalog.json"
        if historical_catalog.is_file():
            historical = json.loads(historical_catalog.read_text())["archive"]
            if historical["sha256"] != record["sha256"]:
                raise ValueError("Historical archive catalog digest differs from the current baseline")
            path = root / historical["path"]
    # A repository-relative file must remain inside this exact source checkout.
    if not path.resolve().is_relative_to(root):
        raise ValueError("Historical Penpot archive path escapes the source checkout")
    if not path.is_file():
        raise ValueError("Historical archive not in current tree; use the pinned historical checkout for replay")
    with path.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != record["sha256"]:
            raise ValueError("Historical Penpot bytes changed; inspect layer changes before accepting a new baseline")


def audit(app, catalog=None, *, verify_archive=False):
    catalog=catalog or json.loads(REGISTRY.read_text())
    actual=current(app)
    if not actual: raise ValueError("No Journal UI source files")
    unknown=sorted(actual.keys()-catalog["routes"].keys())
    if unknown: raise ValueError("Review new UI routes before native capture: "+", ".join(unknown))
    # No previously signed case in the suite vanishes from the release fixture silently.
    extras=set(extra_scenes(app))
    source_scenes=(app/"scripts/screenshots/scenes.dart.in").read_text()
    app_build=int(re.search(r"^version:\s*\S+\+(\d+)\s*$",(app/"pubspec.yaml").read_text(),re.M)[1])
    for symbol in actual:
        spec=catalog["routes"][symbol]
        if spec["kind"]!='captured': continue
        since=spec.get("sinceBuild", 0)
        if type(since) is not int or since < 0:
            raise ValueError(f"{symbol}: invalid reviewed route introduction build")
        if app_build < since: continue
        if spec["scene"] in extras: continue
        if symbol=="WeekView" and "final week = wide && store.settings.weekView;" in (
            app/"lib/ui/schedule/schedule_page.dart").read_text():
            continue  # Public class exists, but unavailable on the portrait phones in this older tag.
        name=spec['scene']
        if name == "notifications":
            # Owned by shared app_prepare.extra_routes, separately source-gated.
            from app_prepare import extra_routes
            if name in extra_routes(app):continue
        if name not in source_scenes and name!="home-default" and not(name.startswith("bells-") and "bells-$key" in source_scenes):
            raise ValueError(f"{symbol} has no approved active route fixture: {name}")
    for baseline in catalog["versions"]:
        if app_build==baseline["build"]:
            if set(baseline["additionalScenes"])!=extras:
                raise ValueError(f"Additional native matrices changed for build {app_build}; review and update ledger")
    if verify_archive:
        verify_historical_archive(app,catalog["archive"])
    return {"build":app_build,"publicRouteSymbols":actual,"additionalScenes":sorted(extras),
            "freshCaptureProfiles":["ios/portrait","android"],"themes":["light","dark"],
            "archiveChecked":bool(verify_archive), "notCountedAsNative":catalog["archivePolicy"]}

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("--app",type=Path,required=True);p.add_argument("--verify-archive",action="store_true")
    args=p.parse_args();print(json.dumps(audit(args.app,verify_archive=args.verify_archive),ensure_ascii=False,indent=2))
if __name__=="__main__":main()
