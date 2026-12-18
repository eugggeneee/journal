"""The stock APK capability check is independent from instrumented gallery evidence."""
import json
import subprocess
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/screenshots"))
import android_app_stock as stock

TAG = "v1.1.1-beta.10"
SOURCE = "a"*40
APK = f"Journal-{TAG}-android.apk"
SIGNATURE_REPORT = (
    "Verifies\nVerified using v2 scheme (APK Signature Scheme v2): true\n"
    "Verified using v3 scheme (APK Signature Scheme v3): true\nNumber of signers: 1\n"
)


class AndroidPublishedAppControlTests(unittest.TestCase):
    def test_release_signer_report_checks_old_and_new_sdk_dialects_not_source_stamp(self):
        old = f"Signer #1 certificate SHA-256 digest: {stock.RELEASE_CERT}\n"
        new = f"V3.0 Signer: certificate SHA-256 digest: {stock.RELEASE_CERT.upper()}\n"
        stamp = f"Source Stamp Signer #1 certificate SHA-256 digest: {'f'*64}\n"
        for supported in (old, new, old+new+stamp):
            self.assertEqual(stock.verify_release_signer(SIGNATURE_REPORT+supported),stock.RELEASE_CERT)
        for rejected in (stamp, stamp.replace('f'*64,stock.RELEASE_CERT),
                         old.replace('Signer #1','Signer #2'),
                         old+f"V3.0 Signer: certificate SHA-256 digest: {'f'*64}\n"):
            with self.subTest(rejected=rejected), self.assertRaises(ValueError):
                stock.verify_release_signer(SIGNATURE_REPORT+rejected)
        for unverified in (
            SIGNATURE_REPORT.replace("Number of signers: 1","Number of signers: 2"),
            SIGNATURE_REPORT.replace("Signature Scheme v2): true","Signature Scheme v2): false"),
            SIGNATURE_REPORT.replace("Signature Scheme v3): true","Signature Scheme v3): false"),
        ):
            with self.subTest(unverified=unverified), self.assertRaises(ValueError):
                stock.verify_release_signer(unverified+old)

    def test_only_exact_default_dpi_counts_as_stock(self):
        stock.stock_density("Physical density: 420\n")
        for answer in ("Physical density: 420\nOverride density: 420",
                       "Physical density: 420\nOverride density: 400", "Physical density: 400"):
            with self.subTest(answer=answer), self.assertRaises(ValueError):
                stock.stock_density(answer)

    def test_splash_foreign_and_out_of_frame_text_does_not_count_as_first_screen(self):
        def xml(phrase, package=stock.PACKAGE, bounds="[3,15][1040,220]"):
            return f'<hierarchy><node package="{package}" bounds="{bounds}" text="{phrase}"/></hierarchy>'.encode()
        self.assertEqual(stock.launcher_ready(xml("Дневник студента МГТЭК")), ["Дневник студента"])
        for bad in (xml("Journal"), xml("Дневник студента",package="com.android.launcher"),
                    xml("Расписание, отметки и пропуски",bounds="[3,15][1090,220]")):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                stock.launcher_ready(bad)

    def test_only_gh_release_bytes_with_known_digest_enter_control(self):
        with patch.object(stock,"isolated_runner"), patch.dict(stock.os.environ,{"GITHUB_REPOSITORY":"eugggeneee/journal"}):
            for raw in (b"published", b"not published"):
                with self.subTest(raw=raw), tempfile.TemporaryDirectory() as td:
                    out = Path(td)/"input"
                    signed = stock.sha(b"published")
                    release = dict(tag=TAG,sha=SOURCE,channel="beta",release_id=123,assets={APK:"sha256:"+signed})
                    def fetch(cmd, **kw):
                        self.assertEqual(cmd, ["gh","release","download",TAG,"--repo","eugggeneee/journal",
                                               "--pattern",APK,"--dir",str(out)])
                        (out/APK).write_bytes(raw)
                    with patch.object(stock,"identify",return_value=release) as exact, patch.object(stock.subprocess,"run",side_effect=fetch):
                        stock.acquire(TAG,SOURCE,out)
                    exact.assert_called_once_with("beta",TAG,SOURCE)
                    receipt = json.loads((out/"download.json").read_text())
                    self.assertEqual(receipt["status"],"verified" if raw==b"published" else "unavailable")

    def test_failed_or_partial_install_is_removed_before_normal_capture(self):
        for cleanup_works in (True, False):
            with self.subTest(cleanup_works=cleanup_works), tempfile.TemporaryDirectory() as td:
                root = Path(td)
                src, out = root/"input", root/"out"
                src.mkdir()
                artifact = src/APK
                artifact.write_bytes(b"published by fixture")
                digest = stock.archive_digest(artifact)
                (src/"download.json").write_text(json.dumps(dict(status="verified",tag=TAG,sha=SOURCE,
                   filename=APK,apkSHA256=digest,assets={APK:"sha256:"+digest})))
                android = root/"sdk"
                signer = android/"build-tools/37.0.0/apksigner"
                signer.parent.mkdir(parents=True)
                signer.touch()
                user = root/"android"
                config = user/(stock.AVD+".avd")/"config.ini"
                config.parent.mkdir(parents=True)
                config.write_text("hw.device.name=pixel_10\nhw.device.manufacturer=Google\n")
                state = {"installed": False}
                def adb(*args, **kwargs):
                    if args[0] == str(signer):
                        self.assertEqual(args,(str(signer),"verify","--verbose","--print-certs",str(artifact)))
                        return SIGNATURE_REPORT+"V3.0 Signer: certificate SHA-256 digest: "+stock.RELEASE_CERT
                    if args == ("adb","devices"):
                        return "List of devices attached\nemulator-5554 device"
                    cmd = tuple(args[3:])
                    if cmd == ("emu","avd","name"): return stock.AVD+"\nOK"
                    if cmd == ("shell","getprop","ro.boot.qemu.avd_name"): return stock.AVD
                    if cmd == ("shell","getprop","ro.build.version.sdk"): return "36"
                    if cmd == ("shell","getprop","ro.build.fingerprint"): return "google/sdk/emu"
                    if cmd == ("shell","wm","size"): return "Physical size: 1080x2424"
                    if cmd == ("shell","wm","density"): return "Physical density: 420"
                    if cmd == ("shell","pm","list","packages",stock.PACKAGE):
                        return f"package:{stock.PACKAGE}" if state["installed"] else ""
                    if cmd == ("install",str(artifact)):
                        state["installed"] = True
                        raise subprocess.TimeoutExpired(cmd, 90)
                    if cmd == ("shell","rm","-f",stock.REMOTE_XML): return ""
                    if cmd == ("uninstall",stock.PACKAGE):
                        state["installed"] = not cleanup_works
                        return "Success"
                    self.fail(f"unexpected fake adb command {cmd}")
                with patch.object(stock,"isolated_runner"), patch.object(stock,"read",side_effect=adb), patch.dict(
                      stock.os.environ,{"TAG":TAG,"SOURCE_SHA":SOURCE,
                                         "ANDROID_HOME":str(android),"ANDROID_USER_HOME":str(user)}):
                    if cleanup_works:
                        stock.capture(src,out)
                    else:
                        with self.assertRaises(stock.IsolationError):
                            stock.capture(src,out)
                self.assertEqual(list(x.name for x in out.iterdir()),["status.json"])
                self.assertEqual(state["installed"],not cleanup_works)
                expected = "unavailable" if cleanup_works else "isolation_failed"
                self.assertEqual(json.loads((out/"status.json").read_text())["status"],expected)

    def test_no_published_apk_does_not_use_emulator_or_manufacture_frame(self):
        with tempfile.TemporaryDirectory() as td, patch.object(stock,"isolated_runner"):
            root = Path(td)
            inputs = root/"input"
            inputs.mkdir()
            (inputs/"download.json").write_text(json.dumps({"status":"unavailable","detail":"no published APK"}))
            out = root/"out"
            with patch.object(stock,"read") as command:
                stock.capture(inputs,out)
            command.assert_not_called()
            self.assertEqual(sorted(x.name for x in out.iterdir()),["status.json"])
            self.assertEqual(json.loads((out/"status.json").read_text())["status"],"unavailable")


if __name__=="__main__":
    unittest.main()
