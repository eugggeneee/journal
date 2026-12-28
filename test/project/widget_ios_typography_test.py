"""Exact widget font asset, role hierarchy, native proof and resource packaging."""
from pathlib import Path
from hashlib import sha256
import plistlib
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT=Path(__file__).resolve().parents[2]
SCRIPTS=ROOT/'scripts/widgets'
TYPE=(SCRIPTS/'ios_v2/JournalWidgetTypography.swift').read_text()
VIEW=(SCRIPTS/'ios_v2/JournalWidgetView.swift').read_text()
RAIL=(SCRIPTS/'ios_v2/JournalDayRail.swift').read_text()
PROBE=(ROOT/'scripts/acceptance/Probe.swift').read_text()
FONT='JournalTimerDigits-Regular.ttf'
DIGEST='66b32ae955f9b535a1ccf6239fa988e6fa195c7306bf26d753452a50ea1e34e6'

class WidgetIOSTypographyTest(unittest.TestCase):
    def test_exact_home_asset_and_postscript(self):
        font=(ROOT/'assets/fonts'/FONT).read_bytes()
        self.assertEqual(sha256(font).hexdigest(),DIGEST)
        tables={tag:offset for tag,_,offset,_ in [struct.unpack_from('>4sIII',font,12+16*i)
                for i in range(struct.unpack_from('>H',font,4)[0])]}
        names=tables[b'name']
        _,count,storage=struct.unpack_from('>HHH',font,names)
        postscript=set()
        for i in range(count):
            platform,_,_,ident,length,offset=struct.unpack_from('>6H',font,names+6+12*i)
            if ident == 6:
                start=names+storage+offset
                postscript.add(font[start:start+length].decode('utf-16-be' if platform in (0,3) else 'mac_roman'))
        self.assertEqual(postscript,{'JournalTimerDigits-Regular'})
        self.assertIn('fontFamily: \'JournalTimerDigits\'',(ROOT/'lib/ui/home/day_card.dart').read_text())
        self.assertIn('asset: assets/fonts/'+FONT,(ROOT/'pubspec.yaml').read_text())
        self.assertIn(DIGEST,PROBE)

    def test_true_countdown_only_and_system_fonts_everywhere_else(self):
        self.assertIn('kind == .now && (card.unit == "мин" || card.unit == "ч:мин")',TYPE)
        self.assertIn('if countdown && JournalTimerFont.available',TYPE)
        self.assertIn('CTFontManagerRegisterFontsForURL',TYPE)
        self.assertIn('@ScaledMetric private var points:CGFloat',TYPE)
        self.assertIn('content.font(.system(size:points,weight:weight))',TYPE)
        self.assertIn('Text(verbatim:value).journalSystemFont',TYPE)
        self.assertNotIn('RobotoFlex',TYPE+VIEW+RAIL)
        self.assertNotIn('card.reading.reduce',VIEW)
        self.assertIn('countdown:JournalTimerFont.isCountdown(card,entry.kind)',VIEW)
        self.assertIn('.accessoryInline:\n            // The system owns',VIEW)
        self.assertIn('accessoryDigits(25)',VIEW)
        self.assertIn('accessoryReadout(bottomH)',VIEW)
        self.assertIn('CTFontGetGlyphsForCharacters',PROBE)
        self.assertIn('(.now,"4","пары",false)',PROBE)
        self.assertIn('(.now,"1:40","ч:мин",true)',PROBE)

    def test_installer_and_native_probe_generate_only_exact_font(self):
        with patch.object(sys,'path',[str(SCRIPTS),*sys.path]):
            import install
            import project
        with tempfile.TemporaryDirectory() as tmp, patch.object(install,'ROOT',Path(tmp)):
            root=Path(tmp)
            runner=root/'ios/Runner';runner.mkdir(parents=True)
            extension=root/'ios/JournalWidgets';extension.mkdir()
            (extension/'RobotoFlex.ttf').write_bytes(b'old-body-font')
            (runner/'Info.plist').write_bytes(plistlib.dumps({}))
            (runner/'AppDelegate.swift').write_text('    return super.application(application)\n'
                                        '    AppIconChannel.register(with: engineBridge.pluginRegistry)\n')
            fonts=root/'assets/fonts';fonts.mkdir(parents=True)
            shutil.copyfile(ROOT/'assets/fonts'/FONT,fonts/FONT)
            with patch.object(project,'embed'):
                for _ in range(2):
                    install.ios()
                    self.assertEqual(sha256((extension/FONT).read_bytes()).hexdigest(),DIGEST)
                    self.assertEqual(plistlib.loads((extension/'Info.plist').read_bytes())['UIAppFonts'],[FONT])
                    self.assertFalse((extension/'RobotoFlex.ttf').exists())
                    source=(extension/'JournalWidgets.swift').read_text()
                    self.assertLess(source.index('enum JournalTimerFont'),source.index('struct JournalWidgetFace'))
                    self.assertNotIn('RobotoFlex-Regular',source)
        with tempfile.TemporaryDirectory() as tmp:
            out=Path(tmp)
            app=out/'Probe.app';app.mkdir()
            (app/'RobotoFlex.ttf').write_bytes(b'old-body-font')
            subprocess.run([sys.executable,str(ROOT/'scripts/acceptance/prepare.py'),'apple','--out',tmp],check=True)
            self.assertEqual(sha256((app/FONT).read_bytes()).hexdigest(),DIGEST)
            self.assertEqual(plistlib.loads((app/'Info.plist').read_bytes())['UIAppFonts'],[FONT])
            self.assertFalse((app/'RobotoFlex.ttf').exists())
            self.assertIn('struct JournalMetricText',(out/'Extension.swift').read_text())
        gate=(ROOT/'scripts/release/prepare_ipa.sh').read_text()
        self.assertIn('cmp assets/fonts/'+FONT,gate)
        self.assertIn('UIAppFonts") != ["'+FONT+'"]',gate)
        self.assertIn('test ! -e "$extension/RobotoFlex.ttf"',gate)

    def test_pbx_resource_migration_does_not_remove_home_or_timer(self):
        with patch.object(sys,'path',[str(SCRIPTS),*sys.path]):
            import project
        # The same deterministic IDs and structure produced by the retired
        # generator. Unrelated references (including Runner font) survive.
        old='''JournalWidgets.appex
/* Begin PBXFileReference section */
        BA775718AAEEA1230000000D = {isa = PBXFileReference; path = "JournalWidgets/JournalTimerDigits-Regular.ttf"; };
        BA775718AAEEA12300000012 = {isa = PBXFileReference; path = "JournalWidgets/RobotoFlex.ttf"; };
        unrelated = {isa = PBXFileReference; path = "Runner/RobotoFlex.ttf"; };
/* End PBXFileReference section */
/* Begin PBXBuildFile section */
        BA775718AAEEA1230000000F = {isa = PBXBuildFile; fileRef = BA775718AAEEA1230000000D; };
        BA775718AAEEA12300000013 = {isa = PBXBuildFile; fileRef = BA775718AAEEA12300000012; };
/* End PBXBuildFile section */
        children = (
            BA775718AAEEA1230000000D,
            BA775718AAEEA12300000012,
            unrelated,
        );
        BA775718AAEEA12300000011 = {isa = PBXResourcesBuildPhase; files = (BA775718AAEEA1230000000F, BA775718AAEEA12300000013, ); };
'''
        with tempfile.TemporaryDirectory() as tmp:
            path=Path(tmp)/'project.pbxproj';path.write_text(old)
            project.embed(path)
            cleaned=path.read_text()
            self.assertNotIn('BA775718AAEEA12300000012',cleaned)
            self.assertNotIn('BA775718AAEEA12300000013',cleaned)
            self.assertIn('Runner/RobotoFlex.ttf',cleaned)
            self.assertIn('JournalWidgets/'+FONT,cleaned)
            self.assertIn('files = (BA775718AAEEA1230000000F, );',cleaned)
            project.embed(path)
            self.assertEqual(path.read_text(),cleaned)

    def test_native_hour_boundary_is_present_in_every_supported_family(self):
        with patch.object(sys,'path',[str(ROOT/'scripts/acceptance'),*sys.path]):
            from cases_v2 import manifest
        # Both native renderers now retain real screenshots for both hour
        # boundaries, at normal/maximum type in every supported family.
        for device in ('iPhone','iPad','pixel_6','pixel_tablet'):
            plan=manifest(device)
            supported={x['family'] for x in plan}
            for family in supported:
                ids={x['id']:x for x in plan if x['kind']=='now' and x['family']==family}
                for tag,reading in (('1h40','1:40'),('10h00','10:00')):
                    for suffix,scale in (('','normal'),('-maximum','maximum')):
                        with self.subTest(device=device,family=family,reading=reading,scale=scale):
                            case=ids[f'now-{family}-timer-{tag}{suffix}']
                            self.assertEqual(case['expectedReading'],reading)
                            self.assertEqual(case['textScale'],scale)
                            if device.startswith('pixel'):
                                self.assertEqual(case['expectedUnit'],'ч:мин')

if __name__=='__main__':
    unittest.main()
