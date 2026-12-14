"""Render the production StudyView in an iPhone 17 Simulator host."""
from pathlib import Path
import platform
import plistlib
import subprocess
import sys
import time

here = Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent))
from record import create_device, run

sys.path.insert(0,str(here.parents[1]/'widgets'))
from install import CARDS, resources

dest = Path('capture').resolve()
dest.mkdir(exist_ok=True)
bundle = Path('Gallery.app').resolve()
bundle.mkdir(exist_ok=True)
resources(bundle, CARDS)
(bundle/'Info.plist').write_bytes(plistlib.dumps(dict(
    CFBundleIdentifier='eugggeneee.gallery',CFBundleName='Gallery',CFBundleVersion='1',
    CFBundleExecutable='Gallery',CFBundlePackageType='APPL',CFBundleShortVersionString='1.0',
    UIAppFonts=['JournalTimerDigits-Regular.ttf'],LSRequiresIPhoneOS=True,MinimumOSVersion='17.0',UIDeviceFamily=[1],UILaunchScreen={})))
# WidgetKit supplies the family and container outside the view in production.
swift = (here.parents[1]/'widgets/JournalWidgets.swift').read_text()
swift = swift.split('private struct CardWidget')[0]
swift = swift.replace(r'@Environment(\.widgetFamily) private var family', 'let family: WidgetFamily')
swift = swift.replace('.containerBackground(for: .widget) { color(role) }','.background(family == .systemSmall || family == .systemMedium ? color(role) : Color.clear)')
swift = swift.replace('s.mode == 2 || (s.mode == 0 && scheme == .dark)','scheme == .dark')
Path('Capture.swift').write_text(swift+(here/'Gallery.swift').read_text())
(bundle/'sample.json').write_bytes((here/'sample.json').read_bytes())
sdk = run('xcrun','--sdk','iphonesimulator','--show-sdk-path')
subprocess.run(['xcrun','--sdk','iphonesimulator','swiftc','-sdk',sdk,'-parse-as-library',
                '-target',platform.machine()+'-apple-ios17.0-simulator','Capture.swift',
                '-o',str(bundle/'Gallery')],check=True)
run('codesign','--force','--sign','-',str(bundle))
device,info = create_device('iPhone 17')
try:
    run('xcrun','simctl','install',device,str(bundle))
    for mode in ('light','dark'):
        for page in range(5):
            run('xcrun','simctl','launch','--terminate-running-process',device,'eugggeneee.gallery',
                '-mode',mode,'-page',str(page))
            time.sleep(3)
            run('xcrun','simctl','io',device,'screenshot',str(dest/f'iphone-{mode}-{page}.png'))
finally:
    run('xcrun','simctl','shutdown',device)
    run('xcrun','simctl','delete',device)
