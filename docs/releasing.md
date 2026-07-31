# Mac App Store release runbook

Use this checklist for every Scan Screen QR Code release. The release lanes
package and upload the app, but final build selection and review submission
happen in App Store Connect.

## Prerequisites

- A clean branch based on current `master`.
- Apple Distribution and Mac Installer Distribution certificates installed in
  the login keychain.
- The Mac App Store provisioning profile available in the repository root or
  supplied through `PROVISIONING_PROFILE`.
- Fastlane and 1Password CLI installed.
- An authenticated 1Password CLI session. Run `op signin` if `op whoami`
  reports that no account is signed in.

## 1. Choose the version and build

Update `release.env`:

```text
APP_VERSION=1.0.1
BUILD_NUMBER=6
```

- `APP_VERSION` is the customer-facing version in App Store Connect. Use a
  patch bump for fixes, a minor bump for new features, and a major bump for
  breaking product changes.
- `BUILD_NUMBER` must be an integer higher than every build previously uploaded
  for this app. Apple never accepts the same build number twice, even if an
  earlier upload failed review.

The build script and Fastlane metadata lane both read this file. Environment
variables with the same names can override it for a one-off build, but normal
releases should update and commit `release.env`.

## 2. Write release notes

Replace `fastlane/metadata/en-US/release_notes.txt` with concise,
customer-facing notes:

- Lead with the user-visible outcome.
- Mention important fixes or new capabilities.
- Avoid implementation details, internal class names, and issue numbers.
- Keep claims limited to behavior verified in the release build.

Update README or help text when the shipped behavior changes. If App Store
description, keywords, screenshots, privacy answers, or review instructions
also changed, update their files under `fastlane/metadata/` before delivering
metadata.

## 3. Validate locally

Start from a clean release branch based on current `master`, then run:

```bash
swift test
./scripts/build-app.sh
```

Confirm the assembled app has the expected version:

```bash
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' \
  'build/Scan Screen QR Code.app/Contents/Info.plist'
/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' \
  'build/Scan Screen QR Code.app/Contents/Info.plist'
codesign --verify --strict --verbose=2 \
  'build/Scan Screen QR Code.app'
```

Perform a manual smoke test with the signed app:

1. Launch it and confirm the welcome window and menu-bar item appear.
2. Scan each supported code type from the test page.
3. Test full-screen and selected-area scanning.
4. Test every connected monitor, including a secondary Retina display when
   available.
5. Confirm clipboard copy, the success/failure HUD, both global shortcuts, and
   the optional URL-opening setting.
6. Quit and relaunch to confirm Screen Recording permission persists.

## 4. Build and verify the App Store package

Create the distribution-signed installer without uploading it:

```bash
fastlane package
pkgutil --check-signature build/ScanQRCode.pkg
```

Validate the package with App Store Connect without uploading:

```bash
op run --env-file=.env.asc -- fastlane verify
```

Fix all validation errors before continuing. Xcode warnings about unavailable
iOS simulators do not affect this macOS-only package if the macOS build,
signature checks, and package validation succeed.

## 5. Upload the binary and metadata

The full release lane refreshes signing assets, rebuilds the package, and
uploads it. It does not submit the app for review:

```bash
op run --env-file=.env.asc -- fastlane release
```

After the binary upload succeeds, push the release notes and listing metadata
to the version named in `release.env`:

```bash
op run --env-file=.env.asc -- fastlane deliver_metadata
```

Check processing status:

```bash
op run --env-file=.env.asc -- fastlane status
```

## 6. Finish in App Store Connect

1. Open the macOS version matching `APP_VERSION`.
2. Select the processed build with the matching `BUILD_NUMBER`.
3. Confirm export-compliance, privacy, age-rating, pricing, availability, and
   review-contact fields are complete.
4. Verify the release notes, screenshots, privacy policy URL, and review notes.
5. Choose the release timing and submit for App Review.

Do not reuse a build number if another binary is needed. Increment
`BUILD_NUMBER`, rebuild, validate, and upload again.

## 7. After approval

1. Confirm the new version is live on its Mac App Store product page.
2. Test installing or updating from the store.
3. Tag the release commit, for example `v1.0.1`, and push the tag.
4. Update `CLAUDE.md` with the live version/build and set `release.env` to the
   next planned release only when that work begins.
