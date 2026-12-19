# TestFlight deployment

The **Deploy to TestFlight** GitHub Actions workflow is manually started from Actions. It runs the iOS unit and UI tests, then signs the app and widget with automatic provisioning, exports an App Store IPA, verifies both signed bundles, and uploads it to App Store Connect. After processing, the workflow attaches the build and release notes to an App Store review draft. Leave the submission checkbox unchecked to stop there. Selecting it also distributes to existing TestFlight groups and submits to Apple. The version is set to release automatically after Apple approves it. No tag or ordinary push starts a deployment.

## Apple setup

1. Register the app bundle ID `app.shiftfree` and widget ID `app.shiftfree.widget` under your Apple Developer team. Enable App Groups on both and register `group.app.shiftfree.shared`. The source, both entitlements and the Xcode project currently use these exact identifiers. If they are unavailable, update all of those locations and the generator together before deployment.
2. Create the `app.shiftfree` app record in App Store Connect. Obtain Apple Development and Apple Distribution certificates **with their private keys**, each exported as a password-protected `.p12`. Automatic signing uses the development identity while archiving and the distribution identity while exporting. Create an App Store Connect team API key with sufficient permissions for app upload and automatic provisioning, and note its key ID and issuer ID. Ensure the team has accepted its agreements.
3. Configure the following repository secrets in GitHub Settings → Secrets and variables → Actions → Secrets. Copy values securely through GitHub; do not commit them or send private keys in chat.

| Secret | Value |
| --- | --- |
| `APP_STORE_CONNECT_API_KEY_ID` | API key ID |
| `APP_STORE_CONNECT_API_ISSUER_ID` | API issuer ID |
| `APP_STORE_CONNECT_API_KEY_BASE64` | Base64 of the `.p8` key file |
| `CERTIFICATE_BASE64` | Base64 of the Apple Distribution `.p12` including its private key |
| `CERTIFICATE_PASSWORD` | Password for the distribution `.p12` |
| `DEVELOPMENT_CERTIFICATE_BASE64` | Base64 of the Apple Development `.p12` including its private key |
| `DEVELOPMENT_CERTIFICATE_PASSWORD` | Password for the development `.p12` |

Generate a single-line base64 string locally with `base64 -i /path/to/file | tr -d '\n'` and paste it directly into the corresponding secret field. Treat the encoded output as sensitive.
Both certificates must contain the configured `APPLE_TEAM_ID` in the certificate subject's Organizational Unit (`OU`) field. The identifier in an Apple Development certificate's displayed name may differ from the team ID. A certificate for a different Apple team cannot sign this app.

## AdMob setup

Set these repository **variables** under Settings → Secrets and variables → Actions → Variables:

| Variable | Value |
| --- | --- |
| `APPLE_TEAM_ID` | Ten-character Apple Developer team ID |
| `ADMOB_APP_ID` | Production iOS app ID (`ca-app-pub-…~…`) |
| `ADMOB_BANNER_ID` | Production banner unit ID (`ca-app-pub-…/…`) |
| `ADMOB_APP_OPEN_ID` | Production App Open unit, distinct from the banner and interstitial. |
| `ADMOB_INTERSTITIAL_ID` | Production interstitial unit ID (`ca-app-pub-…/…`) |

Configure UMP regional messages in AdMob and verify them on real devices. The deployment job rejects missing IDs and Google's sample publisher ID. It replaces test IDs in the CI checkout only; development builds keep test ads. Review the current SKAdNetwork list and SDK privacy disclosures before distributing. Set up a published privacy policy/support page, App Store privacy labels and age rating as described in RELEASE.md.

## Run and troubleshoot

Open Actions → **Deploy to TestFlight** → **Run workflow** on `main`. The workflow uses a temporary keychain and lets Xcode create/download appropriate profiles for each target. Its App Store Connect key must have permission for automatic provisioning and the certificate must belong to the same team. Both app and widget bundle IDs and their App Group must already be registered with matching capabilities. GitHub-hosted runners are ephemeral; temporary signing material is deleted after each run.

The GitHub Actions run number becomes `CFBundleVersion` for both targets. `CFBundleShortVersionString` is the marketing version in both Info.plists and in `scripts/generate_project.py`, currently `1.4.2`. App Store Connect requires a build number greater than any existing build for that marketing version. If prior uploads use higher numbers or a run is retried, update the workflow's build numbering before uploading again. The run summary records signature, team, App Group, version, production ad ID, attribution and privacy manifest checks for both the archive and the IPA. Archive/export logs are in the workflow run; test result bundles are uploaded even on test failure. An upload is not proof that Apple finished processing the build.

Verify the workflow on a real release candidate, inspect the uploaded build in App Store Connect, validate widgets and consent on devices, and complete the release checks in RELEASE.md before distribution.
