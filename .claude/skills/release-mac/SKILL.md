---
name: release-mac
description: Build a signed Xcode archive of FitFileExplorer (the Mac app) and stage it on the Mac App Store. Runs the pre-flight and tests, picks the build number, archives, verifies, uploads, writes What's New and tags. Invoke with an optional bump type (build / patch / minor / major).
disable-model-invocation: true
---

# Release FitFileExplorer to the Mac App Store

The Mac version of `/release-ios`: same steps, same rules. Read `.claude/skills/release-ios/SKILL.md` for the
reasons; this file has only what differs. Scheme `FitFileExplorer`, bundle id `net.ro-z.FitFileExplorer`, App Store
name "FIT File Explorer".

Both scripts take the app, and `asc.py` takes it **before** the subcommand:

```bash
python3 scripts/bump_version.py --app fitfileexplorer
python3 scripts/asc.py --app fitfileexplorer status      # needs venv/ and .env, as for iOS
```

Without `--app` they act on ConnectStats, the iPhone app. `ASC_APP_ID` and `ASC_BUNDLE_ID` in `.env` are for
ConnectStats only: they are ignored with `--app fitfileexplorer`.

## 1. Pre-flight (all blocking unless said)

- HEAD is `origin/main`, tree clean (release-ios 2-0, 2e). Keep the commit in `$CLAUDE_JOB_DIR/tmp/pinned_sha`.
- No local package overrides, `Package.resolved` committed (release-ios 2d).
- The app has no `credentials.json` and no exercise muscles: skip 2a and 2a bis.
- `ConnectStatsServer.production` in `FitFileExplorer/src/ConnectStatsClient.swift` is
  `https://connectstats.app/prod`; the override by defaults stays inside `#if DEBUG`.
- `FitFileExplorer-Info.plist`: `ITSAppUsesNonExemptEncryption` is false.
- `FitFileExplorer/PrivacyInfo.xcprivacy` still says what the app sends and which required-reason APIs it calls. If
  it changed since the last release: the privacy label in App Store Connect must follow (no API for it, the user
  does it), and the public policy, `connectstats.app/privacy`.
- `status` shows no version waiting for review.
- Tests: `jobq xcode -project ConnectStats.xcodeproj -scheme FitFileExplorer -destination 'platform=macOS' test`.
  Read the count (28 for 3.6, more since if tests were added), not only "passed".

The sources shared with ConnectStats (`ConnectStats/src`) are part of this app: look at their changes too, not only
at `FitFileExplorer/`.

## 2. Version

`asc.py --app fitfileexplorer latest-build --version X.Y`, compared with the project. The project may already have a
version that was never uploaded: then there is nothing to bump. Build numbers went on across versions here (3.5 was
5, 3.6 is 6), so for a new version take the project's build + 1. Bump with `bump_version.py --app fitfileexplorer
--build N [--marketing X.Y]` and commit before archiving, as on iOS.

## 3. Archive and verify

```bash
D=~/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d); mkdir -p "$D"
A="$D/FitFileExplorer $(date +%d-%m-%Y,\ %H.%M).xcarchive"; echo "$A" > "$CLAUDE_JOB_DIR/tmp/archive_path"
jobq xcode -project ConnectStats.xcodeproj -scheme FitFileExplorer -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$A" -allowProvisioningUpdates archive
```

Then, on `$A/Products/Applications/FitFileExplorer.app`:

- version, build and bundle id in `$A/Info.plist`; HEAD and tree unchanged
- `codesign -d --entitlements -`: `app-sandbox` true (the store refuses the app without it), `network.client`,
  `files.user-selected.read-write`, `developer.maps`
- `lipo -archs`: x86_64 and arm64
- `Contents/Resources/PrivacyInfo.xcprivacy` and the dSYM are there

## 4. Upload, and try it in TestFlight

```bash
python3 scripts/asc.py --app fitfileexplorer upload --archive "$(cat "$CLAUDE_JOB_DIR/tmp/archive_path")"
python3 scripts/asc.py --app fitfileexplorer wait-build --version X.Y --build N    # in the background
```

An uploaded build reaches nobody but the testers. The user tries it in TestFlight for Mac **before** the version is
submitted: the store signing changes what the sandbox and keychain allow, and the tests don't see it. To check: the
update over the installed version, sign in, quit and reopen (still signed in), download and open an activity, the map.

## 5. Notes, listing, staging

- Notes as on iOS (release-ios step 6): draft, **wait for approval**, save to `release-notes/mac-X.Y.txt`, commit.
  The listing is in `en-US` only.
- Read the rest of the listing against what changed: description, support and privacy links, and the App Review
  account. Propose the edits, the user approves them. Screenshots are changed in App Store Connect.
- Stage without `--archive`, as the build is already there, and without `--screenshots` (iOS only, refused):

```bash
python3 scripts/asc.py --app fitfileexplorer stage --version X.Y --build N --notes-file release-notes/mac-X.Y.txt
```

Apple adds age rating questions over time, and refuses a submission while one has no answer (nine for 3.6). The
answers are the user's declaration: propose those of ConnectStats, the user fills them in on App Store Connect.

`stage` never submits. `submit` only when the user asks for that version, as on iOS.

## 6. Tag and report

Tag the archived commit `FitFileExplorer_X.Y` (plain numbers are the iPhone app's tags). Ask before pushing it, then
report as in release-ios step 9.
