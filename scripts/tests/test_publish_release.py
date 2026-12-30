import importlib.util
import os
import plistlib
from unittest.mock import Mock, patch
from pathlib import Path
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location('publish_release', Path(__file__).resolve().parents[1] / 'publish_release.py')
publish = importlib.util.module_from_spec(spec)
spec.loader.exec_module(publish)


class PublishReleaseTests(unittest.TestCase):
    def test_whats_new_fits_the_app_store_field(self):
        text = publish.whats_new()
        self.assertTrue(text.strip())
        self.assertLessEqual(len(text), 4000)

    def test_der_signature_becomes_64_bytes(self):
        with tempfile.TemporaryDirectory() as folder:
            key = Path(folder) / 'key.pem'
            subprocess.check_call(['openssl', 'ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', str(key)], stdout=subprocess.DEVNULL)
            der = subprocess.check_output(['openssl', 'dgst', '-sha256', '-sign', str(key)], input=b'app-store')
            raw = publish.der_to_raw(der)
        self.assertEqual(len(raw), 64)

    def test_versions_match(self):
        def version(target):
            return plistlib.loads((publish.ROOT / target / 'Info.plist').read_bytes())['CFBundleShortVersionString']
        self.assertEqual(version('App'), version('Widget'))

    def test_draft_stops_after_adding_review_item(self):
        client = Mock()
        client.get_all.return_value = []
        client.request.return_value = {'data': {'id': 'draft'}}
        version = {'id': 'version', 'attributes': {'appStoreState': 'PREPARE_FOR_SUBMISSION', 'versionString': '1.3'}}
        build = {'id': 'build', 'attributes': {'version': '12'}}
        with patch.object(publish, 'require_screenshots'):
            publish.prepare_app_store(client, 'app', version, build)
        self.assertEqual([call.args[:2] for call in client.request.call_args_list], [
            ('PATCH', 'appStoreVersions/version/relationships/build'),
            ('POST', 'reviewSubmissions'),
            ('POST', 'reviewSubmissionItems'),
        ])

    def review(self, state='READY_FOR_REVIEW'):
        client = Mock()
        client.get_all.side_effect = [
            [{'id': 'review', 'attributes': {'platform': 'IOS', 'state': state}}],
            [{'relationships': {'appStoreVersion': {'data': {'id': 'version'}}}}],
        ]
        version = {'id': 'version', 'attributes': {'appStoreState': state, 'versionString': '1.6'}}
        build = {'id': 'new', 'attributes': {'version': '22', 'processingState': 'VALID'}}
        return client, version, build

    def test_draft_platform_is_optional_but_version_must_match(self):
        for platform, target, expected in [(None, 'version', 'review'), (None, 'other', None),
                                           ('MAC_OS', 'version', None)]:
            with self.subTest(platform=platform, target=target):
                client, version, _ = self.review()
                reviews, items = client.get_all.side_effect
                reviews[0]['attributes']['platform'] = platform
                items[0]['relationships']['appStoreVersion']['data']['id'] = target
                client.get_all.side_effect = [reviews, items]
                self.assertEqual(publish.matching_review(client, 'app', version, {'READY_FOR_REVIEW'}), expected)

    @patch.object(publish, 'require_screenshots')
    def test_existing_draft_uses_verified_build(self, _):
        client, version, build = self.review()
        client.request.side_effect = [{}, {'data': build}, {'data': {'attributes': {'state': 'WAITING_FOR_REVIEW'}}}]
        publish.prepare_app_store(client, 'app', version, build, True)
        self.assertEqual([call.args[:2] for call in client.request.call_args_list], [
            ('PATCH', 'appStoreVersions/version/relationships/build'),
            ('GET', 'appStoreVersions/version/build'),
            ('PATCH', 'reviewSubmissions/review'),
        ])
        self.assertEqual(client.request.call_args.args[2]['data']['attributes'], {'submitted': True})

    @patch.object(publish, 'require_screenshots')
    def test_wrong_attached_build_is_never_submitted(self, _):
        client, version, build = self.review()
        client.request.side_effect = [{}, {'data': {'id': 'old'}}]
        with self.assertRaises(SystemExit):
            publish.prepare_app_store(client, 'app', version, build, True)
        self.assertEqual(client.request.call_count, 2)

    def test_withdrawal_requires_explicit_matching_build_and_valid_replacement(self):
        for submit, expected, number, state in [(False, '1.6/21', '22', 'VALID'), (True, '', '22', 'VALID'),
                                               (True, '1.6/20', '22', 'VALID'), (True, '1.6/21', '21', 'VALID'),
                                               (True, '1.6/21', '22', 'INVALID')]:
            client, version, build = self.review('WAITING_FOR_REVIEW')
            build['attributes'].update(version=number, processingState=state)
            client.request.return_value = {'data': {'attributes': {'version': '21'}}}
            with self.assertRaises(SystemExit):
                publish.replace_review_if_requested(client, 'app', version, build, submit, expected)
            self.assertTrue(all(call.args[0] == 'GET' for call in client.request.call_args_list))

    def test_mixed_review_is_untouched(self):
        client, version, build = self.review('IN_REVIEW')
        reviews, items = client.get_all.side_effect
        client.get_all.side_effect = [reviews, items + [{'relationships': {}}]]
        client.request.return_value = {'data': {'attributes': {'version': '21'}}}
        with self.assertRaisesRegex(SystemExit, 'other items'):
            publish.replace_review_if_requested(client, 'app', version, build, True, '1.6/21')
        self.assertEqual(client.request.call_count, 1)

    @patch.object(publish, 'require_screenshots')
    @patch.object(publish.time, 'sleep')
    def test_withdraw_matching_review_and_wait_for_editable_version(self, sleep, _):
        client, version, build = self.review('WAITING_FOR_REVIEW')
        editable = {'id': 'version', 'attributes': {'appStoreState': 'DEVELOPER_REJECTED'}}
        client.request.side_effect = [{'data': {'attributes': {'version': '21'}}}, {},
                                      {'data': version}, {'data': editable}]
        result = publish.replace_review_if_requested(client, 'app', version, build, True, '1.6/21')
        self.assertEqual(result, editable)
        self.assertEqual(sleep.call_count, 2)
        cancel = client.request.call_args_list[1].args
        self.assertEqual(cancel[:2], ('PATCH', 'reviewSubmissions/review'))
        self.assertEqual(cancel[2]['data']['attributes'], {'canceled': True})

    def test_resume_only_replaces_an_older_or_equal_build_on_an_editable_version(self):
        client, version, _ = self.review()
        for number in ('21', '22', '23'):
            client.request.return_value = {'data': {'attributes': {'version': number}}}
            if number == '23':
                with self.assertRaisesRegex(SystemExit, 'newer build'):
                    publish.resume_version(client, [version], '1.6', '22')
            else:
                self.assertEqual(publish.resume_version(client, [version], '1.6', '22'), version)
        version['attributes']['appStoreState'] = 'WAITING_FOR_REVIEW'
        for versions in ([], [version]):
            with self.assertRaisesRegex(SystemExit, 'editable'):
                publish.resume_version(client, versions, '1.6', '22')

    def test_no_distribution_without_explicit_opt_in(self):
        env = dict(ASC_KEY_ID='test', ASC_ISSUER_ID='test', ASC_KEY_PATH='test', BUILD_NUMBER='12')
        with patch.dict(os.environ, env, clear=True), patch.object(publish, 'Client') as client, \
                patch.object(publish, 'wait_for_build'), patch.object(publish, 'ensure_encryption'), \
                patch.object(publish, 'publish_testflight') as distribute, \
                patch.object(publish, 'ensure_version', return_value=({'attributes': {
                    'appStoreState': 'PREPARE_FOR_SUBMISSION', 'versionString': '1.6'}}, [])), \
                patch.object(publish, 'ensure_privacy_url'), patch.object(publish, 'ensure_metadata'), \
                patch.object(publish, 'prepare_app_store') as prepare:
            client.return_value.request.return_value = {'data': [{'id': 'app'}]}
            publish.main()
            distribute.assert_not_called()
            self.assertIs(prepare.call_args.args[-1], False)

if __name__ == '__main__':
    unittest.main()
