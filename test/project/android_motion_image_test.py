"""Host-unit fixtures are not a native boot or performance receipt."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT/'scripts/video'))
import android_motion_image as image

# Exact original source.properties in Google's official rev4 archive.
SOURCE = b'''Pkg.Desc=System Image x86_64 with Google APIs.
Pkg.Revision=4
Pkg.Dependencies=emulator#35.4.9
AndroidVersion.ApiLevel=36.1
AndroidVersion.ExtensionLevel=20
AndroidVersion.IsBaseSdk=true
SystemImage.Abi=x86_64
SystemImage.TagId=google_apis
SystemImage.TagDisplay=Google APIs
SystemImage.GpuSupport=true
Addon.VendorId=google
Addon.VendorDisplay=Google Inc.

'''
# Minimal build.prop *fixture*; production exact original SHA is not altered.
BUILD = b'ro.build.version.sdk_full=36.1\n'
PACKAGE = f'''<repo:repository xmlns:repo="http://schemas.android.com/repository/android/common/02">
<localPackage path="{image.PACKAGE}"><revision><major>4</major></revision></localPackage>
</repo:repository>'''
CONFIG = '''image.sysdir.1=system-images/android-36.1/google_apis/x86_64/
tag.id=google_apis
PlayStore.enabled=false
abi.type=x86_64
hw.device.name=pixel_10
hw.device.manufacturer=Google
hw.cpu.ncore=4
hw.ramSize=2048
hw.cpu.ncore=3
hw.ramSize=4096M
'''
FINGERPRINT = 'google/emulated/phone:16/test'
ADB = ['adb','-s','emulator-5554']


class AndroidMotionImageTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.sdk = self.root/'sdk'; self.sdk.mkdir()
        self.avds = self.root/'avds'; self.avds.mkdir()
        self.out = self.root/'out'; self.out.mkdir()
        self.path = self.sdk/image.IMAGE_DIR
        self.path.mkdir(parents=True)
        self.config = self.avds/(image.AVD+'.avd')/'config.ini'
        self.config.parent.mkdir()
        self.config.write_text(CONFIG)
        self.package = self.path/'package.xml'; self.package.write_text(PACKAGE)
        self.source = self.path/'source.properties'; self.source.write_bytes(SOURCE)
        self.build = self.path/'build.prop'; self.build.write_bytes(BUILD)
        self.pre = self.root/image.RECEIPT
        env = dict(GITHUB_ACTIONS='true', RUNNER_ENVIRONMENT='github-hosted',
                   GITHUB_REPOSITORY='eugggeneee/journal', GITHUB_JOB='compare',
                   PLATFORM='android', SIDE='candidate', SOURCE_SHA='a'*40, RECIPE_SHA='a'*40,
                   GITHUB_RUN_ID='134', GITHUB_RUN_ATTEMPT='2', RUNNER_TEMP=str(self.root),
                   ANDROID_HOME=str(self.sdk), ANDROID_AVD_HOME=str(self.avds))
        self.start(patch.dict(os.environ, env))
        self.assertEqual(image.SOURCE_SHA, hashlib.sha256(SOURCE).hexdigest())
        fixture_sha = hashlib.sha256(BUILD).hexdigest()
        self.start(patch.object(image,'BUILD_SHA',fixture_sha))
        self.start(patch.object(image,'IMAGE',dict(image.IMAGE,buildPropertiesSHA256=fixture_sha)))
        self.commands = []
        self.guest = {
            ('getprop','ro.system.build.fingerprint'):image.FINGERPRINT,
            ('getprop','ro.build.version.sdk'):'36',
            ('getprop','ro.build.version.sdk_full'):'36.1',
            ('getprop','ro.product.cpu.abi'):'x86_64',
            ('pm','list','packages','-e','com.google.android.gms'):image.GMS,
        }

    def start(self, p):
        p.start()
        self.addCleanup(p.stop)

    def read(self, *cmd, timeout):
        self.assertEqual(cmd[:4],(*ADB,'shell'))
        self.assertEqual(timeout,8)
        self.commands.append(cmd[4:])
        return self.guest[cmd[4:]]

    def admit(self, adb=ADB, fingerprint=FINGERPRINT):
        return image.admit(self.out,self.config,adb,self.read,fingerprint)

    def preboot(self):
        with patch('builtins.print'):
            image.preboot()

    def test_exact_profile_and_current_job_receipt(self):
        self.preboot()
        raw = json.loads(self.pre.read_text())
        self.assertEqual(raw['context']['side'],'candidate')
        self.assertEqual(raw['image']['package'],image.PACKAGE)
        self.assertEqual(raw['image']['revision'],4)
        self.assertEqual(raw['profile']['playStoreEnabled'],False)
        self.assertEqual(raw['profile']['cores'],3)
        self.assertEqual(raw['profile']['ramMiB'],4096)
        # The action/emulator may update unrelated config keys; exact relevant
        # profile is rechecked, and both original hashes are retained.
        self.config.write_text(CONFIG+'unrelated.emulator.setting=changed\n')
        self.guest[('pm','list','packages','-e','com.google.android.gms')]+='\npackage:com.google.android.gms.other'
        result = self.admit()
        self.assertEqual(len(self.commands),5)
        proof = json.loads((self.out/'android-motion-image.json').read_text())
        self.assertNotEqual(raw['configSHA256'],proof['configSHA256'])
        self.assertEqual(proof['guest']['systemFingerprint'],image.FINGERPRINT)
        self.assertIn(image.GMS,proof['guest']['googlePlayPackages'])
        image.verify(self.out,{'device':dict(result,fingerprint=FINGERPRINT)},ADB[2])

    def test_both_roles_bound_to_exact_source_recipe_run_attempt(self):
        self.preboot()
        raw = json.loads(self.pre.read_text())
        for env,key,new in [('GITHUB_RUN_ID','run','135'),('GITHUB_RUN_ATTEMPT','attempt','3'),
                            ('RECIPE_SHA','recipe','b'*40),('SOURCE_SHA','source','b'*40),
                            ('SIDE','side','baseline')]:
            with self.subTest(env=env),patch.dict(os.environ,{env:new}):
                with self.assertRaises(ValueError):
                    image.validate_preboot(raw)
        with patch.dict(os.environ,SIDE='baseline',SOURCE_SHA='b'*40):
            self.pre.unlink()
            self.preboot()
            meta=self.admit()
            image.verify(self.out,{'device':dict(meta,fingerprint=FINGERPRINT)},ADB[2])

    def test_wrong_official_metadata_install_revision_or_target_rejects(self):
        for path,original,replacement in (
            (self.source,SOURCE,SOURCE.replace(b'Pkg.Revision=4',b'Pkg.Revision=5')),
            (self.source,SOURCE,SOURCE.replace(b'ApiLevel=36.1',b'ApiLevel=36')),
            (self.source,SOURCE,SOURCE.replace(b'ExtensionLevel=20',b'ExtensionLevel=19')),
            (self.source,SOURCE,SOURCE.replace(b'google_apis',b'google_apis_playstore')),
            (self.build,BUILD,BUILD+b'ro.build.type=user\n'),
            (self.package,PACKAGE.encode(),PACKAGE.replace('google_apis','google_apis_playstore').encode()),
            (self.package,PACKAGE.encode(),PACKAGE.replace('<major>4','<major>5').encode()),
            (self.package,PACKAGE.encode(),PACKAGE.replace('</revision>','<preview>1</preview></revision>').encode()),
            (self.package,PACKAGE.encode(),PACKAGE.replace('</revision>','<major>4</major></revision>').encode()),
        ):
            with self.subTest(path=path.name,replacement=replacement[:50]):
                path.write_bytes(replacement)
                with self.assertRaises(ValueError):
                    self.preboot()
                self.assertFalse(self.pre.exists())
                path.write_bytes(original)
        self.package.unlink()
        with self.assertRaises(ValueError):
            self.preboot()

    def test_other_profile_tag_store_abi_cpu_ram_or_ambiguous_config_rejects(self):
        for changed in (
            CONFIG.replace('36.1/google_apis/','36.1/google_apis_playstore/'),
            CONFIG.replace('36.1/google_apis/','36/google_apis/'),
            CONFIG.replace('tag.id=google_apis','tag.id=google_apis_playstore'),
            CONFIG.replace('PlayStore.enabled=false','PlayStore.enabled=true'),
            CONFIG.replace('abi.type=x86_64','abi.type=arm64-v8a'),
            CONFIG.replace('pixel_10','pixel_6'),
            CONFIG.replace('manufacturer=Google','manufacturer=Other'),
            CONFIG.replace('hw.cpu.ncore=3','hw.cpu.ncore=2'),
            CONFIG.replace('hw.ramSize=4096M','hw.ramSize=2560M'),
            CONFIG+'tag.id=google_apis\n',
            CONFIG+'image.sysdir.1=wrong\n',
        ):
            with self.subTest(changed=changed):
                self.config.write_text(changed)
                with self.assertRaises(ValueError):
                    self.preboot()
                self.assertFalse(self.pre.exists())
        self.config.write_text(CONFIG)
        self.preboot()
        self.config.write_text(CONFIG.replace('PlayStore.enabled=false','PlayStore.enabled=true'))
        with self.assertRaises(ValueError):
            self.admit()
        self.assertEqual(self.commands,[])

    def test_missing_stale_receipt_foreign_target_and_changed_package_rejects(self):
        with self.assertRaises(ValueError):
            self.admit()
        self.preboot()
        with self.assertRaises(ValueError):
            self.preboot()
        with self.assertRaises(ValueError):
            self.admit(adb=['adb','-s','physical-phone'])
        with patch.dict(os.environ,GITHUB_RUN_ATTEMPT='3'):
            with self.assertRaises(ValueError):
                self.admit()
        self.package.write_text(PACKAGE+'\n')
        with self.assertRaises(ValueError):
            self.admit()
        self.assertEqual(self.commands,[])

    def test_wrong_live_api_abi_fingerprint_or_missing_enabled_gms_rejects(self):
        self.preboot()
        for key,bad in (
            (('getprop','ro.system.build.fingerprint'),'google/playstore:16/user/release-keys'),
            (('getprop','ro.build.version.sdk'),'35'),
            (('getprop','ro.build.version.sdk_full'),'36.0'),
            (('getprop','ro.product.cpu.abi'),'arm64-v8a'),
            (('pm','list','packages','-e','com.google.android.gms'),'package:com.google.android.gms.other'),
            (('pm','list','packages','-e','com.google.android.gms'),image.GMS+'\n'+image.GMS),
            (('pm','list','packages','-e','com.google.android.gms'),image.GMS+'\nError: service'),
        ):
            with self.subTest(key=key,bad=bad):
                old=self.guest[key];self.guest[key]=bad
                with self.assertRaises(ValueError):
                    self.admit()
                self.guest[key]=old
                self.assertFalse((self.out/'android-motion-image.json').exists())

    def test_read_failure_is_not_retried_or_accepted(self):
        self.preboot()
        error=subprocess.CalledProcessError(224,ADB)
        with patch.object(self,'read',side_effect=error) as read:
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                self.admit()
            self.assertIs(caught.exception,error)
            read.assert_called_once()
        self.assertFalse((self.out/'android-motion-image.json').exists())

    def test_receipt_revalidation_rejects_wrong_identity_even_if_redigested(self):
        self.preboot()
        result=self.admit()
        device=dict(result,fingerprint=FINGERPRINT)
        review={'device':device}
        receipt=self.out/'android-motion-image.json'
        original=receipt.read_bytes()
        for path,bad in [(('guest','serial'),'emulator-5556'),
                         (('guest','sdkFull'),'36.0'),
                         (('guest','systemFingerprint'),'wrong'),
                         (('guest','googlePlayPackages'),[]),
                         (('preboot','context','attempt'),'1'),
                         (('preboot','image','revision'),5),
                         (('preboot','image','revision'),4.0),
                         (('preboot','image','baseSdk'),1),
                         (('preboot','profile','playStoreEnabled'),True),
                         (('preboot','profile','playStoreEnabled'),0)]:
            with self.subTest(path=path):
                proof=json.loads(original)
                node=proof
                for key in path[:-1]:node=node[key]
                node[path[-1]]=bad
                receipt.write_text(json.dumps(proof))
                device['nativeImageSHA256']=image.digest(receipt)
                with self.assertRaises(ValueError):
                    image.verify(self.out,review,ADB[2])
        receipt.write_bytes(original)
        device['nativeImageSHA256']=image.digest(receipt)
        with self.assertRaises(ValueError):
            image.verify(self.out,review,'emulator-5556')

    def test_only_android_motion_targets_changed(self):
        workflow=(ROOT/'.github/workflows/motion-review.yml').read_text()
        self.assertEqual(workflow.count('          target: google_apis\n'),1)
        self.assertNotIn('target: google_apis_playstore',workflow)
        for value in ('side: [baseline, candidate]', 'system-image-api-level: \'36.1\'',
                      'profile: ${{ env.AVD_DEVICE }}','cores: 3','ram-size: 4096M',
                      '-gpu swiftshader_indirect -no-snapshot','-skin 1080x2424 -dpi-device 420',
                      'disable-animations: false','--host-diagnostics && python3 scripts/video/android_motion_image.py'):
            self.assertIn(value,workflow)
        self.assertIn('scripts/video/android_motion_image.py',workflow)
        # Other stock Play Store recipes still carry their original targets.
        for path in ('app-android-screens.yml', 'native-video.yml', 'variations-beta27-capture.yml'):
            self.assertIn('target: google_apis_playstore',(ROOT/'.github/workflows'/path).read_text())
        self.assertIn('target: google_apis\n',(ROOT/'.github/workflows/widget-probes.yml').read_text())


if __name__ == '__main__':
    unittest.main()
