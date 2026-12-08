import importlib.util
import json
from pathlib import Path
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('prepare_simulator', Path(__file__).resolve().parents[1] / 'prepare_simulator.py')
simulator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(simulator)

PHONE = {'name': 'iPhone Future', 'identifier': 'phone-type'}
RUNTIME = {'identifier': 'com.apple.CoreSimulator.SimRuntime.iOS-26-6', 'version': '26.6',
           'isAvailable': True, 'supportedDeviceTypes': [PHONE]}
INVENTORY = {'runtimes': [RUNTIME], 'devicetypes': [PHONE], 'devices': {}}


class SimulatorTests(unittest.TestCase):
    @patch.dict('os.environ', {}, clear=True)
    def test_creates_and_boots_device_even_when_runner_has_no_devices(self):
        with patch.object(simulator, 'run', side_effect=['26.6', json.dumps(INVENTORY), 'test-uuid', '', '']) as run:
            self.assertEqual(simulator.prepare(), 'platform=iOS Simulator,id=test-uuid')
        self.assertEqual(run.call_args_list[2].args,
                         ('xcrun', 'simctl', 'create', 'ShiftFree CI', 'phone-type', RUNTIME['identifier']))
        self.assertEqual(run.call_args_list[-1].args, ('xcrun', 'simctl', 'bootstatus', 'test-uuid', '-b'))

    @patch.dict('os.environ', {}, clear=True)
    def test_downloads_missing_runtime_then_creates_device(self):
        empty = json.dumps({'runtimes': [], 'devicetypes': [PHONE]})
        with patch.object(simulator, 'run', side_effect=['26.6', empty, '', json.dumps(INVENTORY), 'test-uuid', '', '']) as run:
            simulator.prepare()
        self.assertEqual(run.call_args_list[2].args, ('xcodebuild', '-downloadPlatform', 'iOS'))

    def test_prefers_a_normal_iphone_over_a_foldable_only_runtime(self):
        duo = {'name': 'iPhone Duo', 'identifier': 'duo-type'}
        foldable = dict(RUNTIME, identifier='com.apple.CoreSimulator.SimRuntime.iOS-26-6-fold',
                        supportedDeviceTypes=[duo])
        inventory = {'runtimes': [foldable, RUNTIME], 'devicetypes': [duo, PHONE]}
        with patch.object(simulator, 'run', side_effect=['26.6', json.dumps(inventory), 'test-uuid', '', '']) as run:
            simulator.prepare()
        self.assertEqual(run.call_args_list[2].args,
                         ('xcrun', 'simctl', 'create', 'ShiftFree CI', 'phone-type', RUNTIME['identifier']))

    def test_rejects_unavailable_and_incompatible_runtimes(self):
        inventory = {'runtimes': [dict(RUNTIME, isAvailable=False), dict(RUNTIME, version='27.0'),
                                  dict(RUNTIME, identifier='com.apple.CoreSimulator.SimRuntime.tvOS-26-6')]}
        self.assertEqual(simulator.candidates(inventory, '26.6'), [])

    def test_fails_if_download_does_not_provide_runtime(self):
        empty = json.dumps({'runtimes': [], 'devicetypes': [PHONE]})
        with patch.object(simulator, 'run', side_effect=['26.6', empty, '', empty]):
            with self.assertRaisesRegex(RuntimeError, 'No available iOS runtime'):
                simulator.prepare()


if __name__ == '__main__':
    unittest.main()
