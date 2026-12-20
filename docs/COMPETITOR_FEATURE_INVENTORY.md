# Competitor feature inventory

Checked 6 December 2026. This is a broad inventory of **publicly advertised iOS features** for the three direct competitors already tracked in [RESEARCH.md](RESEARCH.md): Supershift, MyShiftPlanner, and Hours Tracker. It covers the distinct capabilities relevant to scheduling, time tracking, pay, reports, sharing, device integrations, and feature limits. It does not include every small UI setting or bug fix in years of release notes, and cannot reveal undocumented features. Platform support and paid boundaries may change. The ShiftFree column describes the current repository, not a release promise.

**ShiftFree status:** **Yes** = available free; **Partial** = similar result with narrower behavior; **No** = absent. A feature being listed here does not make it an automatic product requirement. Paid/free labels follow explicit publisher statements where available; **Core** is an inference when a feature appears in the general app guide without a Pro label, and **Unclear** means the source does not establish a tier.

## Supershift

Sources: publisher [feature page][S1], [iOS App Store description][S2], and [help/FAQ][S3]. The App Store description explicitly identifies the three Pro features marked below. Other listed features are advertised without an unambiguous tier split.

| Feature advertised for iOS | Tier | ShiftFree | Difference or implementation note | Source |
| --- | --- | --- | --- | --- |
| Local schedule usable offline without an account | Advertised core | Yes | Local JSON archive; no account | [S2] |
| Work shifts and personal events in one calendar | Unclear | Partial | Work shifts and leave; no personal-event calendar | [S1] |
| Reusable shift templates | Unclear | Yes | Save a shift as a named template, then apply it to a selected date and review before saving | [S1] |
| Custom repeating rotations, including named complex patterns | Unclear | Partial | Binary work/off pattern with fixed times | [S1], [S2] |
| Plan rotations up to two years per entry | Unclear | Partial | Current UI caps one generated rotation at 366 days | [S2], [S3] |
| Multiple shifts on one day, including split/on-call and second-job work | Unclear | Partial | Multiple nonoverlapping shifts work; no on-call type | [S2] |
| Multiple jobs and separate event calendars | Unclear | Partial | Multiple jobs; no separate personal-event calendars | [S2] |
| Custom colors, emoji, and icons per shift type | Unclear | Partial | Seven colors per job; no per-shift icons or emoji | [S2] |
| Dark mode | Unclear | Yes | Uses iOS appearance; no in-app theme selector | [S2] |
| Share a schedule with family, friends, or coworkers and keep them updated | Unclear | Partial | Share a static calendar file; no live subscription/sharing | [S1], [S2] |
| Schedule-aware wake-up alarms assigned to shift types | Unclear | Partial | Per-shift local notifications; no alarm-clock integration | [S1], [S2] |
| Hours, pay, overtime, and shift differential calculations | Unclear | Partial | Gross pay, daily/weekly overtime, weekend/night premiums; no arbitrary shift-type differential | [S1], [S2] |
| Counts by shift type, including vacation, sickness, and training | Unclear | Partial | Leave categories and totals; no arbitrary shift-type counts | [S2] |
| Reports by week, month, year, or custom range | Unclear | Yes | Quick week/month/year ranges plus custom dates; reports show per-job totals | [S1] |
| Copy or delete multiple calendar entries together | Unclear | Partial | Duplicate one shift to the next day; copy the selected week to the next week or delete all of its shifts. No arbitrary multi-selection | [S3] |
| Several home/lock-screen widgets and day, two-week, four-week, agenda views | Unclear | Partial | Small/medium next-shift widget only | [S1], [S2] |
| Apple Watch app and countdown complications | Unclear | No | No Watch target | [S2] |
| Optional cloud sync and device restore | Unclear | Partial | Manual file backup/restore; no automatic sync | [S2], [S3] |
| Direct export into Apple, Google, or Outlook device calendars | **Pro** | Partial | Share an ICS file for manual import; no live write-through | [S2] |
| Printable monthly schedule PDF with times, breaks, notes, location, and hours | **Pro** | Partial | Printable month grid and paginated shift details include times, breaks, notes, and hours; the PDF omits workplace locations | [S2] |
| Display external calendar appointments beside shifts | **Pro** | No | No EventKit calendar overlay | [S2], [S3] |

## MyShiftPlanner

Sources: current [Pro Pack page][M1], [using-the-app guide][M2], [FAQ][M3], and [release notes][M4]. The FAQ still describes multiple patterns as Pro, but the October 2025 release notes say multiple patterns became free. The inventory follows that later announcement. Team/manager capabilities are listed separately because they require connection to the publisher’s companion scheduling service.

| Feature advertised for iOS | Tier | ShiftFree | Difference or implementation note | Source |
| --- | --- | --- | --- | --- |
| Month, week, and year calendar views; jump to date | Core | Yes | Month grid, week strip, and a year of months that opens the selected month. Device calendar chooses the first weekday | [M2] |
| Built-in shift patterns and custom rota setup/preview | Core | Partial | Custom binary pattern; no named built-in patterns or shift-type sequence editor | [M2], [M4] |
| Multiple future rota patterns in one calendar | **Free since v6.4.5** | Partial | Can add more rotations as shifts, but cannot save/edit pattern definitions or effective dates | [M4] |
| Shift picker for rapid entry of many dates | Core | Partial | Rotation batch creation; no tap-to-paint shift picker | [M2] |
| Day editing of scheduled and actual times, notes, breaks, reminders, pay details | Mixed | Partial | Shift times, note, unpaid break, reminder, pay rules; no planned-versus-actual record | [M2] |
| Paid and unpaid breaks | Mixed | Partial | Unpaid break minutes only | [M3], [M4] |
| Overtime before and after a shift, including two overtime segments | Mixed | Partial | Automatic overtime from time worked; no separate segment entries | [M4] |
| Multiple shifts and half-day/“Off” adjustments on a day | **Pro** | Partial | Multiple nonoverlapping shifts and leave; no off override or half-day shift type | [M1] |
| Annual leave allowance, leave entries, remaining balance, and monthly leave reports | **Pro** | Partial | Fixed annual allowance, entries and balance; no accrual policy or dedicated monthly leave report | [M1] |
| Time off in lieu (TOIL) earned/banked/taken | **Pro** | No | No TOIL ledger | [M1], [M4] |
| Gross pay calculation from shift rates | **Pro** | Yes | Per-job gross estimate; exact payroll rules may differ | [M1], [M2] |
| Automatic overtime based on weekly and monthly thresholds | **Pro** | Yes | Daily, weekly, and optional monthly thresholds. Monthly overtime counts regular hours only and does not stack | [M4] |
| Different pay rate by leave type | **Pro** | No | Leave pay excluded from estimates | [M4] |
| Work/time reports for hours, overtime, leave, and pay; export/email | **Pro** | Partial | CSV/PDF gross reports; no Excel workbook or distinct timesheet report | [M1], [M3] |
| Weekly/monthly and other payday recurrences with calendar markers | **Pro** | Partial | Weekly, biweekly, monthly; no other schedules or payday calendar export | [M1], [M4] |
| Default and per-shift reminder settings | **Pro** | Partial | Per-shift reminders; no reusable default per shift type | [M1], [M2] |
| Multiple job/person calendars | **Pro** | Partial | Multiple jobs; no independent personal/family calendars | [M1], [M2] |
| Overlay two owned or shared calendars to compare availability | **Pro** | No | No overlay | [M1], [M2] |
| Live sharing with another user | **Pro** | No | Static file sharing only | [M1] |
| Direct device-calendar sync and import personal appointments into notes | **Pro** | Partial | ICS export only; no direct sync or event import | [M1] |
| Custom icons for days, shifts, overtime, and leave | **Pro** | No | No icon assignment | [M1], [M4] |
| “Am I On?” search for a shift, next day off, or next free weekend | Mixed | Partial | Next shift, next day off, and next free Saturday–Sunday within one year of the selected day. No named-shift search | [M2] |
| Search for common days off across two calendars | **Pro** | No | Requires calendar overlay | [M2] |
| Country-specific public holidays | Core/settings | No | No holiday source | [M2], [M4] |
| Theme, first weekday, week numbering, display/layout choices | Core/settings | Partial | iOS theme and configurable pay-rule week start; no calendar display settings | [M2], [M4] |
| Widgets showing schedule information | Unclear | Partial | Next-shift widget only | [M4] |
| Share the viewed calendar as an image | Unclear | No | File sharing uses ICS/CSV/PDF | [M4] |
| Linked team calendar, open shifts, availability, requests/approvals, and timesheet submissions/downloads | **Companion team service** | No | Requires employer/team workflow and backend | [M2], [M4] |
| Pro-Lite temporary access by watching a rewarded ad | Commercial model | Not applicable | ShiftFree features have no ad unlock or paywall | [M4] |
| Free-version banner and Pro ad removal | Commercial model | Different | ShiftFree has a consent-gated Reports banner and no paid removal | [M3] |

## Hours Tracker: Time Tracking

Sources: publisher-maintained [iOS App Store listing][H1] and its version history on that page. The listing states a free limit of three jobs and 21 days of entries; Premium allows unlimited entries with up to five jobs, and Unlimited removes the job cap. Web reporting and rolling backups are described as an optional subscription. It does not label every individual time-tracking feature as free or paid.

| Feature advertised for iOS | Tier | ShiftFree | Difference or implementation note | Source |
| --- | --- | --- | --- | --- |
| Manual clock-in/out timer | Unclear | Yes | One active job at a time | [H1] |
| Pause, resume, and automatic or manual breaks while timed | Unclear | Partial | Start and end breaks on the running time clock; break time becomes unpaid break minutes on clock out. No automatic breaks | [H1] |
| Backdate or future-date timer start, stop, break, and pause | Unclear | Partial | Manually edit shift times; active clock starts at current time | [H1] |
| One or several jobs clocked in simultaneously | Unclear | Partial | One active clock total | [H1] |
| Quick manual time entry and editing | Unclear | Yes | Native shift editor | [H1] |
| Unlimited-length comments with optional inclusion in exports | Unclear | Partial | Shift notes capped at 2,000 characters; ICS and CSV include notes | [H1] |
| Tags and filtered/custom views | Unclear | No | No tags or filters | [H1] |
| Tips, mileage, and positive/negative pay or time adjustments | Unclear | Partial | One positive or negative money adjustment per shift (tips, bonuses, deductions), shown in reports and CSV. No mileage or time adjustments | [H1] |
| Per-job hourly pay and estimated tax percentage | Unclear | Yes | Per-job hourly pay and a flat estimated tax percentage, shown as an after-tax estimate in reports and PDF | [H1] |
| Daily and weekly overtime calculations | Unclear | Yes | Also supports optional daily double-time tier | [H1] |
| Day/week/month and pay-period reports | Unclear | Partial | Any custom date range, but no saved pay-period grouping | [H1] |
| Search entries and pay periods, including filters by tag and year | Unclear | Partial | Search shifts by job name or note; date-range report filtering. No tags or year filter | [H1] |
| Target-hours reminder | Unclear | No | No worked-hours threshold alert | [H1] |
| Scheduled-workday clock-in reminders | Unclear | Partial | Shift-start notifications and optional clock-in prompts on arrival | [H1] |
| Location arrival/departure reminders and automatic geofenced tracking | Unclear | Partial | Optional workplace arrival and departure reminders. Clock changes require confirmation. | [H1] |
| Automatic time rounding, including six-minute increments | Unclear | Yes | Per-job rounding of time-clock start and end to 1, 5, 6, 10, 15, or 30 minutes; manual entries are not rounded | [H1] |
| Copy an existing job or time entry | Unclear | Partial | Duplicate a shift to the next day or copy a whole week; no job copy | [H1] |
| Inline edit of entry times/duration with end-time calculation | Unclear | Partial | Shift editor changes start/end, but has no duration field or inline list edit | [H1] |
| Apple Watch timers, tags, and dictated comments | Unclear | No | No Watch app | [H1] |
| Home widget for time/pay at a glance | Unclear | Partial | Next-shift widget; no live time/pay widget | [H1] |
| Live Activities with per-job or single-activity preference | Unclear | No | No Live Activity | [H1] |
| Entries calendar and colored jobs | Unclear | Yes | Shift calendar shows selected colors for each job | [H1] |
| Alternative dark/tinted app icons and tinted widgets | Mixed | Partial | Uses one app icon; widget follows system appearance | [H1] |
| CSV, formatted-text, and spreadsheet export | Mixed | Partial | CSV and PDF; no formatted-text or XLSX export | [H1] |
| Passcode, Touch ID, or Face ID app lock | Unclear | No | Device-level protection and protected local files; no in-app lock | [H1] |
| Cloud backup/restore with one free reusable slot | Free account feature | Partial | Manual JSON file backup/restore, including through Files/iCloud Drive | [H1] |
| Web reports, charts, desktop exports, and rolling backups | **Optional subscription** | No | No account/server/web portal | [H1] |
| More than three jobs and longer than 21 days of stored entries | **Premium/Unlimited** | Yes | ShiftFree has no pay tier; technical safety limits are 1,000 jobs and 100,000 shifts | [H1] |

## Cross-product gaps to evaluate

These are the largest distinct capabilities in the inventory that ShiftFree does not yet provide. They are grouped for planning, not promised for release.

1. **Calendar depth:** calendar icons, arbitrary bulk edit, public holidays, personal event overlay, and direct EventKit sync. Week and year navigation, a printable month grid, and week copy/delete are available.
2. **Sharing and sync:** automatic multi-device backup/sync, live family calendars, and conflict handling.
3. **Time and pay:** concurrent clocks, mileage and time adjustments, paid breaks, TOIL, leave pay, and effective-dated rates. Optional monthly overtime, time-clock breaks, time-clock rounding, per-shift money adjustments, and a flat tax estimate are available.
4. **Discovery and output:** common days off across two calendars, tagged filters, detailed pay-period reports, XLSX export, and image sharing. A one-year next-shift, day-off, and free-weekend lookup and shift search by job or note are available.
5. **Device features:** Apple Watch, Live Activities, stronger shift alarms, and optional app lock.
6. **Employer workflows:** open-shift requests, approvals, availability and submitted timesheets are separate multi-user systems, not simply local calendar additions.

The existing free ShiftFree features and known limits are documented in [README.md](../README.md). Source labels below are direct product pages, not third-party feature comparisons.

[S1]: https://supershift.app/
[S2]: https://apps.apple.com/us/app/supershift-shift-calendar/id1104165041
[S3]: https://supershift.app/help.html
[M1]: https://myshiftplanner.com/pro-pack
[M2]: https://myshiftplanner.com/support/mobile-using-app-v6-1
[M3]: https://myshiftplanner.com/faqs
[M4]: https://myshiftplanner.com/news/release-notes
[H1]: https://apps.apple.com/us/app/hours-tracker-time-tracking/id336456412
