from pathlib import Path
import plistlib
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class AdConfigTests(unittest.TestCase):
    def test_generated_networks_match_reviewed_list(self):
        networks = (ROOT / 'Resources/SKAdNetworkIDs.txt').read_text().splitlines()
        self.assertEqual(len(set(networks)), len(networks))
        self.assertIn('cstr6suwn9.skadnetwork', networks)
        for network in networks:
            self.assertRegex(network, r'^[a-z0-9]{10}\.skadnetwork$')
        info = plistlib.loads((ROOT / 'App/Info.plist').read_bytes())
        self.assertEqual(info['SKAdNetworkItems'], [{'SKAdNetworkIdentifier': n} for n in networks])

    def test_development_uses_only_sample_units(self):
        info = plistlib.loads((ROOT / 'App/Info.plist').read_bytes())
        self.assertEqual(info['GADApplicationIdentifier'], 'ca-app-pub-3940256099942544~1458002511')
        source = (ROOT / 'App/Ads.swift').read_text()
        self.assertCountEqual(re.findall(r'ca-app-pub-\d+/\d+', source), [
            'ca-app-pub-3940256099942544/' + unit
            for unit in ['5575463023', '2435281174', '4411468910']
        ])
