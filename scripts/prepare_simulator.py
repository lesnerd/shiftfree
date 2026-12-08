#!/usr/bin/env python3
"""Provision a booted iPhone for the selected Xcode, without fixed device names."""
import json
import os
import subprocess


def run(*args, timeout=120):
    return subprocess.run(args, check=True, text=True, stdout=subprocess.PIPE, timeout=timeout).stdout.strip()


def version(value):
    return tuple(int(part) for part in value.split('.'))


def phone_types(runtime, inventory):
    types = runtime.get('supportedDeviceTypes') or inventory['devicetypes']
    return [device for device in types if device['name'].startswith('iPhone')]


def candidates(inventory, sdk):
    matching = [
        runtime for runtime in inventory['runtimes']
        if runtime.get('isAvailable') and '.iOS-' in runtime['identifier']
        and (17,) <= version(runtime['version']) <= version(sdk)
        and phone_types(runtime, inventory)
    ]
    # Equal versions keep the runtime that can host a normal iPhone, not a foldable-only runtime.
    return sorted(
        matching,
        key=lambda runtime: (version(runtime['version']), len(phone_types(runtime, inventory))),
        reverse=True)


def create_phone(runtimes, inventory, allow_duo):
    for runtime in runtimes:
        for device_type in phone_types(runtime, inventory):
            if not allow_duo and 'Duo' in device_type['name']:
                continue
            try:
                udid = run('xcrun', 'simctl', 'create', 'ShiftFree CI', device_type['identifier'], runtime['identifier'])
            except subprocess.CalledProcessError:
                # Older simctl versions may not enumerate per-runtime device compatibility.
                continue
            print(f"Created {device_type['name']} with iOS {runtime['version']}: {udid}", flush=True)
            return udid
    return None


def prepare():
    sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-version')
    inventory = json.loads(run('xcrun', 'simctl', 'list', '-j'))
    runtimes = candidates(inventory, sdk)
    if not runtimes:
        print('No compatible iOS runtime installed; downloading for the selected Xcode.', flush=True)
        run('xcodebuild', '-downloadPlatform', 'iOS', timeout=1200)
        inventory = json.loads(run('xcrun', 'simctl', 'list', '-j'))
        runtimes = candidates(inventory, sdk)
    if not runtimes:
        raise RuntimeError('No available iOS runtime after downloading. Inspect simctl list -j runtimes.')

    udid = create_phone(runtimes, inventory, allow_duo=False) or create_phone(runtimes, inventory, allow_duo=True)
    if not udid:
        raise RuntimeError('Could not create an iPhone on any available iOS runtime.')
    run('xcrun', 'simctl', 'boot', udid)
    run('xcrun', 'simctl', 'bootstatus', udid, '-b', timeout=300)
    destination = f'platform=iOS Simulator,id={udid}'
    if os.environ.get('GITHUB_OUTPUT'):
        with open(os.environ['GITHUB_OUTPUT'], 'a') as output:
            output.write(f'udid={udid}\ndestination={destination}\n')
    print(f'Ready: {destination}', flush=True)
    return destination


if __name__ == '__main__':
    prepare()
