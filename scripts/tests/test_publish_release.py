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

    def test_no_distribution_without_explicit_opt_in(self):
        env = dict(ASC_KEY_ID='test', ASC_ISSUER_ID='test', ASC_KEY_PATH='test', BUILD_NUMBER='12')
        with patch.dict(os.environ, env, clear=True), patch.object(publish, 'Client') as client, \
                patch.object(publish, 'wait_for_build'), patch.object(publish, 'ensure_encryption'), \
                patch.object(publish, 'publish_testflight') as distribute, \
                patch.object(publish, 'ensure_version', return_value=({}, [])), \
                patch.object(publish, 'ensure_privacy_url'), patch.object(publish, 'ensure_metadata'), \
                patch.object(publish, 'prepare_app_store') as prepare:
            client.return_value.request.return_value = {'data': [{'id': 'app'}]}
            publish.main()
            distribute.assert_not_called()
            self.assertIs(prepare.call_args.args[-1], False)

if __name__ == '__main__':
    unittest.main()
