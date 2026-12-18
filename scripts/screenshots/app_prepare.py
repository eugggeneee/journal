"""Instrument the tagged app's own app-screen fixture, without changing production Dart sources."""
import argparse
import os
from pathlib import Path
import subprocess
import sys


def extra_routes(app):
    base = app / "lib/ui/settings"
    return [name for name, file, cls in (
        ("notifications", "alert_settings.dart", "AlertSettingsPage"),
        ("widgets-settings", "widget_settings.dart", "WidgetSettingsPage"))
        if (base / file).is_file() and f"class {cls} " in (base / file).read_text()]


def inject(source, app):
    def replace_one(before, after):
        nonlocal source
        if source.count(before) != 1:
            raise ValueError("Unsupported app-screen fixture; review the new source recipe: " + before)
        source = source.replace(before, after)
    marker = "      await page('$brightness/data', const DataSettingsPage());"
    extras = extra_routes(app)
    lines = [marker]
    if "notifications" in extras:
        lines.append("      await page('$brightness/notifications', const AlertSettingsPage());")
    if "widgets-settings" in extras:
        imp = "import 'package:journal/ui/settings/theme_page.dart';"
        replace_one(imp, imp + "\nimport 'package:journal/ui/settings/widget_settings.dart';")
        lines.append("      await page('$brightness/widgets-settings', const WidgetSettingsPage());")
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
    from app_route_inventory import audit
    audit(app)  # Fail on new, unregistered public menus before an expensive native build.
    subprocess.run([sys.executable, str(app / "scripts/screenshots/prepare.py"), str(app)],
                   env={**os.environ, "JOURNAL_ALLOW_SOURCE_CHECKOUT":"1"}, check=True)
    harness = app / "integration_test/journal_screens_test.dart"
    from app_states import inject as inject_additional_states
    harness.write_text(inject_additional_states(inject(harness.read_text(), app),app))

if __name__ == "__main__":
    main()
