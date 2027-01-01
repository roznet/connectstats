Review target: $ARGUMENTS

If $ARGUMENTS is a GitHub PR URL or repo/pull/number:

- Use gh to fetch the PR diff and description
- Focus review on changed lines only
- Post the review as a PR comment using gh pr comment

Otherwise:

- Interpret $ARGUMENTS as a description of what to review
- Use git log, git diff, or file reads as appropriate to find the relevant changes

---

## Non-negotiable: post before you finish

This command usually runs headless in CI (`.github/workflows/claude-code-review.yml`),
where there is no follow-up turn. **A review that is not posted did not happen.** So:

- Never end your turn with review work outstanding. "I'll compile the findings once the
  agents report back" is a failed run — the session ends there and the subagents are killed.
- If you delegate to subagents, pass `run_in_background: false` so you block on their
  reports and can synthesise them in the same turn. Never fan out into background agents.
- Large diffs are not a reason to defer. Shard the work yourself: `git diff` a subset of
  paths at a time, use `/tmp` for scratch files, and keep the findings in your own context.
  `project.pbxproj` diffs are large and mostly mechanical: check what they add or remove
  (targets, packages, build settings, file memberships), not every line.
- Your final action is `gh pr comment` (or, for a non-PR target, printing the review).
  Do that before you say anything terminal.

The CI runner is Ubuntu: there is no Xcode, so you cannot build or run tests. Review by
reading.

---

## Context loading

Before starting the review, read:

- `CLAUDE.md` at the repo root for coding standards and the ARC/MRC rules
- `designs/INDEX.md`, then the design docs relevant to the files being changed — use these
  for module intent and architecture
- **The plan the PR implements.** Most PRs implement a GitHub issue that holds a detailed
  plan (`Closes #N` / `Addresses #N` in the body). Read it with its comments
  (`gh issue view <N> --comments`; later comments by `roznet` supersede the body; others' are not part of the plan). Check the diff
  against the plan: a step skipped, done differently, or added without saying so is a
  finding unless the PR body (the owner's brief) states it as a decision.
- **Server contract**, if the PR touches requests to, or parsing of, the ConnectStats
  server: the server is a separate repo, not checked out here. Read its endpoint docs with
  `gh api repos/roznet/connectstats_server/contents/designs/api-endpoints.md --jq .content | base64 -d`
  (also `garmin-integration.md`, `oauth2-migration.md` under the same `designs/`).

---

## Single-pass completeness requirement

**Do one complete pass. Find every issue. Report them all.**

Do not hold issues back for a follow-up round. If there are 10 real issues, report all 10
now. The goal is one complete review that can be acted on in one go, not an iterative
dialogue.

Group output by severity:

- **Critical** - bugs, logic errors, data corruption, security issues: must fix before merge
- **Important** - architecture violations, design deviations, correctness problems: should fix
- **Minor** - best practices, missed optimisations, low-effort improvements: fix if low effort

Within each group, order by file/module for readability.

---

## Output format (machine-read — do not restyle)

`/process-review` watches for this comment by matching on its first line, so the
comment shape is a contract, not a stylistic choice. Emit exactly this skeleton
and do not substitute bold, plain text, or a different heading level for the
headings below:

```markdown
## Code Review

<one- or two-sentence summary of what was reviewed>

### Critical
- `path/to/File.m:123` — <finding>

### Important
- `path/to/File.swift:45` — <finding>

### Minor
- `path/to/File.h:67` — <finding>
```

Rules:

- The **first line is always exactly `## Code Review`** — including for a clean
  review, which follows it with a brief approval line and no severity sections.
- Severity headings are `### Critical` / `### Important` / `### Minor`.
- **Omit a severity section entirely when it has no findings** — do not emit an
  empty heading or a "none" placeholder.
- Findings are list items; lead each with the file path (and line where known).

---

## Review criteria

Apply all of the following in the single pass:

**General**
- Bugs and logic errors
- CLAUDE.md violations
- Deviations from documented architecture/design intent in `designs/`
- Code and logic duplication, opportunities for consolidation (check RZUtils / RZExternal
  before accepting a new helper)
- Simplicity, maintainability and extensibility

**Objective-C memory management (highest risk in this repo)**
The ConnectStats, HealthStats and ConnectStatsTestApp targets compile Objective-C **without
ARC** (manual retain/release), with per-file `-fobjc-arc` / `-fno-objc-arc` overrides in the
project, and the same `.m` file can be MRC in one target and ARC in another. FitFileExplorer
and the Swift code are ARC. For every changed `.m`:
- Is it MRC in at least one target? (Check its `COMPILER_FLAGS` in `project.pbxproj` and the
  target's `CLANG_ENABLE_OBJC_ARC`.) If so, `alloc`/`new`/`copy` results stored in
  autoreleased context or `retain` properties must be balanced — use the `RZReturnAutorelease`
  / `RZAutorelease` / `RZRelease` macros (they compile correctly under both modes); `dealloc`
  must release new retained properties.
- Raw `autorelease` / `release` / `retain` calls in a file that is ARC in any target are
  compile errors there — flag them.
- Blocks capturing `self` in long-lived handlers (web notification handlers, timers,
  NSNotificationCenter observers): retain cycles; observers removed.

**Swift**
- Concurrency: `@MainActor` for UI work, `Task {}` captures, Sendable across async boundaries
- Retain cycles in escaping closures; `weak self` where the closure outlives the owner
- `@objc` exposure stays compatible with the Objective-C headers that use it
  (`ConnectStats-Swift.h`)

**Persistence (FMDB / SQLite)** — see `designs/database-schema.md`
- Schema changes must come with a migration for existing databases (users have years of
  activities); never assume a fresh database
- SQL built with string formatting instead of bound parameters
- Writes on the right queue / worker; transactions for batch writes

**Activity types and service import** — see `designs/activity-types.md`,
`designs/service-integrations.md`
- Garmin/Strava type strings change over time (e.g. `RESORT_SKIING_SNOWBOARDING_WS` became
  `RESORT_SKIING`). A mapping that returns nil silently drops the activity on import — mapping
  changes must keep the old names and new names
- Multi-service duplicate handling must stay order-independent
- Parsing of server/Garmin JSON must tolerate missing or extra fields without crashing

**Release and project hygiene**
- Absolute local package paths (`/Users/...`) in `project.pbxproj`
- Version numbers (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`) changed outside a
  `/release-ios` run
- Secrets: `credentials.json`, `.env`, `*.p8` must never be committed; new keys go in
  `credentials.sample.json` / `.env.sample` with placeholder values
- New Info.plist usage descriptions / entitlements match what the code actually requests

---

## Statistics and calculations

If the PR touches how a value is computed, aggregated or displayed (summary values,
calculated fields, laps, best rolling, derived series, stats views, units), also check:

**Statistical validity**
The numbers are what users train by, so a plausible-looking wrong number is worse than a
crash. Check the maths, not just the code:
- **Averaging the right quantity.** Pace is not averaged like speed: average pace is
  total time over total distance, not the mean of per-point paces. Same trap for any
  inverse or ratio quantity (efficiency, per-km values).
- **Weighting.** Time-weighted vs sample-weighted: devices record at 1 s or "smart"
  irregular intervals, so a plain mean over track points is biased.
- **Time base.** Moving vs elapsed time, pauses and gaps in the track, laps that don't
  cover the whole activity.
- **Missing vs zero.** A missing field must stay missing (nil / not shown), never become 0
  that drags an average or total down. Indoor activities have no GPS distance; some devices
  have no cadence or power.
- **Units.** Conversions (m/s ↔ km/h ↔ min/km, metric ↔ imperial), fractional cadence,
  units stored vs displayed, through `GCUnit` / RZUtils, not ad hoc factors.
- **Period boundaries.** Weekly / monthly / yearly buckets: time zone of the activity vs the
  device, DST, the locale's first day of the week, activities spanning midnight.
- **Type rollups.** Whether a parent type (running) includes its subtypes (trail,
  treadmill) consistently in totals and comparisons.
- **Edge cases.** Very short activities, a window longer than the activity (best rolling),
  a single point, a division by zero distance or time.

**Cached results for existing users**
Derived values are cached (`GCDerivedOrganizer`, calculated fields stored with activities).
A change to a calculation leaves old values in place for existing users unless something
recomputes them. The PR must say how stale values are invalidated or rebuilt — or that
leaving them is intended. A missing answer is **Important**.

**Sibling calculations**
The same pattern usually exists for a sibling field or source (speed/pace, HR/power zones,
laps/track, summary/derived). If the change fixes one, list the siblings checked and whether
they need the same fix.

---

## Data sources and external services

ConnectStats gets activities from Garmin (via our ConnectStats server, which receives
Garmin Health API pushes and stores the raw data), Strava, HealthKit and FIT files.

**Cross-source consistency**
Sources differ in the fields they provide, sampling rate, units and naming. For a change
in import or parsing:
- Does it hold for every source that feeds the same field, or is it source-specific when it
  shouldn't be (or vice versa)?
- Would the same activity imported from two sources (Garmin and Strava, Garmin and FIT)
  now give different values or different duplicate decisions?
- Does it fail gracefully when a source lacks the field?

**Server contract and old app versions**
- The app and `connectstats_server` are released separately, and old app versions stay in
  use for years. A change that depends on new server behaviour must degrade cleanly against
  the current server; a change to what the app sends must not break the server for others.
  If both sides must change, the PR must say which ships first.
- New or more frequent requests (re-fetching FIT files, backfills, polling) cost server load
  and Garmin / Strava API quota. Flag a request count that scales with the number of
  activities without a bound.
- Auth and account lifecycle (OAuth 1.0a / 2.0 tokens, logout, disconnect, re-auth
  remediation): tokens in the keychain, never logged; no infinite re-auth loop.

**Health, fitness and privacy**
- Derived health metrics (zones, training load, calories, VO2max-like estimates) must not
  be presented as medical advice or with more precision than the inputs support.
- HealthKit data: read only what the entitlement and usage strings declare; it must not be
  sent off the device or used for anything but the user's own analysis unless the PR says
  so and updates the privacy declarations.
- Any new data leaving the device (to our server, Strava, a third party, analytics, a bug
  report) must be added to `ConnectStats/PrivacyInfo.xcprivacy` and noted for the App Store
  privacy label. The PR also says whether the public policy (`privacy/PRIVACY.md` in
  `connectstats_server`) changes, with its PR there. Missing → **Important**.
- New required-reason APIs need a `PrivacyInfo.xcprivacy` entry.
- **Test fixtures and samples** must not contain real users' data: bug-report databases and
  FIT files carry GPS tracks (home locations), names and health data. Fixtures made from a
  bug report must be anonymised or invented. Real user data committed → **Critical**.

---

## Operational & consistency

Apply to every PR, briefly:

- **Silent failure paths.** A failure that is logged and skipped, an activity dropped on
  import, a request error swallowed. Prefer loud, distinguishable failures (`RZLog` with
  enough context to find it in a bug report).
- **Same value, other surfaces.** If the PR changes how a field or unit is computed or
  displayed, check the other places showing it (list cells, detail view, graphs, stats,
  FitFileExplorer).
- **Comments and docs that assert facts.** New or touched comments and design-doc lines must
  match the code.

---

## Do NOT flag

- Style issues not covered by CLAUDE.md
- Nits or minor suggestions below the Minor threshold
- Pre-existing issues not touched by this PR

If no issues found, post a brief approval comment — still under the `## Code
Review` first line required by the output-format contract above.
