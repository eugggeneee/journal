"""Controlled runner diagnostics tests: simulated host inputs are not native proof."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0,str(ROOT/'scripts/acceptance'))


class AndroidPrebootHostTest(unittest.TestCase):
    def test_both_motion_sides_pin_standard_runner_and_keep_native_contract(self):
        workflow=(ROOT/'.github/workflows/motion-review.yml').read_text()
        self.assertIn("runs-on: ${{ matrix.platform == 'ios' && 'macos-15-intel' || 'ubuntu-24.04' }}",workflow)
        self.assertIn('side: [baseline, candidate]',workflow)
        action=workflow.split('uses: reactivecircus/android-emulator-runner@a421e43855164a8197daf9d8d40fe71c6996bb0d',1)[1]
        for value in ("api-level: '36'", "system-image-api-level: '36.1'", 'arch: x86_64',
                      'target: google_apis_playstore','profile: ${{ env.AVD_DEVICE }}',
                      'cores: 3','ram-size: 4096M','disable-animations: false',
                      '-gpu swiftshader_indirect -no-snapshot','-skin 1080x2424 -dpi-device 420',
                      'pre-emulator-launch-script: bash scripts/acceptance/android_adb.sh start --host-diagnostics',
                      'script: bash scripts/acceptance/android_adb.sh probe python3 scripts/video/motion_review.py record'):
            self.assertIn(value,action)
        self.assertIn('android_preboot_host.py',workflow)
        widgets=(ROOT/'.github/workflows/widget-probes.yml').read_text()
        self.assertNotIn('--host-diagnostics',widgets)

    def test_actual_affinity_and_ancestor_quota_are_not_nominal_cpu_count(self):
        import android_preboot_host as host
        with tempfile.TemporaryDirectory() as temp:
            root=Path(temp); proc=root/'proc'; groups=root/'cgroup'
            proc.mkdir(); groups.mkdir(); leaf=groups/'user.slice'/'job'; leaf.mkdir(parents=True)
            (proc/'self').mkdir()
            (proc/'self'/'cgroup').write_text('0::/user.slice/job\n')
            (groups/'cgroup.controllers').write_text('cpu cpuset io memory\n')
            (proc/'meminfo').write_text('MemTotal: 16000000 kB\nMemAvailable: 9000000 kB\n')
            (proc/'pressure').mkdir()
            (proc/'pressure'/'cpu').write_text('some avg10=8.94 avg60=29.97 avg300=16.02 total=68685503\n')
            (leaf/'cpu.max').write_text('max 100000\n')
            (leaf/'cpu.stat').write_text('nr_throttled 12\nthrottled_usec 7654321\n')
            (leaf/'cpuset.cpus.effective').write_text('0-3\n')
            (leaf/'memory.max').write_text('max\n')
            (leaf/'memory.current').write_text('12345678\n')
            parent=leaf.parent/'cpu.max'
            parent.write_text('400000 100000\n')
            def read(cpus=(0,1,2,3)):
                return host.collect(proc,groups,cpus)
            result=read()
            self.assertEqual(result['errors'],[])
            self.assertEqual(result['effectiveCpuCapacity'],4)
            self.assertEqual(result['memAvailableKiB'],9000000)
            self.assertEqual(result['pressure']['cpu'].splitlines()[0],
                             'some avg10=8.94 avg60=29.97 avg300=16.02 total=68685503')
            self.assertIsNone(result['pressure']['memory'])
            self.assertEqual(result['cgroups'][0]['cpu.stat'],'nr_throttled 12\nthrottled_usec 7654321')
            parent.write_text('200000 100000\n')
            limited=read()
            self.assertEqual(limited['effectiveCpuCapacity'],2)
            self.assertTrue(limited['errors'])
            parent.write_text('max 100000\n')
            self.assertTrue(read((0,1,2))['errors'])
            parent.write_text('not a quota\n')
            self.assertTrue(read()['errors'])
            self.assertIsNone(read()['effectiveCpuCapacity'])
            parent.write_text('max 100000\n')
            (proc/'meminfo').write_text('MemTotal: 16000000 kB\nMemAvailable: 4000000 kB\n')
            self.assertTrue(read()['errors'])
            (proc/'self'/'cgroup').write_text('1:cpu:/legacy\n')
            self.assertIsNone(read()['effectiveCpuCapacity'])
            self.assertTrue(read()['errors'])

    def test_real_os_release_is_reported_not_inferred_from_label(self):
        import android_preboot_host as host
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)/'os-release'
            path.write_text('NAME="Ubuntu"\nVERSION_ID="24.04"\nID=ubuntu\n')
            self.assertEqual(host.os_release(path),{'ID':'ubuntu','VERSION_ID':'24.04'})
            path.write_text('ID=ubuntu\nVERSION_ID="26.04"\n')
            self.assertEqual(host.os_release(path),{'ID':'ubuntu','VERSION_ID':'26.04'})

    def test_kvm_probe_reports_actual_output_and_fails_for_unusable(self):
        import android_preboot_host as host
        from unittest.mock import patch
        with patch.object(host.os,'access',return_value=True), patch.object(host.subprocess,'run') as run:
            run.return_value=subprocess.CompletedProcess([],0,'accel:\n0\nKVM (version 12) is installed and usable.\naccel\n','')
            report=host.kvm(Path('/sdk/emulator/emulator'))
            self.assertTrue(report['usable'])
            self.assertIn('KVM',report['stdout'])
            self.assertIn('-accel-check',run.call_args.args[0])
            run.return_value=subprocess.CompletedProcess([],1,'accel:\n6\nKVM unavailable\naccel\n','bad')
            self.assertFalse(host.kvm(Path('/sdk/emulator/emulator'))['usable'])
            run.side_effect=FileNotFoundError('SDK emulator missing')
            self.assertFalse(host.kvm(Path('/sdk/emulator/emulator'))['usable'])
