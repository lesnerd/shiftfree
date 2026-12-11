from contextlib import redirect_stderr
import datetime as dt
import io
import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch
from decimal import Decimal
import refresh

FIXTURES = refresh.ROOT/'Tests/TaxSourceFixtures'

class TaxSourceTests(unittest.TestCase):
    def tables(self, key):
        return refresh.parse(key, (FIXTURES/(key+'.html')).read_bytes(), 2026)
    def total(self, table, income):
        lower=Decimal(0);total=Decimal(0);income=Decimal(income)
        for band in table['brackets']:
            upper=Decimal(str(band['upperBound'])) if band['upperBound'] is not None else income
            total+=max(0,min(income,upper)-lower)*Decimal(str(band['rate']))
            lower=upper
        return total
    def test_official_worked_schedule_values(self):
        us=self.tables('us')
        self.assertEqual(len(us),4)
        self.assertEqual(self.total(us[0],100000),Decimal('16712'))
        self.assertEqual(self.total(us[2],100800),Decimal('11600'))
        il=refresh.parse_israel_text((FIXTURES/'il.txt').read_text(),2026)[0]
        self.assertEqual(self.total(il,228000),Decimal('34992'))
        nz=self.tables('nz')[0]
        self.assertEqual(self.total(nz,100000),Decimal('22877.5'))
        sg=self.tables('sg')[0]
        self.assertEqual(self.total(sg,320000),Decimal('44550'))
        za=self.tables('za')[0]
        self.assertEqual(self.total(za,1878600),Decimal('666339'))
    def test_years_regions_and_units(self):
        ca=self.tables('ca')
        self.assertEqual(len(ca),13)
        self.assertEqual(ca[0]['brackets'][0]['upperBound'],58523)
        self.assertEqual(ca[0]['periodStart']['year'],2026)
        self.assertEqual(self.tables('fr')[0]['periodStart']['year'],2025)
        self.assertEqual(self.tables('br')[0]['brackets'][0]['upperBound'],29145.6)
        self.assertEqual(self.tables('at')[0]['brackets'][0]['upperBound'],13539)
        self.assertEqual(self.tables('be')[1]['brackets'][0]['upperBound'],16720)
        uk=self.tables('uk')
        self.assertEqual(len(uk),8)
        self.assertEqual(self.total(uk[0],50000),Decimal('12460'))
        self.assertEqual(uk[0]['periodStart']['month'],4)
        self.assertEqual(uk[0]['periodStart']['day'],6)
    def test_changed_rates_are_read_from_source(self):
        raw=(FIXTURES/'nz.html').read_bytes().replace(b'10.5%',b'11.5%')
        self.assertEqual(refresh.parse('nz',raw,2026)[0]['brackets'][0]['rate'],0.115)
    def test_ambiguous_missing_or_unordered_source_fails(self):
        raw=(FIXTURES/'nz.html').read_bytes()
        with self.assertRaises(ValueError):refresh.parse('nz',raw.replace(b'From 1 April 2025',b'From 1 April 2027'),2026)
        with self.assertRaises(ValueError):refresh.parse('nz',raw.replace(b'10.5%',b'unknown'),2026)
        with self.assertRaises(ValueError):refresh.parse('nz',raw.replace(b'$53,500',b'$5,000'),2026)
        with self.assertRaises(ValueError):refresh.parse('br',(FIXTURES/'br.html').read_bytes(),2027)
        with self.assertRaises(ValueError):refresh.parse('us',b'<html>Unavailable</html>',2026)
        with self.assertRaises(ValueError):refresh.parse_israel_text((FIXTURES/'il.txt').read_text().replace('10%',''),2026)
    def test_new_effective_date_does_not_rewrite_historical_years(self):
        raw=(FIXTURES/'nz.html').read_bytes()
        changed=raw.replace(b'From 1 April 2025', b'From 1 April 2027')+b'<p>Archived rates: From 1 April 2025</p>'
        with self.assertRaises(ValueError):refresh.parse('nz',changed,2027)
        raw=(FIXTURES/'sg.html').read_bytes()
        changed=raw.replace(b'From YA 2024 onwards', b'From YA 2028 onwards')+b'<p>From YA 2024 onwards</p>'
        with self.assertRaises(ValueError):refresh.parse('sg',changed,2027)

    def test_failures_do_not_relabel_old_verification_as_fresh(self):
        with tempfile.TemporaryDirectory() as folder:
            path=Path(folder)/'catalog.json'
            old=self.tables('nz')[0]
            old.update(sourceURL=refresh.SOURCES['nz'], sourceSHA256='a'*64, verifiedAt='2026-01-01T00:00:00Z')
            path.write_text(json.dumps({'schemaVersion':1,'generatedAt':'2026-01-01T00:00:00Z','tables':[old]}))
            with patch.object(refresh,'fetch',side_effect=OSError('offline')),redirect_stderr(io.StringIO()):
                errors=refresh.refresh(path,year=2026)
            self.assertEqual(len(errors),len(refresh.SOURCES))
            self.assertEqual(json.loads(path.read_text())['tables'][0]['verifiedAt'],old['verifiedAt'])

    def test_israel_year_survives_pdfkit_digit_ordering(self):
        text=(FIXTURES/'il.txt').read_text()
        for year in ('2026','6202','2 0 2 6','\u200f6202','6 2 0 2'):
            changed=re.sub(r'2026|6202',year,text)
            self.assertEqual(len(refresh.parse_israel_text(changed,2026)[0]['brackets']),7)
        with self.assertRaises(ValueError):refresh.parse_israel_text(re.sub(r'2026|6202','2025',text),2026)
        mirrored=refresh.parse_israel_text((FIXTURES/'il-right-to-left.txt').read_text(),2026)[0]
        self.assertEqual(mirrored['brackets'],refresh.parse_israel_text(text,2026)[0]['brackets'])

    def test_only_sources_nearing_app_expiry_fail_the_run(self):
        now=dt.datetime(2026,12,20,tzinfo=dt.timezone.utc)
        tables=[{'country':'IL','verifiedAt':'2026-12-12T00:00:00Z'},
                {'country':'NZ','verifiedAt':'2026-12-01T00:00:00Z'},
                {'country':'NZ','verifiedAt':'2026-12-19T00:00:00Z'},
                {'country':'FR','verifiedAt':'2026-12-01T00:00:00Z'}]
        self.assertEqual(refresh.stale_countries(tables,now),['FR','IL'])

if __name__=='__main__':unittest.main()
