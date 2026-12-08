# Release work and honest scope

## External setup still needed

1. Apple developer team, unique bundle IDs, App Group entitlement and device signing. Simulator builds do not prove provisioning or real widget data sharing.
2. AdMob application/units and regional UMP messages. Test identifiers remain intentionally checked in. Confirm test ad fill, denial/revocation, offline behavior, banner resizing, interstitial close/report controls, expired ads and frequency limits on a device. No live-ad impressions were requested for testing.
3. A published privacy policy and support contact under the owner's control, final App Store privacy labels, age rating, export-compliance answers and screenshots. Review SDK manifests and Google's current SKAdNetwork identifiers before submission.
4. Native-speaker review of all draft translations and localized payroll explanations. Test accessibility, large Dynamic Type, iPad split view, landscape and locales with non-Gregorian calendars. English and Arabic simulator smoke tests are automated; they are not exhaustive localization certification.

## Functional follow-up

- Automatic cloud sync and collaborative calendars need a conflict/identity model, CloudKit capabilities and multi-device testing. Files/iCloud Drive backup/restore works without these.
- OCR is text recognition plus conservative line parsing. General tables, employee-name column assignment, handwriting and arbitrary date conventions require additional recognition and review design.
- Pay is an estimate engine, not legal payroll software. Exact break timing, holidays, country payroll withholding, leave accruals, and jurisdiction presets are absent. Hourly raises, percentage deductions, optional paid leave, and a flat tax percentage are estimates only. A raise keeps earlier shifts on the earlier rate; other job edits recalculate history. Weekend days are configurable (default Saturday/Sunday).
- Native ad cards are not implemented; the SDK-backed adaptive banner and interstitial are. Revenue is unmeasured and no profitability claim is made.
- Apple Watch, geofencing, EventKit sync/overlays, public roster links, PDF calendar grids and automatic cloud backups are absent.

## Manual acceptance before shipping

Verify data survives force quit/restart; corrupt archive can be exported and safely restored; interrupted write does not replace the last valid data; oversized/unsupported/overlapping backups are rejected. Test overnight/DST shifts, multiple currencies, week-boundary reports and pay rules against intended user contracts. Exercise photo OCR with mixed-language rosters, explicit row selection and duplicate import rejection. Inspect multipage PDFs and ICS import in Apple Calendar/Google/Outlook, notification permissions/Focus/reboot, and widget refresh after edits. Check consent denial/revocation and absence of salary data in all network requests. Finish device and iPad QA before submission.
