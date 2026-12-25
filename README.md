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

## Assistants

Ask Siri “When is my next shift in ShiftFree?” or look up a date in Shortcuts. To use a local MCP client or bot, open Home → Settings → Assistants → Live assistants and pair over Wi-Fi. Agents can read live shifts and request additions, edits, clock-ins and clock-outs. Each change requires approval in ShiftFree. [See setup and examples](docs/ASSISTANTS.md).

## New in 1.6

- With no jobs, Home offers a rotation, roster import, time tracking and a paycheck estimate. A zero rate skips rotation earnings. The paycheck option starts with 14 days and requires a rate. Adjust the period, pattern and shift times before previewing. A new job is created only when you save or clock in.
- Schedule → More → Rotation supports 4 on/4 off, 2 days/2 nights/4 off, DuPont, Panama 2-2-3, 24 on/48 off, 24 on/96 off and a custom cycle. Tap a numbered day to change its type, remove it or start there. Set times and unpaid breaks by type. End times at or before the start fall on the following day. A 24-hour shift ends at the same local time tomorrow, so actual hours can change across daylight saving.
- Preview up to 366 days. Pay totals cover the new shifts with the job’s pay rules and existing overtime history. Overlaps with scheduled shifts, recorded hours and leave across jobs are listed separately and skipped. Missing local times require adjustment. The last saved pattern and cycle position for each job are included in backups. Applied shifts remain individually editable. **Undo added shifts** removes unchanged additions from the last rotation during the current session, keeping edits, recorded hours and job settings.
- **Share rotation** sends a readable description and a ShiftFree link. If a messaging app does not open the link, copy the message into Rotation → Use a shared rotation. The recipient chooses a job, date and cycle day and reviews before adding. Shared patterns are independent copies. Invitations omit dates, job identity, pay, locations, notes and exceptions.
- Month and week calendars show shift labels and symbols, with arrows for overnight continuations and dots for job colors. D means day, E evening, N night and 24 a full day. Use the button beside the legend to switch to compact dots. Shift labels can be set in the editor or inferred from local start time. Schedule → More → Edit multiple days changes labels or breaks or deletes planned shifts starting on the chosen job-local dates. Recorded hours are excluded.

## What is implemented

- Local month, week, and year calendar with shift dots, selected-day or selected-week agenda, add/edit/delete, notes, overnight shifts, unpaid breaks and overlap validation. The year view opens the chosen month. Week columns follow the device calendar’s first weekday.
- Save named shift templates, apply them to the selected date with a review step, and duplicate a shift to the next day. Templates are included in JSON backups and retain local wall time across daylight-saving changes.
- Persistent one-at-a-time time clock on the schedule: clock in for a job, see elapsed time, start and end breaks, clock out to create a shift, or discard the timer. Break time becomes the shift’s unpaid break. An optional per-job rule rounds clocked start and end times to 1–30 minutes. When one scheduled shift overlaps the rounded time entry, confirm the match to keep its original hours for comparison and use actual hours for pay. Notes and adjustments carry over. Multiple overlaps or an existing clocked entry keep the timer running until resolved.
- Home shows the current or upcoming shift, job picker and clock controls. During a session it displays paid time and estimated gross earnings before rounding, tax and adjustments. The dial marks the current position between clock-in and the expected end. Start, Now and End appear on Home and in the expanded Live Activity (iOS 17 uses elapsed time in place of Now in the activity). Breaks pause earnings while the dial keeps moving. The app uses the scheduled end for shifts starting up to an hour after clock-in or already underway. Set an expected end manually for an unscheduled session. Open Settings from the gear on Home.
- The Live Activity shows a work or break timer, a progress bar when an end is known, and a timestamped gross estimate. The app requests updates every 15 seconds in the foreground and on clock changes. While suspended, the amount may lag. The compact Island pairs a progress ring with earnings when the end is known. The earnings display falls back to a timer when iOS marks the estimate stale. Turn off earnings under Home → Settings → Live Activity.
- Reports → Earnings dashboard shows six calendar months of estimated gross or net per job, including planned shifts and paid leave, plus current-month hours and gross change from the previous month.
- Search shifts by job name or note. Copy the selected week’s shifts to the next week, or delete them after confirmation.
- Optional positive or negative tip/adjustment per shift, included in estimated pay, reports and CSV. An optional flat tax percentage per job, plus percentage deductions marked pre-tax or post-tax, shows one estimated net. It is not tax advice or payroll withholding.
- Hourly raises take effect on a date. Shifts before that date, and the earlier part of an overnight shift, stay on the earlier rate. The shift editor shows the gross and estimated-net change of taking or editing a shift, including overtime it pushes onto other shifts in the same job week or month.
- Paid vacation, sick, or other leave can be included at the job’s hours per leave day. Unpaid leave is never paid, and leave hours do not count toward overtime. Each job can set a monthly gross or net goal; Reports shows this month’s progress and an estimate of how many more shifts that would take.
- A payslip can be compared with the estimate for its period. The difference is flagged when it exceeds 1 currency unit or 1% of the estimate, whichever is larger.
- Reports include an annual country tax planner with 39 official-source tables across 11 countries. It estimates selected income-tax components from entered taxable income, with source dates, explicit exclusions, a bundled/cache fallback and a 14-day freshness gate. A six-hour repository workflow can publish updates after deployment. This is not gross-to-net payroll; see `docs/TAX_DATA.md` for exact coverage and activation.
- Multiple jobs with separate currencies, time zones, rates, daily/weekly thresholds, optional monthly overtime, week start, overtime multiplier, optional daily double-time tier, weekend/night premiums and night-hour boundaries. Monthly overtime counts regular hours in the job’s calendar month and does not stack with daily or weekly overtime.
- Seven selectable colors per job, visible in the job list, shift rows and calendar dots. Older backups default to teal.
- Photos picker + Apple Vision OCR entirely on-device. Editable text, conservative ISO date/24-hour parser, row-by-row review, editable dates, and explicit selection. Nothing is imported automatically.
- **Jobs → Add location** saves one or more named workplaces. Search Apple Maps, tap the map or use your current location. The first site is the default. Choose a different one in the shift editor. Templates, copies and recorded hours retain the selection. Removing a site returns its shifts to the default.
- Enable arrival or departure reminders independently per site. **Reminder settings** controls radius (100–1,000 m, default 150 m), earliest arrival (0–60 minutes before the shift, default 60) and snooze (5–60 minutes, default 10). Entry prompts require an upcoming or active shift at the selected workplace and no running timer. Leaving prompts for the running timer at that workplace, including after scheduled hours, except during a break. Snooze in the app or on a notification. Clock changes require confirmation.
- iOS region monitoring needs notifications, Always location access and Precise Location. Up to 20 sites can have location reminders enabled. Delivery depends on iOS, Background App Refresh and Focus. Being inside when the window opens does not trigger an entry. JSON backups include pins. Enable location reminders again after restoring.
- **Travel time alert** uses a saved commute duration plus extra time in place of the global leave reminder. Enter a duration or request a one-time driving, walking or transit estimate from your current location using Apple Maps. Refresh the estimate manually when needed. Home and the shift editor show when to leave.
- **Forgot to clock in?** appears on Home five minutes into an ongoing shift. Choose your actual start between the scheduled start and now. A timer started at least five minutes late can also be corrected back toward its scheduled start before the first break. A late arrival prompt offers the scheduled start as a shortcut.
- Permission-based local reminders, refreshed on launch, activation and edits. Settings → Smart shift alerts adds wake-up, departure, start and end notifications across jobs. The earliest 60 alerts are scheduled with duplicates collapsed per shift and time. These are device preferences outside the backup. iOS may silence notifications.
- Per-job vacation allowance and vacation/sick/unpaid/other leave entries, with yearly used/remaining balances, calendar markers, PDF summary and all-day calendar export. Leave days are entered explicitly and absences crossing New Year are split by year. Pay for a leave day is optional and uses the rate in effect that day.
- Weekly, every-two-weeks or monthly payday planning per job, with month-end handling and calendar markers. Payday dates are estimates, not bank or payroll integrations.
- From the selected day, find the next shift, the next day with no shift or leave, and the next free Saturday and Sunday. The search looks one year ahead and can jump the calendar to that date.
- WidgetKit small/medium next-shift widget, with a minimized App Group snapshot and privacy-sensitive rendering.
- CSV and PDF gross-pay reports for custom inclusive date ranges, per job/currency. CSV formula neutralization and native sharing.
- Quick report ranges for this week, this month, last month and this year. A per-job payday-to-payday selector uses that job's time zone; it is a convenience range and may differ from an employer's actual payroll period.
- Printable monthly schedule PDF with a calendar grid and paginated shift details (job, time, break, notes, paid hours), exported from Reports using the month of the From date. The PDF respects RTL column order for Arabic and Hebrew.
- RFC 5545-style `.ics` calendar file sharing with stable event UIDs, UTC dates, escaped values, and folded lines. Import the file into a compatible calendar.
- Settings → Apple Calendar offers optional one-way sync of scheduled shifts from today through the next year on activation and edits. Full access allows updates and removals in a dedicated ShiftFree calendar under the default account. Disabling sync leaves published events intact. Past dates are outside the sync window.
- Versioned, validated, atomic JSON persistence with file protection; previous local file retained; JSON backup/restore using Files/iCloud Drive and native sharing. Restore asks before replacing data. Corrupt source files are retained, can be exported raw, and are never silently overwritten by startup.
- Text entries present across English, Spanish, French, German, Italian, Brazilian Portuguese, Russian, Ukrainian, Arabic, Hebrew, Hindi, Simplified/Traditional Chinese, Japanese, Korean, Turkish and Indonesian. Core leave/payday/double-time/time-clock/template labels are translated; new help text uses English fallback. SwiftUI RTL layout and locale-aware date/number/currency formatting. Translations are drafts awaiting linguistic review.
- Consent-gated AdMob adaptive banners anchored above the Schedule, Jobs and Reports tab bar with capped App Open ads on return and interstitials after successful report sharing. Up to two full-screen ads combined per rolling 24 hours. Running clocks, breaks and ongoing scheduled shifts are ad-free. Development builds use Google test IDs only. No ads in widgets, notifications, editing, OCR or backups. No cross-app tracking request; non-personalized requests and publisher first-party ID disabled. See `docs/ADS_AND_PRIVACY.md`.

## Actual boundaries

This is a tested first implementation, not full feature parity with every competitor or an App Store-ready release. Automatic sync is not implemented. Live family sharing, EventKit write-through, Apple Watch, native ad cards, arbitrary table-layout OCR, automatic clock-in, holiday rules, and comprehensive country-specific payroll taxes are not implemented. Manual shift tips/adjustments, effective-dated hourly rates, percentage deductions, and a flat per-job tax percentage are available; the separate country planner covers selected income-tax components only. Paid leave is included when a job sets hours per leave day. Vacation allowance remains a fixed per-job annual figure, not a jurisdiction-specific accrual calculation. Manual iCloud Drive backups are available now. The app shares reports and calendar files, not a continuously updated remote calendar.

Pay estimates use elapsed time (including DST), treat breaks as removed from the end, use configurable weekend days (default Saturday/Sunday), apply additive premiums, and never compound daily, weekly, and monthly overtime. An optional daily double-time tier overrides the regular overtime rate beyond its threshold. Weekly and monthly overtime consume regular hours only; daily overtime is excluded from those allowances. Monthly overtime is off until a job sets a threshold, then it resets at that job’s month boundary. Editing a job recalculates past estimates, except an hourly raise, which leaves earlier shifts on the earlier rate. A free weekend means Saturday and Sunday in the device time zone, not each job’s paid-weekend days. These conventions are explicit product rules, not universal payroll law. Data limits (1000 jobs, 100,000 shifts, 100,000 leave entries, 30 MB backup, 1900–2200 dates) protect local processing; they are not monetization tiers.

See `docs/COMPETITOR_FEATURE_INVENTORY.md` for the detailed competitor feature list, and `docs/RESEARCH.md`, `docs/ARCHITECTURE.md`, `docs/RELEASE.md`, and `docs/VALIDATION.md` for evidence, implementation details and remaining release work.

## Continuous integration

GitHub Actions runs SwiftLint, localization consistency, core and iOS unit tests, UI smoke tests, and unsigned simulator Debug and iOS device Release builds on pushes and pull requests to `main`. The two builds run in the unit-test job after the tests, so the workflow asks for two Macs instead of four. Test result bundles are retained as workflow artifacts. For branch protection, require **Unit Tests**, **UI Tests**, and **SwiftLint** in repository settings. CI reports lint warnings; it does not currently enforce a zero-warning policy.

Unit tests, UI tests, and the unsigned builds use GitHub's Intel macOS 26 image (`macos-26-intel`) with Xcode 26. The Apple silicon images (`macos-15` and `macos-26`) are not being assigned during the current runner shortage. Tests use any available iPhone, create one only when the runner has none, and pass that simulator id to xcodebuild. SwiftLint runs on Ubuntu from the official 0.65.1 Linux binary.

A manually triggered TestFlight upload workflow is provided; setup and required Apple/AdMob credentials are documented in `docs/DEPLOYMENT.md`. A previous upload reached App Store Connect. It does not submit the app for public review.
