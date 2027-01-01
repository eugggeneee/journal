"""Route capture-fixture gestures through Flutter's device event path, not its pointer painter."""
import re


# WidgetTester labels its pointer stream as TestBindingEventSource.test. On a
# live binding that also paints a 5%-radius circle and cross in the app window.
# LiveWidgetController uses the same recognizers, finders, coordinates, pointer
# IDs and timings, but sends events to the device path. No PNG pixel is edited.
_ACTIONS = ('tap','tapAt','tapOnText','press','longPress','longPressAt','drag','dragFrom',
            'timedDrag','timedDragFrom','fling','flingFrom','startGesture','createGesture',
            'dragUntilVisible','scrollUntilVisible','trackpadFling','trackpadFlingFrom')
_INIT='IntegrationTestWidgetsFlutterBinding.ensureInitialized();'


def native_input(source, *, registered=False, fully_live=False):
    """Instrument one completed Dart fixture, including its top-level helpers.

    registered is only for a separate imported library whose owning main
    initializes the shared binding (joint iPhone portrait + landscape).
    """
    if source.count(_INIT) != int(not registered) or (registered and fully_live):
        raise ValueError('Unrecognized native capture binding')
    callbacks=list(re.finditer(r"testWidgets\([^\n]*, \((tester|t)\) async \{",source))
    if len(callbacks)!=1:
        raise ValueError('Expected one native fixture test callback')
    callback=callbacks[0]
    tester=callback[1]
    if not fully_live:
        # Fail the entire gallery test if a helper reintroduces Flutter's test
        # pointer stream. Do not mask the captured pixels or swallow an event.
        guard=f"""
    var paintedTestInput = 0;
    void checkInputSource(Object _) {{
      if ({tester}.binding.pointerEventSource == TestBindingEventSource.test) paintedTestInput++;
    }}
    {tester}.binding.pointerRouter.addGlobalRoute(checkInputSource);
    addTearDown(() {{
      {tester}.binding.pointerRouter.removeGlobalRoute(checkInputSource);
      expect(paintedTestInput, 0, reason: 'Gallery gestures must not activate the test-pointer painter');
    }});"""
        source=source[:callback.end()]+guard+source[callback.end():]
    if not registered:
        policy=('\n    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive' if fully_live else '')
        source=source.replace(_INIT,_INIT[:-1]+policy+'\n    ..shouldPropagateDevicePointerEvents = true;')
    # The complete native gallery has a top-level _gradeCalculator(WidgetTester
    # tester, ...) as well as a testWidgets callback. A callback-local variable
    # would be out of scope there. WidgetController's nextPointer is static;
    # constructing the public wrapper does not reset or synthesize pointer IDs.
    pattern=r'\b'+tester+r'\.('+'|'.join(_ACTIONS)+r')\b'
    if fully_live:
        controller=f'LiveWidgetController({tester}.binding)'
    else:
        # LiveWidgetController's default pump waits for endOfFrame after
        # scheduleFrame, but the normal live test binding can skip that frame.
        # Delegate frame advancement to WidgetTester while keeping the actual
        # native/device pointer path for *all* inherited gestures (including
        # scrollUntilVisible's own virtual pump). Preserve both frame policies.
        controller=f'_JournalCaptureController({tester})'
        # The standalone wide template imports the same widgets twice via
        # material_ui (joint and video fixtures already omit this import).
        # Keep historical templates intact and remove only this proven
        # redundant import when compiling the standalone gallery fixture.
        widgets_import = "import 'package:flutter/widgets.dart';\n"
        if (not registered and "testWidgets('Пак Journal · landscape'," in source
                and "import 'package:material_ui/material_ui.dart';\n" in source):
            if source.count(widgets_import)>1:
                raise ValueError('Ambiguous native landscape imports')
            source=source.replace(widgets_import,'')
        source += '''\nclass _JournalCaptureController extends LiveWidgetController {
  _JournalCaptureController(this.tester) : super(tester.binding);
  final WidgetTester tester;

  @override
  Future<void> pump([Duration? duration]) => tester.pump(duration);
}
'''
    source,count=re.subn(pattern,rf'{controller}.\1',source)
    if not count:
        raise ValueError('No native capture gestures')
    return source


def prepare_gallery_input(target):
    target.write_text(native_input(target.read_text(encoding='utf-8')),encoding='utf-8')
