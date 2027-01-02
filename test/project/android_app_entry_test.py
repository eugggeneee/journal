"""Exact emulator action script dispatch and deterministic control ordering."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]


def action_script():
    # https://github.com/ReactiveCircus/android-emulator-runner/blob/a421e43855164a8197daf9d8d40fe71c6996bb0d/src/script-parser.ts
    # Advisory only; no dependency on PyYAML. Require a plain single-line scalar.
    flow = (ROOT / ".github/workflows/app-android-screens.yml").read_text()
    raw = re.search(r"(?m)^          script: ([^\r\n]+)$", flow)[1]
    commands = [s.strip() for s in re.split(r"\r\n|\n|\r", raw.strip())
                if s.strip() and not s.strip().startswith("#")]
    if commands != ["bash scripts/screenshots/android_app_entry.sh"]:
        raise AssertionError("emulator action must hand sh -c exactly one complete command")
    return commands[0]


class AndroidEmulatorActionEntryTests(unittest.TestCase):
    def execute(self, profile, cleanup_fails=False, stock_control=None, omit_stock_flag=False):
        with tempfile.TemporaryDirectory(prefix="journal runner ") as td:
            out = Path(td)
            python = out / "python3"
            python.write_text("#!" + sys.executable + "\n" + """import os,sys,json
from pathlib import Path
root=Path(os.environ["RUNNER_TEMP"])
clean=root/"pristine"
with (root/"calls.jsonl").open("a") as out:
    print(json.dumps(sys.argv[1:]),file=out)
if sys.argv[1].endswith("android_app_stock.py"):
    assert clean.read_text()=="stock-420-not-installed"
    clean.write_text("stock-apk-installed")
    if os.environ["FAIL_ISOLATION"]=="1":
        sys.exit(31)
    clean.write_text("stock-420-not-installed")
else:
    assert clean.read_text()=="stock-420-not-installed"
    clean.write_text("ordinary-400")
""")
            python.chmod(0o755)
            (out/"pristine").write_text("stock-420-not-installed")
            env={**os.environ,"PATH":str(out)+os.pathsep+os.environ["PATH"],"RUNNER_TEMP":str(out),
                 "PROFILE":profile,"FAIL_ISOLATION":str(int(cleanup_fails))}
            env.pop("PUBLISHED_STOCK_CONTROL", None)
            if not omit_stock_flag:
                env["PUBLISHED_STOCK_CONTROL"] = (
                    str(profile == "smoke").lower() if stock_control is None else stock_control)
            execution=subprocess.run(["sh","-c",action_script()],env=env,cwd=ROOT,
                                     capture_output=True,text=True,timeout=10)
            log=out/"calls.jsonl"
            calls=[json.loads(line.replace(str(out),"$RUNNER_TEMP")) for line in log.read_text().splitlines()] if log.exists() else []
            return execution.returncode, calls, (out/"pristine").read_text()

    def test_pinned_action_runs_exactly_one_complete_command_for_smoke(self):
        code,calls,result=self.execute("smoke")
        self.assertEqual(code,0)
        self.assertEqual(calls,[
            ["scripts/screenshots/android_app_stock.py","capture","--input","$RUNNER_TEMP/stock-input",
             "--out","$RUNNER_TEMP/pixel-stock-control"],
            ["scripts/screenshots/android_app.py","run","capture-app","$RUNNER_TEMP/raw-android"],
        ])
        self.assertEqual(result,"ordinary-400")

    def test_full_does_not_run_stock_control_and_invalid_profile_never_runs(self):
        code,calls,result=self.execute("full")
        self.assertEqual(code,0)
        self.assertEqual(calls,[["scripts/screenshots/android_app.py","run","capture-app","$RUNNER_TEMP/raw-android"]])
        self.assertEqual(result,"ordinary-400")
        code,calls,result=self.execute("invalid")
        self.assertNotEqual(code,0)
        self.assertEqual(calls,[])
        self.assertEqual(result,"stock-420-not-installed")

    def test_candidate_smoke_skips_published_stock_control_entirely(self):
        # Even if the hypothetical stock cleanup would fail, no stock control
        # process may run for an unpublished candidate, so the app smoke runs.
        code,calls,result=self.execute("smoke",cleanup_fails=True,stock_control="false")
        self.assertEqual(code,0)
        self.assertEqual(calls,[["scripts/screenshots/android_app.py","run","capture-app","$RUNNER_TEMP/raw-android"]])
        self.assertEqual(result,"ordinary-400")

    def test_stock_flag_must_be_boolean_and_explicit_for_smoke_only(self):
        for profile,flag,omit in (("smoke","wrong",False),("smoke",None,True),("full","true",False)):
            with self.subTest(profile=profile,flag=flag,omit=omit):
                code,calls,result=self.execute(profile,stock_control=flag,omit_stock_flag=omit)
                self.assertNotEqual(code,0)
                self.assertEqual(calls,[])
                self.assertEqual(result,"stock-420-not-installed")

    def test_reusable_published_stock_download_and_upload_share_the_candidate_gate(self):
        caller=(ROOT/".github/workflows/screenshots.yml").read_text()
        reusable=(ROOT/".github/workflows/app-android-screens.yml").read_text()
        self.assertIn("published_stock_control: ${{ needs.plan.outputs.candidate == 'false' && needs.plan.outputs.smoke == 'true' }}",caller)
        self.assertIn("published_stock_control: {required: true, type: boolean}",reusable)
        self.assertIn("PUBLISHED_STOCK_CONTROL: ${{ inputs.published_stock_control }}",reusable)
        for command in ("android_app_stock.py download", "name: pixel-stock-control"):
            step=reusable.split(command,1)[0].rsplit("      - name:",1)[1]
            self.assertIn("inputs.profile == 'smoke' && inputs.published_stock_control",step)

    def test_failed_cleanup_must_block_ordinary_capture(self):
        code,calls,result=self.execute("smoke",cleanup_fails=True)
        self.assertEqual(code,31)
        self.assertEqual([x[0] for x in calls],["scripts/screenshots/android_app_stock.py"])
        self.assertEqual(result,"stock-apk-installed")


if __name__=="__main__":
    unittest.main()
