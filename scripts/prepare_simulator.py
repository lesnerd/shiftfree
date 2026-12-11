#!/usr/bin/env python3
"""Pick one iPhone simulator for the selected Xcode. The model does not matter."""
import json
import os
import subprocess


def run(*args, timeout=600):
    # The first simctl call on a cold Intel runner can sit for several minutes while CoreSimulator starts.
    result = subprocess.run(args, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=timeout)
    if result.returncode != 0:
        detail = (result.stderr or result.stdout).strip()
        raise subprocess.CalledProcessError(result.returncode, args, result.stdout, detail)
    return result.stdout.strip()


def version(value):
    return tuple(int(part) for part in value.split('.'))


def compatible_runtimes(inventory, sdk):
    runtimes = [
        runtime for runtime in inventory['runtimes']
        if runtime.get('isAvailable') and '.iOS-' in runtime['identifier']
        and (17,) <= version(runtime['version']) <= version(sdk)
    ]
    return sorted(runtimes, key=lambda runtime: version(runtime['version']), reverse=True)


def first_iphone(inventory, runtimes):
    devices = inventory.get('devices', {})
    for runtime in runtimes:
        for device in devices.get(runtime['identifier'], []):
            if device.get('isAvailable', True) and device.get('name', '').startswith('iPhone'):
                return device
    return None


def first_iphone_type(runtime, inventory):
    types = runtime.get('supportedDeviceTypes') or inventory.get('devicetypes', [])
    for device_type in types:
        if device_type['name'].startswith('iPhone'):
            return device_type
    return None


def prepare():
    sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version')
    inventory = json.loads(run('xcrun', 'simctl', 'list', '-j'))
    runtimes = compatible_runtimes(inventory, sdk)
    if not runtimes:
        print('No compatible iOS runtime installed; downloading for the selected Xcode.', flush=True)
        run('xcodebuild', '-downloadPlatform', 'iOS', timeout=1200)
        inventory = json.loads(run('xcrun', 'simctl', 'list', '-j'))
        runtimes = compatible_runtimes(inventory, sdk)
    if not runtimes:
        raise RuntimeError('No available iOS runtime after downloading.')

    device = first_iphone(inventory, runtimes)
    if device:
        udid = device['udid']
        print(f"Using {device['name']}: {udid}", flush=True)
    else:
        udid = None
        for runtime in runtimes:
            device_type = first_iphone_type(runtime, inventory)
            if not device_type:
                continue
            udid = run('xcrun', 'simctl', 'create', 'ShiftFree CI', device_type['identifier'], runtime['identifier'])
            print(f"Using {device_type['name']} with iOS {runtime['version']}: {udid}", flush=True)
            break
        if not udid:
            raise RuntimeError('No iPhone simulator is available for this Xcode.')

    # A simulator still booting during the test run cannot start the UI test runner or app in time.
    print('Booting simulator and waiting for it to finish.', flush=True)
    run('xcrun', 'simctl', 'bootstatus', udid, '-b', timeout=1200)

    destination = f'platform=iOS Simulator,id={udid}'
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            output.write(f'udid={udid}\ndestination={destination}\n')
    print(f'Ready: {destination}', flush=True)
    return destination


if __name__ == '__main__':
    prepare()
