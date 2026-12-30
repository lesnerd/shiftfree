#!/usr/bin/env python3
"""Prepare a processed App Store build. Only submit and distribute on explicit opt-in."""
import base64
import json
import os
import plistlib
from pathlib import Path
import subprocess
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
API = 'https://api.appstoreconnect.apple.com/v1'
BUNDLE_ID = 'app.shiftfree'
SUPPORT_URL = 'https://lesnerd.github.io/shiftfree/'
PRIVACY_URL = 'https://lesnerd.github.io/shiftfree/privacy.html'
DESCRIPTION = (
    'ShiftFree is a shift calendar, time clock and pay estimator for iPhone and iPad. '
    'You can keep your schedule on your device or sync shifts to Apple Calendar. There is no account to create. '
    'Pay figures are estimates, not payroll, withholding, or tax advice.'
)
KEYWORDS = 'shift calendar,time clock,overtime,pay estimate,schedule,roster'
COPYRIGHT = '2026 David Lesner'
EDITABLE = {
    'PREPARE_FOR_SUBMISSION', 'DEVELOPER_REJECTED', 'REJECTED',
    'METADATA_REJECTED', 'INVALID_BINARY', 'READY_FOR_REVIEW',
}


class APIError(RuntimeError):
    def __init__(self, method, path, status, body):
        self.method, self.path, self.status, self.body = method, path, status, body
        super().__init__(f'{method} {path} failed ({status}): {body[:1200]}')


def b64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b'=').decode()


def der_to_raw(der):
    """Turn an OpenSSL ECDSA DER signature into the 64-byte JOSE form."""
    def read_len(buf, index):
        size = buf[index]
        index += 1
        if size < 0x80:
            return size, index
        count = size & 0x7F
        size = int.from_bytes(buf[index:index + count], 'big')
        return size, index + count

    if der[0] != 0x30:
        raise ValueError('ECDSA signature is not a DER sequence')
    _, index = read_len(der, 1)

    def read_int(index):
        if der[index] != 0x02:
            raise ValueError('ECDSA signature is missing an integer')
        length, index = read_len(der, index + 1)
        value = der[index:index + length]
        return value, index + length

    raw_r, index = read_int(index)
    raw_s, index = read_int(index)

    def trim(value):
        value = value.lstrip(b'\x00') or b'\x00'
        if len(value) > 32:
            raise ValueError('ECDSA integer does not fit P-256')
        return value.rjust(32, b'\x00')

    return trim(raw_r) + trim(raw_s)


def jwt(key_path, key_id, issuer):
    header = b64url(json.dumps({'alg': 'ES256', 'kid': key_id, 'typ': 'JWT'}, separators=(',', ':')).encode())
    now = int(time.time())
    payload = b64url(json.dumps({
        'iss': issuer, 'iat': now, 'exp': now + 1100, 'aud': 'appstoreconnect-v1',
    }, separators=(',', ':')).encode())
    signing_input = f'{header}.{payload}'.encode()
    der = subprocess.check_output(['openssl', 'dgst', '-sha256', '-sign', key_path], input=signing_input)
    return f'{header}.{payload}.{b64url(der_to_raw(der))}'


class Client:
    def __init__(self, key_path, key_id, issuer):
        self.key_path, self.key_id, self.issuer = key_path, key_id, issuer
        self.token = None
        self.token_at = 0

    def bearer(self):
        if self.token is None or time.time() - self.token_at > 900:
            self.token = jwt(self.key_path, self.key_id, self.issuer)
            self.token_at = time.time()
        return self.token

    def request(self, method, path, body=None, accept_conflict=False):
        data = None if body is None else json.dumps(body).encode()
        request = urllib.request.Request(
            API + '/' + path.lstrip('/'), data=data, method=method,
            headers={
                'Authorization': f'Bearer {self.bearer()}',
                'Accept': 'application/json',
                'Content-Type': 'application/json',
                'User-Agent': 'shiftfree-release',
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                raw = response.read()
                return {} if not raw else json.loads(raw)
        except urllib.error.HTTPError as error:
            detail = error.read().decode('utf-8', 'replace')
            if accept_conflict and error.code == 409:
                print(f'{method} {path} already applied')
                return {}
            raise APIError(method, path, error.code, detail) from error

    def get_all(self, path):
        items = []
        while path:
            page = self.request('GET', path)
            items.extend(page.get('data') or [])
            path = (page.get('links') or {}).get('next')
            if path and path.startswith(API):
                path = path[len(API) + 1:]
        return items


def whats_new():
    text = (ROOT / 'docs/app-store-whats-new.txt').read_text().strip() + '\n'
    if not text.strip() or len(text) > 4000:
        raise SystemExit(f'What’s New must be 1–4000 characters, found {len(text)}')
    return text


def wait_for_build(client, app_id, build_number, marketing_version):
    query = urllib.parse.urlencode({
        'filter[app]': app_id,
        'filter[version]': build_number,
        'include': 'preReleaseVersion',
        'limit': '5',
    })
    deadline = time.time() + 45 * 60
    while time.time() < deadline:
        page = client.request('GET', f'builds?{query}')
        included = {item['id']: item for item in page.get('included') or []}
        for build in page.get('data') or []:
            relation = ((build.get('relationships') or {}).get('preReleaseVersion') or {}).get('data') or {}
            version = (included.get(relation.get('id')) or {}).get('attributes', {}).get('version')
            if version != marketing_version:
                continue
            state = build['attributes'].get('processingState')
            print(f'Build {build_number} ({marketing_version}) is {state}')
            if state == 'VALID':
                return build
            if state in {'FAILED', 'INVALID'}:
                raise SystemExit(f'Apple rejected build {build_number} during processing ({state})')
        else:
            print(f'Build {build_number} is not ready yet')
        time.sleep(20)
    raise SystemExit(f'Build {build_number} was still processing after 45 minutes')


def ensure_encryption(client, build):
    if build['attributes'].get('usesNonExemptEncryption') is False:
        return
    client.request('PATCH', f"builds/{build['id']}", {'data': {
        'type': 'builds', 'id': build['id'],
        'attributes': {'usesNonExemptEncryption': False},
    }})
    print('Recorded export compliance: no non-exempt encryption')


def publish_testflight(client, app_id, build):
    notes = whats_new().strip()
    try:
        client.request('POST', 'betaBuildLocalizations', {'data': {
            'type': 'betaBuildLocalizations',
            'attributes': {'locale': 'en-US', 'whatsNew': notes},
            'relationships': {'build': {'data': {'type': 'builds', 'id': build['id']}}},
        }}, accept_conflict=True)
    except APIError as error:
        print(f'TestFlight notes were not saved: {error}')
    try:
        client.request('POST', 'betaAppReviewSubmissions', {'data': {
            'type': 'betaAppReviewSubmissions',
            'relationships': {'build': {'data': {'type': 'builds', 'id': build['id']}}},
        }}, accept_conflict=True)
        print('Submitted the build for TestFlight beta review')
    except APIError as error:
        print(f'TestFlight beta review was not submitted: {error}')
    groups = client.get_all(f'apps/{app_id}/betaGroups?limit=50')
    if not groups:
        print('No TestFlight groups exist yet. The processed build is available to the App Store Connect account holder.')
        return
    for group in groups:
        name = group['attributes'].get('name', group['id'])
        try:
            client.request('POST', f"betaGroups/{group['id']}/relationships/builds", {
                'data': [{'type': 'builds', 'id': build['id']}],
            }, accept_conflict=True)
            print(f'Added build to TestFlight group {name}')
        except APIError as error:
            print(f'Could not add the build to TestFlight group {name}: {error}')


def fill_blank(attributes, key, value):
    if value and not attributes.get(key):
        attributes[key] = value
    return attributes


def create_version(client, app_id, marketing_version):
    created = client.request('POST', 'appStoreVersions', {'data': {
        'type': 'appStoreVersions',
        'attributes': {'platform': 'IOS', 'versionString': marketing_version, 'releaseType': 'AFTER_APPROVAL'},
        'relationships': {'app': {'data': {'type': 'apps', 'id': app_id}}},
    }})
    print(f'Created App Store version {marketing_version}')
    return created['data']


def ensure_version(client, app_id, marketing_version):
    versions = client.get_all(f'apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=20')
    match = next((version for version in versions if version['attributes'].get('versionString') == marketing_version), None)
    if match:
        return match, []
    return create_version(client, app_id, marketing_version), []


def ensure_metadata(client, version, previous_versions, copied_localizations):
    state = version['attributes'].get('appStoreState')
    if state not in EDITABLE:
        print(f'Version {version["attributes"].get("versionString")} is {state}; leaving its metadata unchanged')
        return
    if version['attributes'].get('releaseType') != 'AFTER_APPROVAL':
        client.request('PATCH', f"appStoreVersions/{version['id']}", {'data': {
            'type': 'appStoreVersions', 'id': version['id'],
            'attributes': {'releaseType': 'AFTER_APPROVAL'},
        }})
    if not version['attributes'].get('copyright'):
        client.request('PATCH', f"appStoreVersions/{version['id']}", {'data': {
            'type': 'appStoreVersions', 'id': version['id'],
            'attributes': {'copyright': COPYRIGHT},
        }})
    localizations = client.get_all(f"appStoreVersions/{version['id']}/appStoreVersionLocalizations?limit=50")
    if not localizations:
        if copied_localizations:
            source = copied_localizations
        else:
            source = None
            for previous in previous_versions:
                if previous['id'] == version['id']:
                    continue
                try:
                    found = client.get_all(f"appStoreVersions/{previous['id']}/appStoreVersionLocalizations?limit=50")
                except APIError:
                    continue
                if found:
                    source = found
                    break
        for item in source or [{'attributes': {'locale': 'en-US'}}]:
            attributes = {'locale': item['attributes'].get('locale') or 'en-US', 'whatsNew': whats_new().strip()}
            for key in ('description', 'keywords', 'supportUrl', 'marketingUrl', 'promotionalText'):
                if item['attributes'].get(key):
                    attributes[key] = item['attributes'][key]
            fill_blank(attributes, 'description', DESCRIPTION)
            fill_blank(attributes, 'keywords', KEYWORDS)
            fill_blank(attributes, 'supportUrl', SUPPORT_URL)
            client.request('POST', 'appStoreVersionLocalizations', {'data': {
                'type': 'appStoreVersionLocalizations', 'attributes': attributes,
                'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': version['id']}}},
            }})
        localizations = client.get_all(f"appStoreVersions/{version['id']}/appStoreVersionLocalizations?limit=50")
    notes = whats_new().strip()
    for item in localizations:
        attributes = {'whatsNew': notes}
        current = item['attributes']
        fill_blank(attributes, 'description', DESCRIPTION if not current.get('description') else None)
        fill_blank(attributes, 'keywords', KEYWORDS if not current.get('keywords') else None)
        fill_blank(attributes, 'supportUrl', SUPPORT_URL if not current.get('supportUrl') else None)
        try:
            client.request('PATCH', f"appStoreVersionLocalizations/{item['id']}", {'data': {
                'type': 'appStoreVersionLocalizations', 'id': item['id'], 'attributes': attributes,
            }})
        except APIError as error:
            if 'whatsNew' not in error.body:
                raise
            attributes.pop('whatsNew', None)
            if attributes:
                client.request('PATCH', f"appStoreVersionLocalizations/{item['id']}", {'data': {
                    'type': 'appStoreVersionLocalizations', 'id': item['id'], 'attributes': attributes,
                }})
            print('What’s New does not apply to this first App Store version')
    review = client.request('GET', f"appStoreVersions/{version['id']}/appStoreReviewDetail")
    if not review.get('data'):
        for previous in previous_versions:
            if previous['id'] == version['id']:
                continue
            try:
                earlier = client.request('GET', f"appStoreVersions/{previous['id']}/appStoreReviewDetail")
            except APIError:
                continue
            contact = (earlier.get('data') or {}).get('attributes') or {}
            if contact.get('contactEmail') and contact.get('contactPhone'):
                client.request('POST', 'appStoreReviewDetails', {'data': {
                    'type': 'appStoreReviewDetails',
                    'attributes': {
                        'contactFirstName': contact.get('contactFirstName') or '',
                        'contactLastName': contact.get('contactLastName') or '',
                        'contactEmail': contact['contactEmail'],
                        'contactPhone': contact['contactPhone'],
                        'demoAccountRequired': bool(contact.get('demoAccountRequired')),
                        'demoAccountName': contact.get('demoAccountName') or '',
                        'demoAccountPassword': contact.get('demoAccountPassword') or '',
                        'notes': contact.get('notes') or '',
                    },
                    'relationships': {'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': version['id']}}},
                }})
                print('Copied the existing App Review contact')
                break
        else:
            raise SystemExit('App Review contact is missing. Add a name, email and phone on the version in App Store Connect, then rerun the workflow.')


def ensure_privacy_url(client, app_id):
    infos = client.get_all(f'apps/{app_id}/appInfos?limit=10')
    for info in infos:
        for localization in client.get_all(f"appInfos/{info['id']}/appInfoLocalizations?limit=50"):
            if localization['attributes'].get('privacyPolicyUrl'):
                continue
            client.request('PATCH', f"appInfoLocalizations/{localization['id']}", {'data': {
                'type': 'appInfoLocalizations', 'id': localization['id'],
                'attributes': {'privacyPolicyUrl': PRIVACY_URL},
            }})
            print(f"Set the privacy policy URL for {localization['attributes'].get('locale')}")


def require_screenshots(client, version):
    localizations = client.get_all(f"appStoreVersions/{version['id']}/appStoreVersionLocalizations?limit=50")
    for localization in localizations:
        sets = client.request('GET', f"appStoreVersionLocalizations/{localization['id']}/appScreenshotSets?include=appScreenshots&limit=20")
        shots = [item for item in sets.get('included') or [] if item.get('type') == 'appScreenshots']
        if not shots and not sets.get('data'):
            locale = localization['attributes'].get('locale')
            raise SystemExit(f'App Store version {version["attributes"].get("versionString")} has no screenshots for {locale}. Upload them in App Store Connect, then rerun the workflow.')


def matching_review(client, app_id, version, states):
    for review in client.get_all(f'apps/{app_id}/reviewSubmissions?limit=50'):
        attrs = review['attributes']
        # Apple permits drafts without a platform. The exact version ID below
        # belongs to the iOS version selected by ensure_version.
        if attrs.get('platform') not in (None, 'IOS') or attrs.get('state') not in states:
            continue
        items = client.get_all(f"reviewSubmissions/{review['id']}/items?include=appStoreVersion")
        print(f"Review {attrs['state']} ({attrs.get('platform') or 'unspecified platform'}), {len(items)} items")
        if any((item.get('relationships', {}).get('appStoreVersion', {}).get('data') or {}).get('id')
               == version['id'] for item in items):
            if len(items) != 1:
                raise SystemExit('Review contains other items. Leaving it unchanged.')
            return review['id']
    return None


def replace_review_if_requested(client, app_id, version, build, submit, expected):
    attrs = version['attributes']
    state = attrs['appStoreState']
    print(f"App Store version {attrs['versionString']} is {state}", flush=True)
    if state in EDITABLE:
        return version
    if not submit or not expected or state not in {'WAITING_FOR_REVIEW', 'IN_REVIEW'}:
        raise SystemExit(f'Cannot prepare a version in state {state}')
    path = f"appStoreVersions/{version['id']}"
    old = client.request('GET', path + '/build')['data']['attributes']['version']
    if (expected != f"{attrs['versionString']}/{old}" or build['attributes'].get('processingState') != 'VALID'
            or int(build['attributes']['version']) <= int(old)):
        raise SystemExit('The current review does not match the requested replacement.')
    review_id = matching_review(client, app_id, version, {state})
    if not review_id:
        raise SystemExit('No matching active review found.')
    require_screenshots(client, version)
    client.request('PATCH', f'reviewSubmissions/{review_id}', {'data': {
        'type': 'reviewSubmissions', 'id': review_id, 'attributes': {'canceled': True},
    }})
    print(f'Requested withdrawal of {expected} after validation of its replacement.', flush=True)
    for _ in range(60):
        time.sleep(10)
        updated = client.request('GET', path)['data']
        if updated['attributes']['appStoreState'] in EDITABLE:
            return updated
    raise SystemExit('Apple has not finished withdrawing the previous submission.')


def create_review(client, app_id, version):
    submission = client.request('POST', 'reviewSubmissions', {'data': {
        'type': 'reviewSubmissions',
        'relationships': {'app': {'data': {'type': 'apps', 'id': app_id}}},
    }})
    submission_id = submission['data']['id']
    client.request('POST', 'reviewSubmissionItems', {'data': {
        'type': 'reviewSubmissionItems',
        'relationships': {
            'reviewSubmission': {'data': {'type': 'reviewSubmissions', 'id': submission_id}},
            'appStoreVersion': {'data': {'type': 'appStoreVersions', 'id': version['id']}},
        },
    }})
    return submission_id


def prepare_app_store(client, app_id, version, build, submit=False):
    state = version['attributes'].get('appStoreState')
    if state not in EDITABLE:
        raise SystemExit(f'Cannot prepare a version in state {state}')
    require_screenshots(client, version)
    draft = matching_review(client, app_id, version, {'READY_FOR_REVIEW'})
    if not draft and state == 'READY_FOR_REVIEW':
        raise SystemExit('No matching single-version review draft found.')
    path = f"appStoreVersions/{version['id']}"
    client.request('PATCH', path + '/relationships/build', {
        'data': {'type': 'builds', 'id': build['id']},
    })
    print(f'Attached build {build["attributes"].get("version")} to version {version["attributes"].get("versionString")}')
    submission_id = draft or create_review(client, app_id, version)
    if not submit:
        print(f'Added version {version["attributes"]["versionString"]} to the review draft without submitting it.')
        print(f'https://appstoreconnect.apple.com/apps/{app_id}/distribution/ios/version/inflight')
        return
    if client.request('GET', path + '/build')['data']['id'] != build['id']:
        raise SystemExit('Apple did not confirm the selected build. Review was not submitted.')
    result = client.request('PATCH', f'reviewSubmissions/{submission_id}', {'data': {
        'type': 'reviewSubmissions', 'id': submission_id, 'attributes': {'submitted': True},
    }})
    print(f'Submitted version {version["attributes"].get("versionString")} for App Store review. It releases after Apple approves it.')
    if not result.get('data'):
        result = client.request('GET', f'reviewSubmissions/{submission_id}')
    print('Apple review status:', result['data']['attributes']['state'])


def resume_version(client, versions, marketing_version, build_number):
    version = next((v for v in versions if v['attributes']['versionString'] == marketing_version), None)
    if not version or version['attributes']['appStoreState'] not in EDITABLE:
        raise SystemExit('Resume requires an existing editable App Store version.')
    current = client.request('GET', f"appStoreVersions/{version['id']}/build").get('data')
    if current and int(current['attributes']['version']) > int(build_number):
        raise SystemExit('A newer build is already attached.')
    return version


def main():
    key_id = os.environ['ASC_KEY_ID']
    issuer = os.environ['ASC_ISSUER_ID']
    key_path = os.environ['ASC_KEY_PATH']
    build_number = os.environ['BUILD_NUMBER']
    marketing_version = plistlib.loads((ROOT / 'App/Info.plist').read_bytes())['CFBundleShortVersionString']
    submit = os.environ.get('SUBMIT_FOR_REVIEW') == 'true'
    client = Client(key_path, key_id, issuer)
    apps = client.request('GET', f'apps?filter[bundleId]={BUNDLE_ID}&limit=2')
    if not apps.get('data'):
        raise SystemExit(f'No App Store Connect app uses bundle ID {BUNDLE_ID}')
    app_id = apps['data'][0]['id']
    build = wait_for_build(client, app_id, build_number, marketing_version)
    ensure_encryption(client, build)
    resume = os.environ.get('RESUME_APP_STORE') == 'true'
    if submit and not resume:
        publish_testflight(client, app_id, build)
    versions = client.get_all(f'apps/{app_id}/appStoreVersions?filter[platform]=IOS&limit=20')
    if resume:
        version, copied = resume_version(client, versions, marketing_version, build_number), []
    else:
        version, copied = ensure_version(client, app_id, marketing_version)
    version = replace_review_if_requested(client, app_id, version, build, submit,
                                          os.environ.get('REPLACE_REVIEW', '').strip())
    ensure_privacy_url(client, app_id)
    ensure_metadata(client, version, versions, copied)
    prepare_app_store(client, app_id, version, build, submit)


if __name__ == '__main__':
    main()
