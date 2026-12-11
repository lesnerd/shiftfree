#!/usr/bin/env python3
"""Fetch official marginal-rate tables, validate, and atomically publish a versioned catalog.
No salary data, accounts, third-party tax services or inferred rates. See docs/TAX_DATA.md.
"""
import argparse
import concurrent.futures
import datetime as dt
from decimal import Decimal
import hashlib
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
import urllib.error

ROOT = Path(__file__).resolve().parents[2]
# Half of the app's 14-day estimate cutoff, leaving time to repair a broken source.
STALE_AFTER = dt.timedelta(days=7)
SOURCES = {
    'fr': 'https://www.service-public.gouv.fr/particuliers/vosdroits/F1419',
    'us': 'https://www.irs.gov/publications/p505',
    'ca': 'https://www.canada.ca/en/revenue-agency/services/tax/individuals/tax-rates-brackets/current-year.html',
    'uk': 'https://www.gov.uk/government/publications/rates-and-allowances-income-tax/income-tax-rates-and-allowances-current-and-past',
    'nz': 'https://www.ird.govt.nz/income-tax/income-tax-for-individuals/tax-codes-and-tax-rates-for-individuals/tax-rates-for-individuals',
    'sg': 'https://www.iras.gov.sg/taxes/individual-income-tax/basics-of-individual-income-tax/tax-residency-and-tax-rates/individual-income-tax-rates',
    'br': 'https://www.gov.br/receitafederal/pt-br/assuntos/meu-imposto-de-renda/tabelas/{year}',
    'za': 'https://www.sars.gov.za/tax-rates/income-tax/rates-of-tax-for-individuals/',
    'at': 'https://www.bmf.gv.at/themen/steuern/arbeitnehmerveranlagung/steuertarif-steuerabsetzbetraege/steuertarif-steuerabsetzbetraege.html-0',
    'be': 'https://fin.belgium.be/en/private-individuals/tax-return/income/tax-rates',
    'il': 'https://www.gov.il/BlobFolder/reports/press-income-tax-brackets/he/SalaryDataDetails_tax_bracket_{year}.pdf',
}

class Tables(HTMLParser):
    def __init__(self):
        super().__init__()
        self.tables, self.text = [], []
        self.stack = []
        self.prefixes = []
        self.cell = None
        self.row = []
        self.caption = None
        self.caption_text = ''
        self.ignore = 0
    def handle_starttag(self, tag, attrs):
        if tag in ('script', 'style'): self.ignore += 1
        if tag == 'table':
            self.stack.append([]); self.caption_text = ''
            self.prefixes.append(self.plain[-1000:])
        if self.stack and tag == 'tr': self.row = []
        if self.stack and tag in ('td', 'th'): self.cell = ''
        if tag == 'caption': self.caption = ''
        if tag == 'br' and self.cell is not None: self.cell += ' '
    def handle_data(self, data):
        if not self.ignore: self.text.append(data)
        if self.cell is not None: self.cell += data
        if self.caption is not None: self.caption += data
    def handle_endtag(self, tag):
        if tag in ('script', 'style'): self.ignore = max(0, self.ignore - 1)
        if self.stack and tag in ('td', 'th') and self.cell is not None:
            self.row.append(' '.join(self.cell.split())); self.cell = None
        if self.stack and tag == 'tr': self.stack[-1].append(self.row); self.row = []
        if tag == 'caption' and self.caption is not None: self.caption_text = ' '.join(self.caption.split()); self.caption = None
        if tag == 'table' and self.stack:
            self.tables.append({'rows': self.stack.pop(), 'caption': self.caption_text, 'prefix': self.prefixes.pop(),
                                'context': ' '.join(' '.join(self.text).split())[-2000:]})
    @property
    def plain(self): return ' '.join(' '.join(self.text).split())

def require(condition, message):
    if not condition: raise ValueError(message)

def number(text, decimal_comma=False):
    text = text.replace('\u200b', '').replace('\xa0', ' ').replace('\u202f', ' ')
    pattern = r'\d[\d. ]*(?:,\d+)?' if decimal_comma else r'\d[\d, ]*(?:\.\d+)?'
    found = re.findall(pattern, text)
    result = []
    for value in found:
        value = value.strip().replace(' ', '')
        value = value.replace('.', '').replace(',', '.') if decimal_comma else value.replace(',', '')
        result.append(Decimal(value))
    return result

def rate(text):
    match = re.search(r'(\d+(?:[.,]\d+)?)\s*%', text)
    require(match is not None, 'Missing explicit percentage')
    return Decimal(match[1].replace(',', '.')) / 100

def band(upper, percentage):
    return {'upperBound': float(upper) if upper is not None else None, 'rate': float(percentage)}

def validate_bands(brackets):
    require(1 <= len(brackets) <= 30 and brackets[-1]['upperBound'] is None, 'Missing final open bracket')
    previous = Decimal(0)
    for index, row in enumerate(brackets):
        value, pct = row['upperBound'], Decimal(str(row['rate']))
        require(pct.is_finite() and 0 <= pct <= 1, 'Invalid marginal rate')
        if value is None: require(index == len(brackets) - 1, 'Open bracket before end')
        else:
            value = Decimal(str(value))
            require(value.is_finite() and previous < value <= 10**12, 'Unordered income boundaries')
            previous = value

def ranges(rows, income_column=0, rate_column=1, comma=False, open_marker=r'over|above|Acima|über|…'):
    brackets = []
    for i, row in enumerate(rows):
        values = number(row[income_column], comma)
        final = i == len(rows) - 1
        if final:
            require(re.search(open_marker, row[income_column], re.I), 'Missing explicit open-ended band')
            upper = None
        else:
            require(values, 'Missing upper limit'); upper = values[-1]
            if i > 0:
                require(len(values) == 2, 'Missing lower boundary')
                previous = Decimal(str(brackets[-1]['upperBound']))
                require(previous <= values[0] <= previous + 1, 'Discontinuous income bands')
        pct = Decimal(0) if row[rate_column] == '-' else rate(row[rate_column])
        brackets.append(band(upper, pct))
    validate_bands(brackets)
    return brackets

def date_parts(value):
    value = dt.date.fromisoformat(value)
    return {'year': value.year, 'month': value.month, 'day': value.day}

def make(country, currency, scope, year, brackets, start=None, end=None, basis=None, exclusions=None):
    validate_bands(brackets)
    return dict(id=f'{country}-{scope}-{year}', country=country, currency=currency,
                name=f'{scope} · {year}', periodStart=date_parts(start or f'{year}-01-01'),
                periodEnd=date_parts(end or f'{year}-12-31'), brackets=brackets,
                incomeBasis=basis or 'Annual ordinary taxable income after allowable deductions; resident individuals only.',
                exclusions=exclusions or 'Before personal credits, rebates and other taxes. Social insurance, pension, payroll withholding and special income rules are not included.')

def parse(key, raw, year):
    p = Tables(); p.feed(raw.decode('utf-8-sig'))
    tables = p.tables
    out = []
    if key == 'us':
        matches = [t['rows'] for t in tables if any('Schedule X' in c for row in t['rows'] for c in row)]
        require(len(matches) == 1, 'IRS rate schedule is missing or ambiguous')
        rows = matches[0]
        label = rows[0][0]
        tax_year = int(re.search(r'(20\d{2}) filing status', label)[1])
        starts = [i for i, row in enumerate(rows) if row and re.match(r'Schedule [XY]', row[0])]
        require(len(starts) == 2, 'IRS filing status layout changed')
        for start, names in zip(starts, [('Single', 'Head of household'), ('Married jointly / surviving spouse', 'Married separately')]):
            require(('Single' in rows[start][0] and 'Head of household' in rows[start][1]) if start == starts[0] else ('Married filing jointly' in rows[start][0] and 'Married filing separately' in rows[start][1]), 'IRS filing status columns changed')
            section = rows[start+3:start+10]
            require(len(section) == 7 and all(len(r) == 14 for r in section), 'IRS column layout changed')
            for column, name in zip([0, 7], names):
                brackets = []
                for i, row in enumerate(section):
                    upper_text = row[column+1]
                    if i == 6: require(re.fullmatch(r'[- ]+', upper_text), 'IRS final band changed')
                    upper = None if i == 6 else number(upper_text)[0]
                    brackets.append(band(upper, rate(row[column+4])))
                out.append(make('US', 'USD', 'Federal — '+name, tax_year, brackets,
                    exclusions='Federal ordinary income tax only. Excludes state/local taxes, Social Security, Medicare, AMT, capital gains, credits and payroll withholding. Enter taxable income after deductions.'))
    elif key == 'fr':
        matches = [t for t in tables if 'Barème progressif applicable aux revenus de' in t['caption']]
        require(len(matches)==1, 'France income-year table missing')
        table=matches[0]
        tax_year=int(re.search(r'revenus de (20\d{2})',table['caption'])[1])
        rows=[r for r in table['rows'] if len(r)==2 and '%' in r[1]]
        require(len(rows)==5,'France bracket count changed')
        out.append(make('FR','EUR','Base tariff — one tax share',tax_year,ranges(rows,comma=True,open_marker='Plus'),
            basis='Annual net taxable household income for ONE tax share only. This tool does not calculate family quotient or family tax benefits.',
            exclusions='Before the décote, credits and reductions. Excludes family-quotient caps, social contributions, high-income surcharges and special income rules. Use only for a one-share scenario.'))
    elif key == 'ca':
        for t in tables:
            caption = t['caption']
            match = re.fullmatch(r'(.+?) rate: (20\d{2})', caption)
            if not match: continue
            scope, tax_year = match[1], int(match[2])
            rows = t['rows'][2:]
            require(len(rows) >= 3 and all(len(r) == 3 for r in rows), 'CRA table layout changed')
            brackets = []
            for i, row in enumerate(rows):
                if i == len(rows)-1: require(row[1] == 'unlimited', 'CRA final band changed')
                brackets.append(band(None if i == len(rows)-1 else number(row[1])[0], rate(row[2])))
            out.append(make('CA', 'CAD', scope+' component', tax_year, brackets,
                exclusions='Selected component only: federal and provincial taxes must be considered together. Excludes basic personal credits, Quebec abatement, provincial surtaxes, health premiums, CPP/QPP, EI and other deductions.'))
        require(len(out) == 13, 'CRA jurisdiction coverage changed; review before publication')
    elif key == 'uk':
        for t in tables:
            rows = t['rows']
            if not rows or rows[0][:2] != ['Band', 'Rate']: continue
            scotland = any(r and r[0] == 'Starter rate' for r in rows)
            for column, header in enumerate(rows[0][2:], 2):
                match = re.search(r'(20\d{2}) to (20\d{2})', header)
                require(match is not None, 'HMRC year header missing')
                tax_year = int(match[1]); end_year = int(match[2])
                require(end_year == tax_year+1, 'Invalid UK tax year')
                selected = [r for r in rows[1:] if r[0] != 'Starting rate for savings' and r[column] != '—']
                brackets = ranges(selected, column, 1, open_marker='Over')
                out.append(make('GB', 'GBP', 'Scotland' if scotland else 'England, Wales, Northern Ireland', tax_year,
                    brackets, f'{tax_year}-04-06', f'{end_year}-04-05',
                    basis='Annual non-savings taxable income AFTER the applicable Personal Allowance. The allowance can taper with income; determine it using the official source.',
                    exclusions='Income tax only. Excludes National Insurance, student loans, savings/dividends and personal reliefs. The Personal Allowance and its income taper are NOT subtracted automatically.'))
    elif key == 'nz':
        require(tables and tables[0]['prefix'].endswith('From 1 April 2025'), 'NZ effective date changed; review required')
        rows = tables[0]['rows']; require(rows[0] == ['For each dollar of income', 'Tax rate'], 'NZ table changed')
        require(len(rows) == 6, 'NZ bracket count changed')
        for tax_year in range(2025, year+1):
            out.append(make('NZ','NZD','Resident income tax',tax_year,ranges(rows[1:]),f'{tax_year}-04-01',f'{tax_year+1}-03-31',
                exclusions='Before independent-earner and other tax credits. Excludes ACC levy, KiwiSaver, student loans and secondary-job withholding.'))
    elif key == 'sg':
        require(tables and tables[0]['prefix'].endswith('From YA 2024 onwards'), 'IRAS effective date changed')
        rows = tables[0]['rows']; require(len(rows) == 13 and rows[0][0] == 'Chargeable Income', 'IRAS resident table changed')
        brackets = [band(number(rows[1][0])[0], Decimal(0))]
        for i, row in enumerate(rows[1:]):
            values = number(row[0]); pct = number(row[1])[-1]/100
            require(len(values)==2, 'IRAS band format changed')
            brackets.append(band(None if i==11 else sum(values), pct))
        out.append(make('SG','SGD',f'Resident — assessment year {year+1}',year,brackets,
            basis='Annual chargeable income after deductions and personal reliefs. Assessment year follows the income year.',
            exclusions='Before personal tax rebates. Excludes CPF, non-resident taxation and special income rules.'))
    elif key == 'br':
        require(f'ano-calendário {year}' in p.plain and f'exercício {year+1}' in p.plain, 'Brazil annual tax year not confirmed')
        matches = [t for t in tables if t['rows'] and t['rows'][0] == ['Base de cálculo','Alíquota','Dedução']]
        require(len(matches)==2, 'Brazil monthly/annual table layout changed')
        rows = matches[1]['rows']; require(len(rows)==6, 'Brazil bracket count changed')
        out.append(make('BR','BRL','Annual base table BEFORE reductions',year,ranges(rows[1:],comma=True,open_marker='Acima'),
            exclusions='Base bracket calculation only. The income-dependent annual tax reduction (including the zero-tax income range), minimum tax for high incomes, credits, INSS and special income rules are NOT calculated. This is not final tax due.'))
    elif key == 'za':
        match = re.search(r'(20\d{2}) tax year \(1 March (20\d{2}) .{1,3} 28 February (20\d{2})\)', p.plain)
        require(match is not None, 'SARS tax period missing')
        end_year, start_year = int(match[1]), int(match[2])
        require(end_year==start_year+1 and int(match[3])==end_year, 'SARS period mismatch')
        rows=tables[0]['rows'];require(len(rows)==8 and rows[0][0]=='Taxable income (R)', 'SARS table changed')
        out.append(make('ZA','ZAR',f'Resident — tax year {end_year}',start_year,ranges(rows[1:]),f'{start_year}-03-01',f'{end_year}-02-28',
            exclusions='Before the primary, age-related and medical tax rebates. Excludes UIF, other contributions and special income rules.'))
    elif key == 'at':
        for t in tables:
            rows=t['rows']
            if not rows or len(rows[0])!=2:continue
            match=re.fullmatch(r'Grenzsteuersatz (20\d{2})',rows[0][1])
            if not match:continue
            require(len(rows)==8,'Austria bracket count changed')
            out.append(make('AT','EUR','Resident base tariff',int(match[1]),ranges(rows[1:],comma=True,open_marker='über'),
                exclusions='Before employee, family and other tax credits. Excludes social insurance, special payments (13th/14th salary) and special income rules.'))
    elif key == 'be':
        rows=tables[0]['rows'];require(len(rows)==6 and rows[1][0]=='Tax rate','Belgian table changed')
        for col in (1,2):
            match=re.fullmatch(r'Income tax year (20\d{2}) \(assessment year (20\d{2})\)',rows[0][col])
            require(match is not None and int(match[2])==int(match[1])+1,'Belgian income year missing')
            out.append(make('BE','EUR','Federal base tariff',int(match[1]),ranges(rows[2:],col,0,open_marker='…'),
                exclusions='Before the tax-free allowance reduction and other credits. Excludes municipal surcharges, social security and special income rules.'))
    require(out, f'No usable tables for {key}')
    return out

def parse_israel(raw, year):
    # PDFKit is available on the macOS runner; use a temporary input and no OCR guesses.
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder)/'source.pdf'; path.write_bytes(raw)
        result = subprocess.run(['swift','-module-cache-path',folder+'/cache',str(Path(__file__).with_name('extract_pdf.swift')),str(path)],check=True,capture_output=True,text=True,timeout=120)
    return parse_israel_text(result.stdout, year)

def parse_israel_text(text, year):
    # PDFKit versions differ in how they order and space digits next to Hebrew text.
    separator = r'[ \u200e\u200f\u202a-\u202e\u2066-\u2069]?'
    years = [separator.join(str(year)), separator.join(str(year)[::-1])]
    require(any(re.search(pattern, text) for pattern in years),
            f'Israel PDF year missing; extracted text begins {" ".join(text.split())[:160]!r}')
    first = text.split('שווי נקודת זיכוי')[0]
    # Rows read rate, limit, cumulative tax; some PDFKit versions emit each row right to left.
    matches = re.findall(r'(\d+)%\s*\n\s*([\d,]+|מעל)\s*\n\s*([\d,+]+)',first)
    if len(matches)!=7:
        matches = [(pct,boundary,total) for total,boundary,pct in re.findall(r'([\d,+]+)\s*\n\s*([\d,]+|מעל)\s*\n\s*(\d+)%',first)]
    require(len(matches)==7 and matches[-1][1]=='מעל',f'Israel PDF bracket layout changed; extracted text begins {first[:700]!r}')
    brackets=[band(None if boundary=='מעל' else Decimal(boundary.replace(',',''))*12,Decimal(pct)/100) for pct,boundary,_ in matches]
    return [make('IL','ILS','Annual employment income incl. wage surtax',year,brackets,
        exclusions='Annualized official monthly wage brackets, including the wage surtax. Before credit points and pension-related credits. Excludes National Insurance, health insurance, pension contributions and additional investment-income surtax.')]

def fetch(key, url, fixture_dir=None):
    if fixture_dir:
        suffix='.pdf' if key=='il' else '.html'
        return (fixture_dir/(key+suffix)).read_bytes()
    # CRA's public page times out with the custom identifier; its standard request works.
    request = url if key == 'ca' else urllib.request.Request(url,headers={'User-Agent':'ShiftFree tax-table updater (public official data)'})
    for attempt in range(2):
        try:
            with urllib.request.urlopen(request,timeout=45) as response:
                require(urllib.parse.urlparse(response.url).scheme=='https','Non-HTTPS redirect')
                require(urllib.parse.urlparse(response.url).hostname==urllib.parse.urlparse(url).hostname,'Unexpected source redirect')
                raw=response.read(5_000_001)
            break
        except (urllib.error.URLError, TimeoutError):
            if attempt == 1: raise
    require(len(raw)<=5_000_000,'Oversized source')
    if key=='il': require(raw.startswith(b'%PDF'),f'Source did not return a PDF; received {raw[:80]!r}')
    return raw

def refresh(output, fixture_dir=None, year=None, previous=None):
    now=dt.datetime.now(dt.timezone.utc).replace(microsecond=0)
    year=year or now.year
    stamp=now.isoformat().replace('+00:00','Z')
    tables=[];failures=[]
    def one(key):
        url=SOURCES[key].format(year=year)
        raw=fetch(key,url,fixture_dir)
        values=parse_israel(raw,year) if key=='il' else parse(key,raw,year)
        for value in values:
            value.update(sourceURL=url,sourceSHA256=hashlib.sha256(raw).hexdigest(),verifiedAt=stamp)
        return values
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as executor:
        jobs={executor.submit(one,key):key for key in SOURCES}
        for future in concurrent.futures.as_completed(jobs):
            key=jobs[future]
            try: tables.extend(future.result())
            except Exception as error: failures.append(f'{key}: {error}')
    # Keep historical and failed-source records without changing their verification timestamps.
    old_path=previous or output
    if old_path.exists():
        old=json.loads(old_path.read_text())
        new_ids={t['id'] for t in tables}
        tables.extend(t for t in old['tables'] if t['id'] not in new_ids)
    require(tables,'All tax sources failed')
    require(len(tables)==len({t['id'] for t in tables}),'Duplicate table IDs')
    for t in tables:validate_bands(t['brackets'])
    catalog={'schemaVersion':1,'generatedAt':stamp,'tables':sorted(tables,key=lambda t:t['id'])}
    output.parent.mkdir(parents=True,exist_ok=True)
    temp=output.with_suffix('.tmp');temp.write_text(json.dumps(catalog,ensure_ascii=False,indent=2)+'\n');temp.replace(output)
    for failure in failures:print(f'::warning::{failure}',file=sys.stderr)
    print(f'{len(tables)} tables across {len({t["country"] for t in tables})} countries; {len(failures)} source failures')
    return failures

def stale_countries(tables, now):
    newest={}
    for t in tables:
        checked=dt.datetime.fromisoformat(t['verifiedAt'].replace('Z','+00:00'))
        newest[t['country']]=max(newest.get(t['country'],checked),checked)
    return sorted(country for country,checked in newest.items() if now-checked>STALE_AFTER)

if __name__=='__main__':
    parser=argparse.ArgumentParser()
    parser.add_argument('--output',type=Path,default=ROOT/'Resources/tax-catalog.json')
    parser.add_argument('--fixtures',type=Path)
    parser.add_argument('--year',type=int)
    parser.add_argument('--previous',type=Path)
    args=parser.parse_args()
    refresh(args.output,args.fixtures,args.year,args.previous)
    # Source failures stay warnings until the app's freshness window is at risk.
    stale=stale_countries(json.loads(args.output.read_text())['tables'],dt.datetime.now(dt.timezone.utc))
    for country in stale:
        print(f'::error::{country} tables were last verified over {STALE_AFTER.days} days ago; the app stops estimating after 14 days',file=sys.stderr)
    sys.exit(bool(stale))
