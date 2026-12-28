"""Prepare probe-only sources/assets. Production renderers are never rewritten to make tests pass."""
import argparse, json, plistlib, shutil, subprocess
from pathlib import Path
from xml.etree import ElementTree as ET
from cases_v2 import bundle, ROOT

HERE=Path(__file__).resolve().parent
NS='http://schemas.android.com/apk/res/android'
ET.register_namespace('android',NS)
def assets(folder):
    folder.mkdir(parents=True,exist_ok=True)
    (folder/'journal-widget-probe.json').write_text(json.dumps(bundle(),ensure_ascii=False,separators=(',',':')),encoding='utf-8')
def android(root=ROOT, predecessor=False):
    source=root/'android/app/src/debug'
    mf=source/'AndroidManifest.xml'; tree=ET.parse(mf); r=tree.getroot()
    app=r.find('application')
    if app is None: app=ET.SubElement(r,'application')
    a=f'{{{NS}}}name';package='eugggeneee.journal'
    for name in (('PinBeforeV2',) if predecessor else ('Probe','PinBeforeV2')):
        full=package+'.'+name
        if not any(n.get(a)==full for n in app.findall('activity')):
            ET.SubElement(app,'activity',{a:full,f'{{{NS}}}exported':'true',f'{{{NS}}}theme':'@android:style/Theme.Material.NoActionBar'})
    tree.write(mf,encoding='utf-8',xml_declaration=True)
    dst=source/'java/eugggeneee/journal';dst.mkdir(parents=True,exist_ok=True)
    for name in (('PinBeforeV2.java',) if predecessor else ('Probe.java','PinBeforeV2.java','JournalDayRailTruth.java')): shutil.copyfile(HERE/name,dst/name)
    if not predecessor:
        for name in ('JournalWidgetTruthProbe.java','JournalWidgetPluralProbe.java','JournalWidgetDraftProbe.java'):
            shutil.copyfile(ROOT/'test/project'/name,dst/name)
        assets(source/'assets')
def apple(out):
    app=out/'Probe.app';assets(app)
    # Use the same generated, unmodified extension source as release CI. DEBUG
    # flags select only the test entry point, not an alternative design.
    with (out/'Extension.swift').open('w',encoding='utf-8') as f:
        subprocess.run(['python3',str(ROOT/'scripts/widgets/install.py'),'swift'],cwd=ROOT,stdout=f,check=True)
    shutil.copyfile(HERE/'Probe.swift',out/'Probe.swift')
    fname='JournalTimerDigits-Regular.ttf'
    shutil.copyfile(ROOT/'assets/fonts'/fname,app/fname)
    (app/'RobotoFlex.ttf').unlink(missing_ok=True)
    info=dict(CFBundleExecutable='Probe',CFBundleName='Journal Widgets QA',CFBundlePackageType='APPL',
         CFBundleIdentifier='org.journalqa.widgets.v2',CFBundleShortVersionString='1.0',CFBundleVersion='2',
         MinimumOSVersion='17.0',UIDeviceFamily=[1,2],UILaunchScreen={},
         UIAppFonts=['JournalTimerDigits-Regular.ttf'])
    (app/'Info.plist').write_bytes(plistlib.dumps(info))
if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('platform',choices=('apple','android','predecessor','data'));p.add_argument('--out',type=Path,default=Path('.'));a=p.parse_args()
    {'apple':lambda:apple(a.out.resolve()),'android':android,'predecessor':lambda:android(a.out.resolve(),True),'data':lambda:assets(a.out)}[a.platform]()
