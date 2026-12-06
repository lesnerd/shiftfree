# Verification — 6 December 2026

## Local checks

- Xcode 27.2 simulator build: passed for the app and widget.
- `swift test --disable-sandbox`: 45 core tests passed. These cover pay calculations, including optional monthly overtime, per-shift adjustments, daylight saving changes, rotations, leave, payday planning, free-day lookup, shift search, week copy, backups and migration of older backups, OCR parsing, export safety, ad caps, and the persistent time clock with breaks and rounding.
- Full `xcodebuild test` on iPhone 18 Pro Max / iOS 27.2 (6 December 2026): 46 iOS unit tests and 2 UI smoke tests passed. The localization catalog has 210 keys across 17 languages. The UI tests create a job, leave entry and shift, open a report, and check Arabic navigation. They suppress network ads and use isolated storage. Re-run that simulator suite before release.
- The time-clock tests check persistence through backup decoding, shift creation on clock out, and retention of a timer when the proposed shift overlaps another shift.
- `scripts/localize.py` generates 189 catalog entries across 17 languages. Draft translations require native-speaker review. New help and confirmation text retains an English fallback.

## CI

GitHub Actions runs localization consistency, core and iOS unit tests, UI smoke tests, unsigned simulator Debug and device Release builds, and SwiftLint. The latest CI result should be checked at the time of release; a local pass does not prove that a GitHub runner passed. Test result bundles are uploaded as artifacts.

## Still to verify before public release

Production AdMob/UMP behavior, consent denial and revocation, signed widget App Group sharing, notification delivery across reboot and Focus, third-party calendar imports, roster OCR on diverse layouts, physical iPhone/iPad accessibility, large archives, and real App Store submission. There are no production ad IDs in the app.
