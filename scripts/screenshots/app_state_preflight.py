"""Generate fast Flutter host navigation QA in a detached checkout (never emits gallery images).

Run from that checkout: flutter test --dart-define=JOURNAL_CLOCK=2026-11-18T11:10:00
 --dart-define=JOURNAL_PREFLIGHT_PLATFORM=ios test/journal_app_state_preflight_test.dart
Repeat with android. Native-runner/PNG evidence is an independent, mandatory gate.
"""
import argparse
from pathlib import Path
import app_prepare
import app_states
from android_app import CAPTURE_DPR, SIZE as ANDROID_SIZE

def make(app):
    source=(app/"scripts/screenshots/scenes.dart.in").read_text()
    fixture=app_states.inject(app_prepare.inject(source,app),app)
    start=fixture.index('      Future<void> leave()')
    # Stable predates reminders; in every case extended block is immediately followed by a legacy action.
    end=fixture.index("\n      }\n\n",start)
    native=fixture[start:end]
    base=fixture[:fixture.index("      if (const bool.fromEnvironment('JOURNAL_APP_SMOKE'))")]
    base=base.replace("import 'package:integration_test/integration_test.dart';",
                      "import 'package:flutter/foundation.dart';")
    base=base.replace("IntegrationTestWidgetsFlutterBinding.ensureInitialized();",
                      "TestWidgetsFlutterBinding.ensureInitialized();")
    base=base.replace("    final store = await fixture();", """    const target=String.fromEnvironment('JOURNAL_PREFLIGHT_PLATFORM',defaultValue:'ios');
    debugDefaultTargetPlatformOverride = target=='ios' ? TargetPlatform.iOS : TargetPlatform.android;
    tester.view.physicalSize=target=='ios'?const Size(1206,2622):const Size(@WIDTH@,@HEIGHT@);
    tester.view.devicePixelRatio=target=='ios'?3:@DPR@;
    addTearDown(() { tester.view.reset(); debugDefaultTargetPlatformOverride=null; });
    final seen=<String>{};
    final store = await fixture();""")
    base=base.replace('@WIDTH@',str(ANDROID_SIZE[0])).replace('@HEIGHT@',str(ANDROID_SIZE[1])).replace('@DPR@',str(CAPTURE_DPR))
    a=base.index("      final request = await client.postUrl")
    b=base.index("\n    }",a)
    base=base[:a]+"""      expect(seen.add(name),isTrue,reason:'duplicate $name');
      print('STATE_OK $name');"""+base[b:]
    want=", ".join(repr(x) for x in app_states.extra_scenes(app))
    return base+"      {\n"+native+"""\n      }
      await tester.pumpWidget(const SizedBox.shrink()); await settle();
    }
    expect(seen, {for(final mode in ['light','dark']) for(final scene in ["""+want+"""]) '$mode/$scene'});
    store.dispose();
    client.close(force:true);
  }, timeout:const Timeout(Duration(minutes:8)));
}
"""
def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app",type=Path);args=parser.parse_args();app=args.app.resolve()
    if app==Path(__file__).resolve().parents[2] or not (app/".git").exists():
        parser.error("Use a separate detached QA checkout")
    (app/"test").mkdir(exist_ok=True)
    (app/"test/journal_app_state_preflight_test.dart").write_text(make(app))
if __name__=="__main__":main()
