# Official-source tax planner

Reports → Country tax planner estimates an **annual marginal income-tax component** from user-entered taxable income. It is separate from the existing per-job flat percentage. It does not turn gross shift earnings into net salary, estimate payroll withholding, combine jurisdictions automatically, or file a return. Inputs stay in memory on-device and are never included in update requests or backups.

## Verified initial coverage

The initial catalog has 39 tables across 11 countries. A table is selectable only for its displayed income period and scenario; language/currency support is not tax coverage.

| Country | Included component | Important exclusions |
| --- | --- | --- |
| United States | 2026 federal ordinary income, four filing statuses | State/local taxes, FICA, AMT, credits, preferential income |
| Canada | 2026 federal and 12 provincial/territorial components, separately | Quebec, automatic federal/provincial combination, credits, abatement, surtaxes, health premiums, CPP/QPP/EI |
| United Kingdom | England/Wales/Northern Ireland and Scotland, 2023–2026 starting tax years | Automatic Personal Allowance/taper, NI, savings/dividends, student loans |
| Israel | 2026 annualized employment brackets, including wage surtax | Automatic credit points, pension relief, National Insurance/health contributions, investment-income surtax |
| Brazil | 2026 annual base brackets | Income-dependent reduction (including zero-tax range), minimum high-income tax, INSS; this is **not final tax due** |
| France | 2025 income, one tax share | Family quotient/caps, décote, credits, social contributions, high-income surcharges |
| Austria | 2022–2026 base tariffs | Employee/family credits, social insurance, special 13th/14th salary rules |
| Belgium | 2025–2026 federal base tariffs | Tax-free allowance reduction, municipal surcharges, credits, social insurance |
| New Zealand | 2025–2026 starting income years | Credits, ACC, KiwiSaver, student loans, secondary-job withholding |
| Singapore | 2026 income / YA 2027 resident brackets | CPF, tax rebates, non-resident rules |
| South Africa | March 2026–February 2027 base brackets | Primary/age/medical rebates, UIF |

The planner asks for taxable income **after** applicable deductions/allowances, plus an optional manually determined nonrefundable credit. It sums marginal bands using Decimal and floors the credit-adjusted amount at zero. It does not round each band; currency formatting rounds the displayed result. Statutory rounding may differ. No zero-tax or full-net-pay claim is made for incomplete scenarios.

Australia's official rate page rejected automated requests during development. No Australian rates were guessed or imported from a commercial provider. Additional countries require an official-source adapter, explicit year/units/scope, fixtures and independently checked example values.

## Updating and freshness

- `scripts/tax/refresh.py` fetches free HTTPS government sources. No commercial API, API key or taxpayer data is needed.
- HTML adapters read authority tables with explicit headers, filing statuses and income years; Israel uses PDFKit text extraction on macOS. Missing/ambiguous layouts, percentages or terminal brackets fail the source.
- Downloaded rates and thresholds replace matching table IDs. Older years and failed-source records keep their prior verification timestamp. New income years are accepted only when supported by source metadata; a URL with a year in it alone is insufficient.
- Each record carries its authority URL, income period, source SHA-256, source-check timestamp and exclusions. The hash records provenance, not a digital signature.
- The app validates schema, unique IDs, official URL hosts, dates, size, bounded rates and strictly increasing finite bracket limits. It rejects older catalog timestamps and writes accepted data atomically. It never sends salary, country selection or credit inputs to the feed.
- The planner downloads the app-maintained feed from `https://raw.githubusercontent.com/lesnerd/shiftfree/tax-data/catalog.json`. GitHub serves normalized data; the upstream tax authorities are the only rate sources.
- It attempts refresh when opened (at most once per six hours per store instance) and offers manual refresh. Failed downloads retain cached data. A table checked over **14 days** ago cannot generate a new estimate, though its source and dates remain visible. A successful download does not make an old source record fresh.
- The bundled catalog works immediately while fresh. Neither a fresh source page nor an automated structural check proves that all tax law has been implemented: the listed exclusions remain applicable.

## Publication and operation

`.github/workflows/tax-data.yml` is configured for six-hour refreshes and manual runs. It tests fixtures, retrieves the previous published catalog, downloads authorities, runs the app decoder/core tests on the new artifact, and publishes only `catalog.json` to the `tax-data` branch. The branch starts from main and retains commit history; the workflow never writes main. Partial source failures publish successfully validated updates while preserving failed records and appear as run warnings. The run fails only when a country has not been verified for over 7 days, leaving a week to repair its source before the app's 14-day estimate cutoff. Total source failures also keep prior records without refreshing their source dates.

**The workflow and feed are not deployed by editing this checkout.** Merge/push the implementation to the default branch, ensure Actions and token write permission are enabled, and run “Refresh official tax tables” once. Verify the raw feed returns HTTP 200 and the planner's refresh succeeds before release. A private repository would require a public static feed; do not embed a GitHub token in the app. Scheduled Actions may be delayed/disabled by GitHub; the app's expiry gate remains necessary.

No personal Codex automation is created; the schedule belongs to the application repository's data pipeline.

## Validation

```sh
python3 -m unittest discover -s scripts/tax -p 'test_*.py'
python3 scripts/tax/refresh.py --output /tmp/shiftfree-tax-catalog.json
SHIFT_FREE_TAX_CATALOG=/tmp/shiftfree-tax-catalog.json swift test
```

Fixtures contain selected official HTML table markup and extracted Israeli PDF text from the initial source check. Tests cover official schedule totals, year/region selection, decimal-comma and annualization units, changed source rates, malformed layouts, stale/future data, duplicate IDs, credit clamping and failed-source timestamp preservation. Test amounts are taxable income, not gross wages.

Planner labels and source descriptions currently use English fallback; existing app translations remain intact. Translation review and complete country-specific payroll engines remain separate release work.
