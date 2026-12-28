"""Instrument the tagged app's own app-screen fixture, without changing production Dart sources."""
import argparse
import os
from pathlib import Path
import subprocess
import sys


def capture_clock(app):
    # Keep the historical local fixture for tags before the college clock.
    dates = Path(app) / "lib/core/dates.dart"
    if dates.is_file() and "DateTime studyDay(" in dates.read_text():
        return "2026-11-18T08:10:00Z"  # 11:10 Europe/Minsk
    return "2026-11-18T11:10:00"


def capture_artwork_variant(app):
    """Use one explicitly recorded motif in native galleries, never release builds."""
    source = Path(app) / "lib/ui/kit/foundation/journal_artwork.dart"
    if not source.is_file():
        return None  # Historical tagged source had fixed artwork already.
    if "'JOURNAL_ARTWORK_VARIANT'" not in source.read_text():
        raise ValueError("Artwork source does not expose the reviewed capture-only variant")
    return 0


def capture_artwork_args(app):
    variant = capture_artwork_variant(app)
    return [f"--dart-define=JOURNAL_ARTWORK_VARIANT={variant}"] if variant is not None else []


def extra_routes(app):
    source = app / "lib/ui/settings/alert_settings.dart"
    if source.is_file() and "class AlertSettingsPage " in source.read_text():
        return ["notifications"]
    return []


def inject(source, app):
    def replace_one(before, after):
        nonlocal source
        if source.count(before) != 1:
            raise ValueError("Unsupported app-screen fixture; review the new source recipe: " + before)
        source = source.replace(before, after)
    # The tagged beta.17 fixture predates strict recovery. Both orientations
    # import fixture() from this test file. Never edit the tagged app's store.
    legacy='{"version":3,"settings":{"followThemeIcon":false}}'
    if legacy in source:
        replace_one(legacy, legacy[:-1]+',"grades":[],"absences":[],"marks":[],"tasks":[]}')
    marker = "      await page('$brightness/data', const DataSettingsPage());"
    extras = extra_routes(app)
    lines = [marker]
    if "notifications" in extras:
        lines.append("      await page('$brightness/notifications', const AlertSettingsPage());")
    replace_one(marker, "\n".join(lines))
    before = "      for (final theme in AppPalette.choices) {"
    replace_one(before, """      if (const bool.fromEnvironment('JOURNAL_APP_SMOKE')) {
        store.setThemeColor('default');
        expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
        await shot('light/home-default');
        await tester.pumpWidget(const SizedBox.shrink());
        client.close(force: true);
        store.dispose();
        return;
      }
""" + before)
    # Historically 'weekend-strip' captured no transition after the ordinary schedule.
    old = "      await shot('$brightness/weekend-strip');"
    replace_one(old, "")
    mark = "      final saturday = day.add(const Duration(days: 3));"
    replace_one(mark, """      final sunday = day.add(const Duration(days: 4));
      final sundayCell = dateCell(sunday);
      await tester.ensureVisible(sundayCell.first);
      await tester.tap(sundayCell.first);
      await settle();
      expect(tester.widget<CalendarDate>(sundayCell.first).selected, isTrue);
      await shot('$brightness/weekend-strip');
""" + mark)
    return source


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("app", type=Path)
    app = parser.parse_args().app.resolve()
    if app == Path(__file__).resolve().parents[2] or not (app / ".git").exists():
        parser.error("Use a separate, detached capture checkout")
    if subprocess.run(["git","-C",str(app),"symbolic-ref","-q","HEAD"],stdout=subprocess.DEVNULL).returncode!=1:
        parser.error("Refusing to instrument a branch; checkout the release commit detached")
    from app_supplement_identity import shard
    supplement = shard()
    if supplement is not None:
        from app_home_supplement import prepare
        prepare(app, supplement)
        return
    from app_route_inventory import audit
    audit(app)  # Fail on new, unregistered public menus before an expensive native build.
    subprocess.run([sys.executable, str(app / "scripts/screenshots/prepare.py"), str(app)],
                   env={**os.environ, "JOURNAL_ALLOW_SOURCE_CHECKOUT":"1"}, check=True)
    harness = app / "integration_test/journal_screens_test.dart"
    from app_states import inject as inject_additional_states
    harness.write_text(inject_additional_states(inject(harness.read_text(), app),app))

if __name__ == "__main__":
    main()
