# Competitor and policy research

Checked 5 December 2026. Published feature boundaries can change; no fixed prices or revenue forecasts are assumed. This is a feature comparison, not a copied interface or claim of measured market rank.

| Product | Free/core offering described by publisher | Paid boundary described by publisher | ShiftFree response |
| --- | --- | --- | --- |
| Supershift | Shift templates, rotations, hours/pay reports, widgets and schedule tools | iOS calendar export, PDF export and external-calendar integration appear under Pro | Free rotations, pay reports, widget, PDF totals and ICS export; no external calendar overlay |
| MyShiftPlanner | Basic shift calendar, multiple patterns since the October 2025 free-version update, and banner ads | Pay calculation, calendar sync/live sharing, reports, leave tracking, multiple calendars | Free multiple jobs, rotations, pay reports, leave balances, payday planning, optional monthly overtime, week and year navigation, a one-year free-day lookup, and file sharing; no live sharing |
| HoursTracker | Job-based time/pay tracking, manual entries, overtime, export; free edition limits entries/jobs | Publisher listing offers upgrades and subscription web reports/rolling backups | No paid feature restrictions; manual shift entries and backups, and a basic time clock, plus optional arrival and departure reminders. No web portal |

Sources: [Supershift publisher](https://supershift.app/), [Supershift iOS feature listing](https://apps.apple.com/us/app/supershift-shift-calendar/id1104165041), [MyShiftPlanner FAQ](https://myshiftplanner.com/faqs), [MyShiftPlanner Pro](https://myshiftplanner.com/pro-pack), [MyShiftPlanner release notes](https://myshiftplanner.com/news/release-notes), [HoursTracker iOS listing](https://apps.apple.com/us/app/hours-tracker-time-tracking/id336456412). See [the full competitor feature inventory](COMPETITOR_FEATURE_INVENTORY.md). Exact free entitlement boundaries should be reconfirmed on-device before publishing comparison marketing.

## Apple

Apple's review rules require ads to fit the app's age rating, make interstitial dismissal clear, and provide an inappropriate-ad reporting mechanism. Display ads belong in the main app, not widgets or notifications. App completeness, privacy disclosures and working support links are release requirements. [App Review Guidelines, especially 2.1, 2.5.18 and 5.1](https://developer.apple.com/app-store/review/guidelines/).

ATT permission is required for tracking across other companies' apps/sites; consent elsewhere does not override denied ATT permission. ShiftFree does not request IDFA or implement cross-app tracking. Non-personalized ads alone are not proof of compliance: audit SDK behavior and the final privacy report. [Apple privacy and data use](https://developer.apple.com/app-store/user-privacy-and-data-use/).

## AdMob

Use test units during development. Adaptive banners fit the available width; interstitials should appear at natural task transitions. UMP should refresh consent information at each launch and gate requests with `canRequestAds`; expose privacy options when required. [GMA setup](https://developers.google.com/admob/ios/quick-start), [adaptive banners](https://developers.google.com/admob/ios/banner), [interstitial guidance](https://developers.google.com/admob/ios/interstitial), [UMP setup](https://developers.google.com/admob/ios/privacy).

Our chosen caps are product decisions, not Google-prescribed numbers: no interstitial in the first 24 hours; then at most two per rolling day, separated by at least 30 minutes, only immediately after successful report sharing. An unavailable ad is skipped. The application never waits for an ad to grant a feature. Banner exposure is limited to the Schedule, Jobs and Reports tabs. Native cards, mediation, experiments and production revenue optimization require measurement and are not claimed implemented or maximally profitable.

Leave and payday editing carry no banners or interstitial opportunities. Schedule, Jobs and Reports have anchored banners; full-screen ads can follow successful report sharing or appear on eligible returns to the app. See ADS_AND_PRIVACY.md.
