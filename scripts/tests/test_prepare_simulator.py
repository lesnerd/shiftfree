import importlib.util
import json
from pathlib import Path
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('prepare_simulator', Path(__file__).resolve().parents[1] / 'prepare_simulator.py')
simulator = importlib.util.module_from_spec(spec)
spec.loader.exec_module(simulator)

PHONE = {'name': 'iPhone', 'identifier': 'phone-type'}
RUNTIME = {'identifier': 'com.apple.CoreSimulator.SimRuntime.iOS-26-6', 'version': '26.6',
           'isAvailable': True, 'supportedDeviceTypes': [PHONE]}


class SimulatorTests(unittest.TestCase):
    @patch.dict('os.environ', {}, clear=True)
    def test_uses_any_existing_iphone(self):
        inventory = {'runtimes': [RUNTIME], 'devicetypes': [PHONE], 'devices': {
            RUNTIME['identifier']: [{'udid': 'existing', 'name': 'iPhone', 'isAvailable': True}]}}
        with patch.object(simulator, 'run', side_effect=['26.6', json.dumps(inventory), '']) as run:
            self.assertEqual(simulator.prepare(), 'platform=iOS Simulator,id=existing')
        self.assertEqual([call.args[1] for call in run.call_args_list], ['--sdk', 'simctl', 'simctl'])
        self.assertEqual(run.call_args_list[-1].args, ('xcrun', 'simctl', 'bootstatus', 'existing', '-b'))

    @patch.dict('os.environ', {}, clear=True)
    def test_creates_one_iphone_when_the_runner_has_none(self):
        inventory = {'runtimes': [RUNTIME], 'devicetypes': [PHONE], 'devices': {}}
        with patch.object(simulator, 'run', side_effect=['26.6', json.dumps(inventory), 'created', '']) as run:
            self.assertEqual(simulator.prepare(), 'platform=iOS Simulator,id=created')
        self.assertEqual(run.call_args_list[2].args,
                         ('xcrun', 'simctl', 'create', 'ShiftFree CI', 'phone-type', RUNTIME['identifier']))

    @patch.dict('os.environ', {}, clear=True)
    def test_downloads_a_runtime_before_creating_a_phone(self):
        empty = json.dumps({'runtimes': [], 'devicetypes': [], 'devices': {}})
        ready = {'runtimes': [RUNTIME], 'devicetypes': [PHONE], 'devices': {}}
        with patch.object(simulator, 'run', side_effect=['26.6', empty, '', json.dumps(ready), 'created', '']) as run:
            simulator.prepare()
        self.assertEqual(run.call_args_list[2].args, ('xcodebuild', '-downloadPlatform', 'iOS'))

    def test_ignores_unavailable_newer_and_non_ios_runtimes(self):
        inventory = {'runtimes': [dict(RUNTIME, isAvailable=False), dict(RUNTIME, version='27.0'),
                                  dict(RUNTIME, identifier='com.apple.CoreSimulator.SimRuntime.tvOS-26-6')]}
        self.assertEqual(simulator.compatible_runtimes(inventory, '26.6'), [])

    def test_fails_when_no_runtime_can_be_downloaded(self):
        empty = json.dumps({'runtimes': [], 'devicetypes': [], 'devices': {}})
        with patch.object(simulator, 'run', side_effect=['26.6', empty, '', empty]):
            with self.assertRaisesRegex(RuntimeError, 'No available iOS runtime'):
                simulator.prepare()


if __name__ == '__main__':
    unittest.main()
