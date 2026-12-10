# What’s new in 1.1

Version 1.0 was the first TestFlight build: a local month calendar, jobs with daily and weekly overtime, rotations, on-device roster OCR, reminders, a next-shift widget, and CSV, PDF, and calendar-file export.

Version 1.1 adds planning, a time clock, and pay estimates. Older backups still open. New fields use defaults, so an archive that has not used them calculates as it did in 1.0. Pay figures remain estimates, not payroll, withholding, or tax advice.

## Schedule

- Week and year calendars. The year view opens the month you choose.
- Seven colors per job, shown on the job list, shift rows, and calendar dots. Older backups stay teal.
- Named shift templates, applied to a date after review, and duplication of a shift onto the next day.
- Search by job name or note.
- Copy the selected week to the next week, or delete that week after confirmation.
- From the selected day, look one year ahead for the next shift, the next day with no shift or leave, and the next free Saturday and Sunday.

## Time clock

- One clock at a time: clock in, see elapsed time, start and end breaks, clock out into a shift, or discard the timer.
- Break time becomes the shift’s unpaid break.
- An optional per-job rule rounds clocked start and end times to 1–30 minutes.
- A conflicting shift is rejected and the running timer is kept.

## Time off and payday

- Vacation, sick, unpaid, and other leave, with yearly used and remaining balances, calendar markers, a PDF summary, and an all-day calendar export.
- Paid leave is optional and uses the job’s hours per leave day and the rate in effect that day. Unpaid leave is never paid. Leave hours do not count toward overtime.
- Weekly, every-two-weeks, or monthly payday dates per job, with calendar markers. These are estimates, not a bank or payroll connection.

## Pay estimates

- Optional monthly overtime. It counts regular hours in the job’s calendar month and does not stack with daily or weekly overtime.
- An optional daily double-time tier.
- Hourly raises on a date. Shifts before that date, and the earlier part of an overnight shift, stay on the earlier rate. Other job edits still recalculate history.
- A positive or negative tip or adjustment on a shift.
- A flat tax percentage per job, plus percentage deductions marked pre-tax or post-tax, shown as one estimated net.
- The shift editor shows the gross and estimated-net change of taking or editing a shift, including overtime it pushes onto other shifts in that job’s week or month.
- A monthly gross or net goal, with this month’s progress and an estimate of how many more shifts that would take.
- A payslip comparison for the same period. The difference is flagged when it exceeds 1 currency unit or 1% of the estimate, whichever is larger.

## Reports

- Quick ranges for this week, this month, last month, and this year, plus a payday-to-payday range in that job’s time zone.
- A printable monthly schedule PDF, with a calendar grid and paginated shift details.
- The reports banner sits above the tab bar.

## Country tax planner

Reports include an annual planner with 39 official-source tables across 11 countries. It estimates selected income-tax components from taxable income you enter, and it shows the source and what it leaves out. A table last checked more than 14 days ago cannot produce a new estimate. This planner is separate from the per-job flat percentage. It does not turn shift earnings into net salary.

## Reminders

Reminders are scheduled only after notification permission is allowed.
