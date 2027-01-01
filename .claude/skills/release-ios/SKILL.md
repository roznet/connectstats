---
name: release-ios
description: Build a signed Xcode archive of ConnectStats ready for App Store upload — runs the release pre-flight (real credentials, production server default, privacy files), the unit tests, picks the next build number from App Store Connect, bumps the version, archives, verifies, tags, writes the App Store notes and stages the version on App Store Connect. Invoke with an optional bump type (build / patch / minor / major).
disable-model-invocation: true
---

# Release ConnectStats to the App Store

Archive the **ConnectStats** iOS app (scheme `ConnectStats`, bundle id
`net.ro-z.connectstats`) and stage it on App Store Connect. Ported from
flyfun-weather's `/release-ios`; the ConnectStats-specific traps are called out
inline.

Helper scripts (all in `scripts/`):

| Script | Does |
|---|---|
| `check_credentials.py` | Blocks a build that would ship sample / placeholder API keys |
| `exercise_muscles.py --check` | Blocks a build that would ship the sample table of exercise muscles, or an old one |
| `bump_version.py` | Reads / sets the version of the ConnectStats target only (`--app fitfileexplorer`: the Mac app, see `/release-mac`) |
| `asc.py` | App Store Connect API, for ConnectStats unless given `--app`: `status`, `latest-build`, `stage` (never submits); `submit` only when the user asks for it |

## Arguments

`/release-ios [build|patch|minor|major]` — default: ask.

- **build** — new build number only, same `MARKETING_VERSION` (a re-upload / TestFlight build)
- **patch** — 9.0 → 9.0.1, 9.0.1 → 9.0.2
- **minor** — 9.0 → 9.1, 9.0.1 → 9.1
- **major** — 9.0 → 10.0

ConnectStats has used both `X.Y` and `X.Y.Z` (tags `8.0.1`, `9.0`). Patch adds or
increments the third component; minor increments the second and drops the third.

If not specified, ask:
> Current version: X.Y (build N). Bump type? [build / patch / minor / major]

**`rehearsal`** (or "dry run"): run Steps 1, 2, 4 and 5 for real, but skip the
bump commit and archive to `$CLAUDE_JOB_DIR/tmp/ConnectStats-rehearsal.xcarchive`
instead of `~/Library/Developer/Xcode/Archives/`, so it never shows in
Organizer. Draft the Step 6 notes without saving them. Nothing is committed,
tagged, pushed or uploaded; run `asc.py` read-only (`status`, `latest-build`)
if it is set up. Use it a few days before a release to surface problems early.

## Where to run it

Prefer the **main checkout** (`~/Developer/public/connectstats`) on `main`.
`ConnectStats/credentials.json` and `.env` are gitignored. Without
`credentials.json` the build phase "Check Credentials" silently copies
`credentials.sample.json` in and the binary ships `***` keys. `.worktreeinclude`
makes Claude Code copy both into the worktrees it creates. For a manual
`git worktree add`, copy them yourself. Check 2a catches a missing or sample
file either way.

## Step 1 — Read current version

```bash
python3 scripts/bump_version.py
```

Show: "Current version: X.Y (build N)". Step 3 checks the build number against
App Store Connect.

## Step 2 — Pre-flight checks

Report all of these as a checklist before going on. **Stop** on any marked blocking.

### 2-0 — Sync with origin and pin the commit (blocking)

```bash
git fetch -q origin
git status -sb | head -1          # must not say [behind N]
git rev-parse HEAD origin/main  # should match
git rev-parse HEAD | tee "$CLAUDE_JOB_DIR/tmp/pinned_sha"
```

Shell variables don't survive from one command to the next, so the commits are kept in
files and later steps read them back.

- **Behind** `origin/main`: stop; offer `git pull --ff-only`.
- **Ahead**: unpushed commits will ship. Say so and ask whether to push first.
- Not on `main`: warn, ask whether this is intended.

Tell the user not to pull or switch branches in this checkout until Step 7.

### 2a — Credentials (blocking)

```bash
python3 -I scripts/check_credentials.py
```

`FAIL` blocks (missing file, identical to the sample, a value still `***`, empty
values). `WARN` lists keys present in the sample but not in the real file —
decide per key whether the app has a fallback. Known OK: `garmin*.oauth2_client_id`
(the server's status check supplies `garmin_client_id` first) and
`garmin*.oauth2_authenticate_url` (defaults to Garmin's URL in
`GCGarminOAuth2Login.swift`). Anything else new: read the code that uses it.

### 2a bis — Table of exercise muscles (blocking)

```bash
python3 scripts/exercise_muscles.py && python3 -I scripts/exercise_muscles.py --check
```

The build writes this gitignored file from a table kept outside this repo, whose path is
`EXERCISE_MUSCLES_EXPORT` in `.env`. Any `error:` blocks: without the setting the app
would ship the short sample table. Pull that checkout first, so the table is the latest.

### 2b — Production server default (blocking)

The server is chosen at runtime, not by `#if DEBUG`. The fallback for users who
never changed it must be production:

```bash
grep -n 'CONFIG_CONNECTSTATS_CONFIG defaultValue' ConnectStats/src/GCAppGlobal.m
```

Must read `defaultValue:gcWebConnectStatsConfigProductionConnectStatsApp`. Also:

- `GCConnectStatsStatus.m`: the active `statusURL` must be
  `https://connectstats.app/prod/api/status/app`. A `localhost.ro-z.me` line may
  exist only commented out:
  `grep -n 'statusURL = ' ConnectStats/src/GCConnectStatsStatus.m`.
- `GCWebUrl.m`: in `GCWebUseSimulator`, the `https://localhost` default must stay
  inside `#if TARGET_IPHONE_SIMULATOR`, with `connectstats.app` in the `#else`.
- `GCWebUseSimulator(true, …)` is switched on in a release build, deliberately.
  It is the **App Review demo login** in `GCWebConnect+Requests.m`
  (`isGarminSimulatorAccount`: a username starting `simulator`/`testaccount`
  with one of the hard-coded tester passwords). What must hold: the calls stay
  behind `isGarminSimulatorAccount`, and `+[GCAppGlobal simulatorUrl]` returns
  `nil`, so a device falls back to `https://connectstats.app`:
  ```bash
  grep -rn 'GCWebUseSimulator(true' ConnectStats/src
  grep -n -A2 '+(NSString\*)simulatorUrl' ConnectStats/src/GCAppGlobal.m   # must be: return nil;
  ```
  A localhost URL in `simulatorUrl` would send App Review to your Mac. Block.

### 2c — Info.plist and privacy manifest

`ConnectStats/ConnectStats-Info.plist` must have (blocking):
`ITSAppUsesNonExemptEncryption = false`, and a usage string for each permission
the app asks for — `NSLocationWhenInUseUsageDescription`,
`NSHealthShareUsageDescription`, `NSHealthUpdateUsageDescription`,
`NSPhotoLibraryUsageDescription`. Without the encryption key, every build
stops at "Missing Compliance" in App Store Connect and `asc.py` cannot attach it.

```bash
plutil -p ConnectStats/ConnectStats-Info.plist | grep -E 'ITSApp|Usage'
find ConnectStats -name PrivacyInfo.xcprivacy
```

`ConnectStats/PrivacyInfo.xcprivacy` must exist and be in the ConnectStats
target's Resources (blocking):

```bash
plutil -lint ConnectStats/PrivacyInfo.xcprivacy
grep -c 'PrivacyInfo.xcprivacy in Resources' ConnectStats.xcodeproj/project.pbxproj   # expect 2 (build file + phase)
```

Then check it is still true (warn, and propose an edit):

- **New required-reason APIs** since the last tag — UserDefaults, file
  timestamps (`modificationDate`, `creationDate`, `NSFileModificationDate`),
  boot time (`systemUptime`, `mach_absolute_time`), disk space
  (`volumeAvailableCapacity`, `NSFileSystemFreeSize`), `activeInputModes`:
  `git diff {last_tag}..HEAD -- ConnectStats/src | grep -E '^\+.*(UserDefaults|modificationDate|creationDate|systemUptime|mach_absolute_time|volumeAvailableCapacity|NSFileSystemFreeSize|activeInputModes)'`.
  Each category must be in the manifest with a reason code.
- **New data leaving the device** (new server endpoint payloads, new SDK):
  add it to the manifest's `NSPrivacyCollectedDataTypes`.
- **The public policy** (https://connectstats.app/privacy, `privacy/PRIVACY.md` in `connectstats_server`) still
  describes what this version sends, and to whom. A change must be live there before submitting.
- **New SPM package**: does it ship its own `PrivacyInfo.xcprivacy`? If not,
  its API use is the app's to declare.

**The App Store Connect App Privacy label must cover the manifest plus every
SDK's manifest**. Google Maps, which added Usage Data, Device ID,
Crash/Performance Data and Other Data, is gone since #197: once a version without it is
live, ask the user whether to take off what only it needed (generate Xcode's privacy
report first). Label as of 2026-12-25: Usage Data, Location (precise),
Health & Fitness (Fitness, and Health: Garmin health data on our server when the
user turns it on. HealthKit data never leaves the device),
Diagnostics, Identifiers (User ID, Device ID), Contact Info (Email — optional
bug-report contact), Other Data. If the manifest changed, remind the user to
update the label in App Store Connect → App Privacy before submitting.

### 2d — Package pinning and local overrides (blocking)

```bash
grep -n '/Users/\|XCLocalSwiftPackageReference' ConnectStats.xcodeproj/project.pbxproj || echo "no local package overrides"
git ls-files --error-unmatch ConnectStats.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
test -e Podfile && echo "Podfile present — CocoaPods is back, stop"
```

This is the only `Package.resolved`. There was a second one, in a `ConnectStats.xcworkspace`
that only wrapped the project; it went out of date and broke the Xcode Cloud builds, so the
workspace was removed (2026-12-30). Everything builds with `-project`: don't add it back.

Local package paths (a sibling `rzutils` checkout, say) must be reverted to the
remote SPM reference. `Package.resolved` must be committed so the archive (and
Xcode Cloud) uses the package versions that were tested; if it is untracked or
modified, stop and commit it. Why: until 2026-11 it was untracked, the main
checkout stayed on ZIPFoundation 0.9.20, and any fresh checkout resolved 0.9.21 —
which removed the failable `Archive(...)` init and broke the build.

### 2e — Uncommitted changes (blocking unless explained)

`git status --porcelain` must be empty (untracked tooling dirs like `.agents/`
are fine). Uncommitted source changes would be built into the archive without
being in any commit.

### 2f — Debug leftovers (warn only)

New `print(` / `NSLog(` and `TODO`/`FIXME` since the last tag:
```bash
git diff {last_tag}..HEAD -- ConnectStats/src | grep -E '^\+.*(print\(|NSLog\(|TODO|FIXME)' | head -20
```

### 2g — Unit tests (blocking)

The `ConnectStats` scheme's test action runs `ConnectStatsXCTests` (the UI tests are
a separate scheme, 2g-bis): 345 tests, ~1 min on the MacBook with warm DerivedData
(2026-12-19); a cold build takes several minutes, so run it with
`run_in_background: true`:

```bash
R="$CLAUDE_JOB_DIR/tmp/release-tests.xcresult"; rm -rf "$R"
xcodebuild test -project ConnectStats.xcodeproj -scheme ConnectStats \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -resultBundlePath "$R" \
  > "$CLAUDE_JOB_DIR/tmp/release-tests.log" 2>&1; echo rc=$?
grep -E 'error:|failed \(' "$CLAUDE_JOB_DIR/tmp/release-tests.log" | tail -25
xcrun xcresulttool get test-results summary --path "$R"
```

Read `totalTestCount` / `failedTests` from the summary rather than trusting
`** TEST SUCCEEDED **`: a run that executes zero tests also "succeeds". Expect
at least 345. Run the tests **signed**, without `CODE_SIGNING_ALLOWED=NO`: the
profile tests use the keychain and fail with `OSStatus -34018` in an unsigned
build.

(Pick another device from `xcrun simctl list devices available` if that name is
gone; use a job/scratch dir if `$CLAUDE_JOB_DIR` is unset.) On failure, stop and
show the failing tests. Retry once on a simulator-boot flake before calling it real.

**Finish this run before building the UI test scheme.** Both schemes build the same
`ConnectStats.app`, and building `ConnectStatsUITests` removes the unit test bundle from
it. Building both first and then running the unit tests with `test-without-building` fails
with "Failed to create a bundle instance … ConnectStatsXCTests.xctest" (one "test", one
failure, 2026-12-19). That error is the build order, not the code: run the command above again.

### 2g-bis — UI smoke tests (blocking)

The `ConnectStatsUITests` scheme runs the modern UI journeys on the invented showcase
fixture (`designs/ui-testing.md`): list, detail, map, track graph, laps, stats, calendar
and settings. Run it on one iPhone and the iPad (the iPad has the list beside the activity, and a portrait journey of its own).
Start it once 2g has finished: one build, then both simulators at the same time (about
2.5 min, `run_in_background: true`):

```bash
LOG="$CLAUDE_JOB_DIR/tmp/release-ui-build.log"
ui() {  # device, name for its files
  R="$CLAUDE_JOB_DIR/tmp/release-ui-$2.xcresult"; rm -rf "$R"
  xcodebuild test-without-building -project ConnectStats.xcodeproj -scheme ConnectStatsUITests \
    -destination "platform=iOS Simulator,name=$1" -resultBundlePath "$R" \
    > "$R.log" 2>&1; echo "$1 rc=$?"
  xcrun xcresulttool get test-results summary --path "$R"
}
S="$CLAUDE_JOB_DIR/tmp/release-ui"
if xcodebuild build-for-testing -project ConnectStats.xcodeproj -scheme ConnectStatsUITests \
    -destination 'platform=iOS Simulator,name=iPhone 17' > "$LOG" 2>&1; then
  (ui 'iPhone 17' iphone) > "$S-iphone.txt" 2>&1 &
  (ui 'iPad Pro 13-inch (M5)' ipad) > "$S-ipad.txt" 2>&1 &
  wait; cat "$S-iphone.txt" "$S-ipad.txt"
else
  echo "UI test build failed"; grep 'error:' "$LOG" | sort -u | head -20
fi
```

Expect 8 tests on each: 7 passed, 1 skipped. The block's own exit code says nothing about
the tests (`wait` drops it): both `rc=` lines must be 0.

The store journey (`ScreenshotUITests`) is skipped here; it runs only from
`scripts/ios_screenshots.py`. On failure, read the failing step's message and the
screenshot in the result bundle before blaming a slow simulator.

### 2h — App Store Connect state (if `asc.py` is set up)

```bash
source venv/bin/activate && python3 scripts/asc.py status
```

Warn now if a version is already `WAITING_FOR_REVIEW` / `IN_REVIEW`: Step 8
will refuse to touch it, and cancelling a submission is the user's call. Better
to know before spending ten minutes on an archive.

## Step 3 — Pick the build number and bump

Compute the marketing version from the bump type first. Build numbers only have
to be unique **within a marketing version**, and ConnectStats restarts them for
each version (9.0 shipped as build 1; 8.0.2 as 1–3). Ask App Store Connect for
the next free one for the new version:

```bash
source venv/bin/activate && python3 scripts/asc.py latest-build --version {X.Y}
```

- **New marketing version** (patch/minor/major): normally `NEXT_BUILD=1`.
- **Build-only bump**: the version's highest uploaded build + 1. If the project's
  build is already higher (archived but never uploaded), use project + 1.

If `asc.py` is unavailable (no venv or no `.env`, see "One-time setup"): use 1
for a new version; for a build-only bump ask the user for the last build of that
version shown in App Store Connect → TestFlight. A duplicate is rejected at
upload, so the fix is to re-run with a higher number.

Then:

```bash
PINNED_SHA=$(cat "$CLAUDE_JOB_DIR/tmp/pinned_sha")
[ "$(git rev-parse HEAD)" = "$PINNED_SHA" ] || echo "HEAD MOVED since pre-flight — stop"
python3 scripts/bump_version.py --build {NEXT_BUILD} [--marketing {X.Y}]
git add ConnectStats.xcodeproj/project.pbxproj
git commit -m "Bump version to {X.Y} (build {N}) for App Store release"
```

If the notes (Step 6) are already approved, commit them now, after the bump and before
archiving. Then pin what is being archived:

```bash
git rev-parse HEAD | tee "$CLAUDE_JOB_DIR/tmp/release_sha"
git log --oneline "$(cat "$CLAUDE_JOB_DIR/tmp/pinned_sha")..HEAD"   # only the bump, and the notes if approved
```

Commit **before** archiving so the archive corresponds to a real commit. If HEAD
moved, stop, show the commits since the pinned one, and re-run the pre-flight.

**Xcode Cloud:** an Xcode Cloud setup exists (`xcshareddata/xcodecloud/`), but
up to 9.0 every App Store build was archived locally with the project's own
build number (9.0 build 1, uploaded 2026-02-21). If an Xcode Cloud workflow ever
starts uploading builds, its counter won't see local uploads, so set its "next
build number" above `{N}`.

## Step 4 — Clean and archive

Don't run this while a test run is still building: both use the same
DerivedData and fight over its build database.

```bash
LOG="$CLAUDE_JOB_DIR/tmp/archive.log"
xcodebuild clean -project ConnectStats.xcodeproj -scheme ConnectStats -configuration Release > /dev/null

ARCHIVE_PATH=~/Library/Developer/Xcode/Archives/$(date +%Y-%m-%d)/"ConnectStats $(date +%d-%m-%Y,\ %H.%M).xcarchive"
xcodebuild archive \
  -project ConnectStats.xcodeproj \
  -scheme ConnectStats \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE_PATH" \
  -allowProvisioningUpdates \
  > "$LOG" 2>&1; echo rc=$?
tail -3 "$LOG"; grep -E 'error:' "$LOG" | sort -u | head -20
echo "$ARCHIVE_PATH" | tee "$CLAUDE_JOB_DIR/tmp/archive_path"
```

Keep the full log in a file: `| tail -20` loses the first error when a build
fails. Signing is automatic (team `M7QSSF3624`); `-allowProvisioningUpdates`
lets Xcode fetch profiles on a new Mac. The path under `Archives/` makes it show
up in Organizer. With a warm compilation cache this takes under a minute even
after `clean` (37 s, 2026-11-21); a cold one takes several. Timeout 600000 ms,
run in the background.

## Step 5 — Verify the archive

```bash
ARCHIVE_PATH=$(cat "$CLAUDE_JOB_DIR/tmp/archive_path")
/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleShortVersionString" "$ARCHIVE_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleVersion" "$ARCHIVE_PATH/Info.plist"
/usr/libexec/PlistBuddy -c "Print :ApplicationProperties:CFBundleIdentifier" "$ARCHIVE_PATH/Info.plist"
git status --porcelain -- ConnectStats ConnectStats.xcodeproj
[ "$(git rev-parse HEAD)" = "$(cat "$CLAUDE_JOB_DIR/tmp/release_sha")" ] && echo "HEAD is the archived commit"
git log --oneline "$(cat "$CLAUDE_JOB_DIR/tmp/pinned_sha")..HEAD"   # only the bump, and the notes if committed first
```

Version, build and `net.ro-z.connectstats` must match Step 3; the tree must be
clean, and HEAD the commit pinned in Step 3 with nothing but the bump and notes on top of
the tested commit. Otherwise delete the archive and
start over from the pre-flight — the binary may mix sources from two commits.

Then check what actually went into the app (blocking):

```bash
ARCHIVE_PATH=$(cat "$CLAUDE_JOB_DIR/tmp/archive_path")
APP="$ARCHIVE_PATH/Products/Applications/ConnectStats.app"
cmp -s "$APP/credentials.json" ConnectStats/credentials.json && echo "credentials: real" || echo "credentials: NOT the real file — stop"
ls "$APP/PrivacyInfo.xcprivacy" && ls "$ARCHIVE_PATH/dSYMs/ConnectStats.app.dSYM" > /dev/null && echo "privacy manifest + dSYM present"
codesign -dv "$APP" 2>&1 | grep -E 'Identifier=|TeamIdentifier'
```

The credentials comparison is the real proof for 2a: it checks the file the
binary will ship, not just the one in the checkout. The signing identity in the
archive is **Apple Development**, which is expected. The upload in Step 8
re-signs it for distribution with the App Store Connect key.

## Step 6 — Release notes

Draft these while the Step 2 tests run, so the approval doesn't hold up the release. Ask
about the French version and the screenshots (Step 7b) in the same message. Don't commit
anything until the tests are done and the bump is committed.

Find the previous version tag. Tags are the plain marketing version (`9.0`,
`8.0.1`, `7.3` — no prefix):

```bash
git tag -l '[0-9]*' --sort=-version:refname | head -5
git log {previous_tag}..HEAD --oneline --no-merges
```

For a build-only bump the previous tag is the one *before* the current marketing
version, so the notes cover the whole version.

Write user-facing "What's New": 4–8 plain-language bullets grouped by theme
(Garmin, Strava, sync, stats/graphs, fixes); leave out refactors, CI, docs and
dependency moves unless users notice them (e.g. "removed analytics SDK" is worth
a line for privacy). Show the notes and **wait for approval**, then save them
verbatim to `release-notes/ios-{X.Y}.txt` (plain text, `- ` bullets) and commit:
`Release notes for iOS {X.Y}`.

**The App Store listing also has a French (`fr-FR`) localization.** Every
locale without its own file gets the main English text (10.0 shipped that way).
Ask alongside the approval:

> The French store page will show these English notes. Want a French version?

If yes, draft the translation, get it approved too, and save it as
`release-notes/ios-{X.Y}.fr-FR.txt`, committed with the English file. `asc.py`
picks up any `ios-{X.Y}.<locale>.txt` next to the main file by itself, and its
output names every locale that still got the English text. Do this before Step
8: once the user has pressed Submit, What's New can't be edited without
cancelling the submission.

## Step 7 — Tag (ask before pushing)

Confirm HEAD is still bump commit + notes commit (`git log --oneline -3`).

- New marketing version: `git tag {X.Y}`
- Build-only bump (tag exists): `git tag -f {X.Y}` — moves it to the build actually shipped

Ask before `git push origin main` and `git push origin {X.Y}` (add `--force`
for a moved tag). Pushing the bump commit may trigger Xcode Cloud if a workflow
is set to start on `main`.

## Step 7b — App Store screenshots (opt-in)

Ask: "Update the App Store screenshots? (recapture ~10 min, then uploaded with the
staging)". The screenshots are of the modern UI only. On yes:

```bash
python3 scripts/ios_screenshots.py --if-changed --wait
```

It captures iPhone 6.3", iPhone 6.9" and iPad 13" (landscape) from the showcase fixture into
`build/appstore-screenshots/<device>/light/NN-screen.png`, or skips when nothing on
screen changed since the last capture (`manifest.json`). Show the user two or three of
the PNGs (Read them) before staging. A run missing a screen fails: fix the journey, don't
upload a short set. Then add `--screenshots build/appstore-screenshots` to Step 8.

## Step 8 — Stage on App Store Connect

Skip to the manual route in Step 9 if `asc.py` isn't set up.

```bash
source venv/bin/activate
python3 scripts/asc.py status
python3 scripts/asc.py stage \
  --version {X.Y} --build {N} \
  --archive "$(cat "$CLAUDE_JOB_DIR/tmp/archive_path")" \
  --notes-file release-notes/ios-{X.Y}.txt
  # + --screenshots build/appstore-screenshots   if Step 7b said yes
```

With `--screenshots`, sets that already match are left alone, and the screenshots are
checked before anything changes, so a bad capture can't block the build upload.

Offer `--dry-run` first. For a brand-new version (the usual case) the dry run
can't create the version, so it skips What's New / review notes and just prints
the text it would write. That's expected, not a failure. Behaviour (all normal):

- **No submit.** `stage` and this skill never submit for review. The user presses Submit
  for Review in the web UI, or asks for it in their own words for that version; only then
  run `asc.py submit --version {X.Y} --build {N}` (`--dry-run` first). It refuses unless
  the version, the attached build and What's New all match. Approving the notes, the
  staging or a push is not asking to submit. Don't offer to run it automatically.
- **Re-runnable.** Reuses / renames the editable version, overwrites What's New.
- **Auto-release on approval** (`AFTER_APPROVAL`); pass `--release-type MANUAL` only if asked.
- **Processing wait** 5–30 min after upload; if it times out run
  `python3 scripts/asc.py wait-build --version X.Y --build N` — do not re-upload.
- **Refuses** a version already `WAITING_FOR_REVIEW` / `IN_REVIEW`; cancelling is the user's call.

Leave App Review notes alone unless the user asks (`--review-notes "…"`): the
reviewer demo-account text is maintained in App Store Connect. That demo account
is the simulator login checked in 2b. If the reviewer can't sign in, check that
the notes still give a username starting `simulator`/`testaccount` and a password
that `isGarminSimulatorAccount` accepts.

## Step 9 — Report

- Pre-flight checklist (with any WARNs the user accepted)
- Test result (count, duration), unit and UI
- Screenshots: recaptured / unchanged / not asked, and uploaded or not
- Archive path, version, build
- Tag created / moved, and whether commits and tag were pushed
- The approved release notes
- If staged: final `asc.py status`; remind them to press **Submit for Review**,
  or to ask for `asc.py submit`
- If not staged: Xcode → Window → Organizer → Distribute App → App Store Connect,
  then paste the notes in by hand
- Next step for the privacy label if the manifest changed

## One-time setup (asc.py)

Only needed for Steps 3 and 8. Per the owner's rule, **ask before creating a venv**.

```bash
python3 -m venv venv && source venv/bin/activate && pip install -r scripts/requirements.txt
cp scripts/env.sample .env   # then fill in ASC_KEY_ID / ASC_ISSUER_ID
```

The App Store Connect API key is team-wide; the values in flyfun-weather's `.env`
work here unchanged, and the `.p8` is read from
`~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8`. The key needs the App
Manager role. `.env`, `venv/` and `*.p8` are gitignored.
