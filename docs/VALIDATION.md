# Verification — 5 December 2026

## Repository inspection

Cloned `https://github.com/lesnerd/shiftfree.git` into `/Users/lesnerd/dev/shiftfree`. The remote was empty, with no commits or existing application files. No existing source was removed. Implementation was staged in the Codex workspace, built and tested, then copied into the requested checkout without replacing `.git`. No commit or push was performed.

## Core tests

The initial 14-test Foundation suite passed with `swift test` on macOS. The final expanded suite has **17 tests**, all passing inside the iOS simulator test target, including configurable weekends, sub-minute premium boundaries and migration of earlier pay rules. Other cases cover daily/weekly overtime without double-counting, midweek report history, midnight and DST, rotations, backup round trips, malformed data/overlaps, roster review, CSV/ICS safety and ad caps.

## Xcode builds

Xcode 27.2 (27B52), explicitly selected with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` because the machine's global selection points to CommandLineTools.

- iPhone simulator app and WidgetKit extension build: **passed**.
- Final `xcodebuild test` on iPhone 18 Pro / iOS 27.2: **passed**, 17 logic tests and 2 UI tests, zero failures.
- Unsigned iOS device Release build: **passed** (`generic/platform=iOS`, `CODE_SIGNING_ALLOWED=NO`). This is not a signed archive, distribution validation or physical-device test.
- GMA **12.14.0** and UMP **3.1.0** resolved and compiled; exact package revisions are checked into `Package.resolved`.

## Interface checks

Automated English flow launches the app, creates a job, saves a shift and opens the gross-pay report. Arabic smoke test launches with an Arabic locale and checks localized navigation. Screenshots of Arabic RTL schedule and English report were exported and visually inspected. UI runs deliberately suppress ads and use isolated test storage. They do not validate live consent forms/ad fill. An intermediate rerun exposed legacy test-data decoding after the weekend setting was added; the final build includes a default-value migration plus regression test and passed the rerun.

The localization generator checks **104 entries × 17 languages** for complete catalog coverage. The translations are drafts, not certified linguistic review. System-generated messages and exported CSV technical headers remain system-language/English as appropriate.

## Not verified

Actual AdMob fill/UMP forms and real-device consent flows, signed widget App Group sharing, notification delivery across reboot/Focus, third-party calendar imports, exhaustive OCR/table inputs, physical iPad/landscape/accessibility coverage, multi-page PDF rendering, very large archive performance, App Store submission and live revenue were not verified. No production ads or tracking credentials were used. See RELEASE.md for remaining work.
