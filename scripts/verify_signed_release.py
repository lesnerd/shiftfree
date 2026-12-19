"""Inspect the signed archive and distribution payload in place before upload."""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def plist(path):
    return plistlib.loads(path.read_bytes())


def verify_bundle(bundle, bundle_id, version, distribution):
    info = plist(bundle / 'Info.plist')
    check(info['CFBundleIdentifier'] == bundle_id, f'Incorrect identifier for {bundle.name}')
    check(info['CFBundleShortVersionString'] == version and
          info['CFBundleVersion'] == os.environ['BUILD_NUMBER'], f'Version mismatch for {bundle.name}')
    plist(bundle / 'PrivacyInfo.xcprivacy')
    subprocess.run(['codesign', '--verify', '--strict', '--deep', str(bundle)], check=True)
    entitlements = plistlib.loads(subprocess.check_output(
        ['codesign', '--display', '--entitlements', ':-', str(bundle)]))
    check(entitlements.get('com.apple.developer.team-identifier') == os.environ['TEAM_ID'],
          f'Incorrect signing team for {bundle.name}')
    check(entitlements.get('application-identifier', '').endswith('.' + bundle_id),
          f'Incorrect signed application identifier for {bundle.name}')
    check('group.app.shiftfree.shared' in entitlements.get('com.apple.security.application-groups', []),
          f'Missing shared App Group for {bundle.name}')
    if distribution:
        check(not entitlements.get('get-task-allow'), f'Debugging allowed for {bundle.name}')
    return info


def verify_ads(app, info):
    expected = {os.environ[key] for key in ('BANNER_ID', 'OPEN_ID', 'INTERSTITIAL_ID')}
    app_id = os.environ['APP_ID']
    check(info['GADApplicationIdentifier'] == app_id and '3940256099942544' not in app_id,
          'Wrong or sample AdMob application ID')
    check(len(expected) == 3 and all(unit.startswith(app_id.split('~')[0] + '/') for unit in expected),
          'Ad units must be distinct and match the app publisher')
    binary = (app / info['CFBundleExecutable']).read_bytes()
    found = {value.decode() for value in re.findall(rb'ca-app-pub-\d{16}/\d{10}', binary)}
    check(found == expected and b'ca-app-pub-3940256099942544' not in binary,
          'Unexpected, missing or sample unit in signed executable')
    networks = (ROOT / 'Resources/SKAdNetworkIDs.txt').read_text().splitlines()
    check(info['SKAdNetworkItems'] == [{'SKAdNetworkIdentifier': n} for n in networks],
          'Signed SKAdNetwork list differs from reviewed list')
    for sdk in ('GoogleMobileAds', 'UserMessagingPlatform'):
        plist(app / 'Frameworks' / f'{sdk}.framework' / 'PrivacyInfo.xcprivacy')
    return len(networks)


def verify(app, distribution):
    version = plist(ROOT / 'App/Info.plist')['CFBundleShortVersionString']
    info = verify_bundle(app, 'app.shiftfree', version, distribution)
    verify_bundle(app / 'PlugIns/ShiftFreeWidget.appex', 'app.shiftfree.widget', version, distribution)
    count = verify_ads(app, info)
    kind = 'Exported IPA' if distribution else 'Archive'
    summary = (f'{kind} verified for ShiftFree {version} ({info["CFBundleVersion"]}). '
               f'App and widget signatures, team, App Group, production AdMob app and three units, '
               f'{count} SKAdNetwork IDs and four privacy manifests passed.')
    print(summary, flush=True)
    if os.environ.get('GITHUB_STEP_SUMMARY'):
        with open(os.environ['GITHUB_STEP_SUMMARY'], 'a') as output:
            print('- ' + summary, file=output)


if __name__ == '__main__':
    verify(Path(sys.argv[1]) / 'Products/Applications/ShiftFree.app', distribution=False)
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run(['ditto', '-x', '-k', sys.argv[2], folder], check=True)
        verify(Path(folder) / 'Payload/ShiftFree.app', distribution=True)
