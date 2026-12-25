# Verification

## 1.6 scheduling checks · 25 December 2026

- SwiftPM and the iOS simulator each passed 100 logic tests. New cases cover the six presets and custom cycles, 366-day generation, night shifts, clock changes, break validation, invitations, local cycle positions, conflicts, pay, backups, multi-date selection and undo after editing or clocking.
- All 15 iPhone UI scenarios passed across the main run and focused runs on iOS 27.2. New flows exercise all four Home choices, importing a first text roster, editing a custom cycle, opening the share sheet, receiving a rotation URL, choosing a different cycle day, reviewing and saving, switching calendar styles, opening the multi-day editor, detecting conflicts and undoing a batch.
- The iPad mini simulator passed both first-run and shared-rotation scenarios after dismissing the keyboard on preview. The unsigned Release device build succeeded with the app and widget at 1.6, 17 language directories each and the rotation URL scheme registered in the app. The generator and localization catalog reproduced their outputs. All 16 release/tooling tests and eight tax adapter tests passed.
- Device checks remaining include sending invitations through third-party messaging apps, installing from the App Store link, pasting a full invitation after installation, and testing a signed archive. Simulators verified the sending and opening steps separately. Translation drafts and English fallback text still need language review.

## 1.5 workplace checks · 20 December 2026

- SwiftPM and the iOS simulator each passed 90 unit tests. The workplace cases cover older backups, site assignment and removal, shift timing, duplicate and invalid pins, travel-time overrides, snooze expiry, breaks, late clock-ins and clock-out after the scheduled end.
- All ten simulator UI scenarios passed across the main run and focused reruns on iOS 27.2. The reruns verified saving a travel alert separately from location reminders, removing a workplace and reopening the job after a fix for stale row bindings. Simulated workplace events drive the confirmation tests.
- Physical-device checks remain for region crossings, background delivery, snoozing from the Lock Screen, permissions and route estimates. See the manual checks in RELEASE.md.

## 1.4.1 monetization checks · 19 December 2026

- SwiftPM and the iOS simulator each passed 78 unit tests. The shared full-screen limit was checked in both format orders across relaunch and at the rolling 24-hour boundary. Other cases covered scheduled and restored shifts, break protection, stale cache callbacks, age limits and consent retry delays.
- Five UI tests passed on the iPhone 18 Pro simulator running iOS 27.2 with ad startup disabled. A separate temporary simulator app loaded one sample interstitial after UMP permission. With presentation disabled, it checked that clock-in immediately blocked requests, cleared the cache and kept ads blocked on a break through a simulated background and return.
- A temporary simulator layout test with ad requests disabled measured the empty banner at 330 × 52 and 390 × 61 points after resizing. This covers reserved space only. SDK refresh still needs device verification.
- The unsigned iOS Release build contained version 1.4.1 for both targets, the Google sample app ID, all three test units and 50 distinct SKAdNetwork identifiers matching the source list. The project generator and localization script reproduced the checked-in outputs.
- Before distribution, verify regional UMP forms, denial and withdrawal, real connectivity loss, visible banner refresh, rotation and share sheet completion on physical devices with test units. Inspect the signed build separately without launching live ads.

## Local checks · 6 December 2026

- Xcode 27.2 simulator build: passed for the app and widget.
- `swift test --disable-sandbox`: 45 core tests passed. These cover pay calculations, including optional monthly overtime, per-shift adjustments, daylight saving changes, rotations, leave, payday planning, free-day lookup, shift search, week copy, backups and migration of older backups, OCR parsing, export safety, ad caps, and the persistent time clock with breaks and rounding.
- Full `xcodebuild test` on iPhone 18 Pro Max / iOS 27.2 (6 December 2026): 46 iOS unit tests and 2 UI smoke tests passed. The localization catalog has 210 keys across 17 languages. The UI tests create a job, leave entry and shift, open a report, and check Arabic navigation. They suppress network ads and use isolated storage. Re-run that simulator suite before release.
- The time-clock tests check persistence through backup decoding, shift creation on clock out, and retention of a timer when the proposed shift overlaps another shift.
- `scripts/localize.py` generates 189 catalog entries across 17 languages. Draft translations require native-speaker review. New help and confirmation text retains an English fallback.

## CI

GitHub Actions runs localization consistency, core and iOS unit tests, UI smoke tests, unsigned simulator Debug and device Release builds, and SwiftLint. The latest CI result should be checked at the time of release; a local pass does not prove that a GitHub runner passed. Test result bundles are uploaded as artifacts.

## Still to verify before public release

Production AdMob/UMP behavior, consent denial and revocation, signed widget App Group sharing, notification delivery across reboot and Focus, third-party calendar imports, roster OCR on diverse layouts, physical iPhone/iPad accessibility, large archives, and real App Store submission. Local builds use sample ad IDs. The deployment workflow substitutes production values in its release checkout.
