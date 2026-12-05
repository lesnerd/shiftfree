# ShiftFree

Native SwiftUI shift planning for iPhone and iPad, iOS 17+. All implemented features are free; there is no StoreKit, subscription, paywall, rewarded-ad requirement, or user account.

## Run

Open `ShiftFree.xcodeproj`, select the **ShiftFree** scheme and an iPhone simulator. Swift Package Manager resolves Google Mobile Ads 12.x and UMP 3.x; the checked-in `Package.resolved` pins the tested versions. Xcode 16+ is required (verified here with Xcode 27.2).

For a physical device, set your Apple development team and register unique app/extension identifiers and a matching App Group. The current identifiers are `app.shiftfree`, `app.shiftfree.widget`, and `group.app.shiftfree.shared`. Update the group in `Store.swift`, `ShiftFreeWidget.swift`, entitlements, and the project generator together.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift test
xcodebuild -project ShiftFree.xcodeproj -scheme ShiftFree \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO build
# Choose an installed simulator from: xcrun simctl list devices available
xcodebuild -project ShiftFree.xcodeproj -scheme ShiftFree \
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' \
  -derivedDataPath DerivedData CODE_SIGNING_ALLOWED=NO test
```

No project generator needs installing. If files/targets change, run `python3 scripts/generate_project.py`. To regenerate the complete localization catalog, run `python3 scripts/localize.py`. Both scripts use only the Python standard library.

## What is implemented

- Local month calendar with shift dots, selected-day/all-shift agenda, add/edit/delete, notes, overnight shifts, unpaid breaks and overlap validation.
- Multiple jobs with separate currencies, time zones, rates, daily/weekly thresholds, week start, overtime multiplier, weekend/night premiums and night-hour boundaries.
- Custom work/off rotation preview for up to 366 days, using local calendar arithmetic across daylight-saving changes. Rotations add independent editable shifts in one validated transaction.
- Photos picker + Apple Vision OCR entirely on-device. Editable text, conservative ISO date/24-hour parser, row-by-row review, editable dates, and explicit selection. Nothing is imported automatically.
- Permission-based local reminders, refreshed on launch, activation and edits. Up to 60 future reminders; notifications are not guaranteed alarm-clock delivery.
- WidgetKit small/medium next-shift widget, with a minimized App Group snapshot and privacy-sensitive rendering.
- CSV and PDF gross-pay reports for custom inclusive date ranges, per job/currency. CSV formula neutralization and native sharing.
- RFC 5545-style `.ics` calendar file sharing with stable event UIDs, UTC dates, escaped values, and folded lines. Import the file into a compatible calendar; this is not live calendar synchronization.
- Versioned, validated, atomic JSON persistence with file protection; previous local file retained; JSON backup/restore using Files/iCloud Drive and native sharing. Restore asks before replacing data. Corrupt source files are retained, can be exported raw, and are never silently overwritten by startup.
- 104 text entries translated into English, Spanish, French, German, Italian, Brazilian Portuguese, Russian, Ukrainian, Arabic, Hebrew, Hindi, Simplified/Traditional Chinese, Japanese, Korean, Turkish and Indonesian. SwiftUI RTL layout, system calendar, date/number/currency formatting. Translations are drafts awaiting linguistic review.
- Consent-gated AdMob adaptive banner on Reports and capped interstitial after successful report sharing. Google test IDs only. No ads in widgets, notifications, editing, OCR or backups. No cross-app tracking request; non-personalized requests and publisher first-party ID disabled. See `docs/ADS_AND_PRIVACY.md`.

## Actual boundaries

This is a tested first implementation, not full feature parity with every competitor or an App Store-ready release. Automatic CloudKit sync, live family sharing, EventKit write-through, Apple Watch, native ad cards, arbitrary table-layout OCR, time clock/geofencing, leave balances, holiday rules, double-time tiers, taxes/deductions/tips and historical effective-dated pay rates are not implemented. Manual iCloud Drive backups are available now. The app shares reports and calendar files, not a continuously updated remote calendar.

Pay estimates use elapsed time (including DST), treat breaks as removed from the end, use configurable weekend days (default Saturday/Sunday), apply additive premiums, and never compound daily and weekly overtime. Weekly overtime consumes regular hours only; daily overtime is excluded from the weekly regular allowance. Editing a job recalculates past estimates. These conventions are explicit product rules, not universal payroll law. Data limits (1000 jobs, 100,000 shifts, 30 MB backup, 1900–2200 shift dates) protect local processing; they are not monetization tiers.

See `docs/RESEARCH.md`, `docs/ARCHITECTURE.md`, `docs/RELEASE.md`, and `docs/VALIDATION.md` for evidence, implementation details and remaining release work.

## Continuous integration

GitHub Actions runs SwiftLint, localization consistency, core and iOS unit tests, UI smoke tests, and unsigned simulator Debug and iOS device Release builds on pushes and pull requests to `main`. Test result bundles are retained as workflow artifacts. For branch protection, require **Unit Tests**, **UI Tests**, both **Build iOS** matrix checks, and **SwiftLint** in repository settings. CI reports lint warnings; it does not currently enforce a zero-warning policy.

Unlike Easy IP TV, ShiftFree does not yet have an App Store deployment workflow: its app and widget need their own registered identifiers, signing profiles, App Store Connect credentials and release configuration first. CI builds are unsigned and do not publish an app.

A manually triggered TestFlight upload workflow is provided; setup and required Apple/AdMob credentials are documented in `docs/DEPLOYMENT.md`. It does not submit the app for public review.
