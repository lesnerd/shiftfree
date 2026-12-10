import importlib.util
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
        self.assertLessEqual(len(text), 4000)
        self.assertIn('time clock', text)

    def test_der_signature_becomes_64_bytes(self):
        with tempfile.TemporaryDirectory() as folder:
            key = Path(folder) / 'key.pem'
            subprocess.check_call(['openssl', 'ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', str(key)], stdout=subprocess.DEVNULL)
            der = subprocess.check_output(['openssl', 'dgst', '-sha256', '-sign', str(key)], input=b'app-store')
            raw = publish.der_to_raw(der)
        self.assertEqual(len(raw), 64)


if __name__ == '__main__':
    unittest.main()
