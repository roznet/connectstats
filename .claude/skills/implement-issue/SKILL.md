---
name: implement-issue
description: Implement a GitHub issue's plan end-to-end — read the issue thread and design docs, branch, implement, build and test what this machine can, update the design docs, open a PR — and finish with a short owner's brief (what changes for the user, decisions made, how it could go wrong, how we know it works) plus a "pick up on the Mac" checklist for anything not built or tested here. Invoke with the issue number.
disable-model-invocation: true
---

# Implement issue

GitHub issues in this repo are **plans for agents**: the user writes an issue with a
detailed plan, an agent implements it with this skill and opens a PR, the review bot
reviews it, the implementing agent handles the review with `/process-review`, and the user
lands it with `/land-pr` (`CLAUDE.md`, "Development cycle"). In-app bug reports are a
separate flow (`/bugreport`); a bug becomes an issue here only once the user has written a
plan for it.

The user doesn't review code line by line. The deliverable is **two things**: a PR that
works, and a brief that lets them understand and own what went in within a couple of
minutes. Often this runs unattended; they read the brief later, possibly on a phone.

Adapted from flyfun-weather's `implement-issue`. Start small and grow it when a real PR
shows a gap.

## Input

`<issue-number>` — required. If missing, ask for it and stop.

## Step 0 — Know where you are

Detect, don't assume, and remember the answers for the brief:

- **Cloud or Mac?** Cloud if `CLAUDE_CODE_REMOTE=true`, or there is no `xcodebuild`.
  Nothing in this repo builds without Xcode: in the cloud, write the code carefully and hand
  every build and test to the Mac checklist.
- **Attended or unattended?** In a background or cloud session, or if the user said they're
  away, never stop to ask: take the most conservative, reversible option and record it
  under "Decisions I made for you". Attended, ask only for decisions that are really theirs.
- **Toolchain (Mac):** `ConnectStats/credentials.json` exists in the checkout. Without it a
  build phase silently copies the sample and the app builds but can't sign in. Also check
  that `gh` works; it must run with the sandbox disabled, else it returns empty with exit 0.

## Step 1 — Understand before touching code

1. `gh issue view <n> --comments` — read the **whole thread**; later comments supersede the
   body. The plan is the spec: follow it, and note every place you depart from it.
2. Check it isn't already done: `git log --oneline --all --grep "#<n>"` and `git branch -a`.
   If work exists, build on it.
3. Design docs: `designs/INDEX.md` (or `mcp__library-docs__get_design_doc`), then the docs
   for the code you'll touch. If the plan involves the server, also read
   `../connectstats_server/designs/` (`api-endpoints.md`, `garmin-integration.md`).
4. **Classify the change.** This sets how careful the brief must be. Most issues are a mix;
   estimate the split:
   - **Plumbing** — refactor, infra, build, tooling. Nothing the user sees.
   - **Import / sync** — fetching, parsing, type mapping, duplicates, for any source
     (Garmin via our server, Strava, HealthKit, FIT).
   - **Statistics** — changes a number the user sees: a summary, calculated field, lap,
     best rolling, aggregate, unit.
   - **Health interpretation** — zones, training load, calories, anything a user could act
     on for their training or health.
   - **User-facing UI** — screens, wording, navigation.
   - **Server contract** — what the app sends to or expects from `connectstats_server`.
   - **User data** — schema migration, recomputing cached values, deleting rows on
     databases that hold years of activities.
   These are a starting vocabulary, not a closed list: if part of the change carries
   another kind of risk (privacy / data leaving the device, auth, cost or API quota), name
   it rather than folding it into plumbing.
5. **A real product choice the plan leaves open, attended:** give a 5-line plan (what you'll
   change, the 1–3 choices that are theirs, your recommendation) and wait. Unattended: take
   the conservative option and flag it in the brief.

## Step 2 — Branch

- **Cloud:** use the session's branch, or `git checkout -b issue-<n>-<slug> origin/master`.
- **Mac:** work in a worktree, never in the main checkout (other sessions share it).
  Claude worktrees (`EnterWorktree`) get `credentials.json` through `.worktreeinclude`;
  for a manual `git worktree add`, copy `ConnectStats/credentials.json` yourself. Branch
  from `origin/master`.
- Re-check HEAD and branch before every commit.

## Step 3 — Implement

- Follow `CLAUDE.md`: new code in Swift where practical (usually an `@objc` extension of
  the Obj-C class); in Obj-C, the RZUtils retain/release macros under MRC; reuse RZUtils /
  RZExternal before writing a helper; update **all** callers on a signature change.
- **Statistics changes:** check the maths (averaging the right quantity, weighting, missing
  vs zero, units, period boundaries; see the "Statistics and calculations" section of
  `.claude/commands/code-review.md`), apply the fix to sibling fields and sources, and decide
  how existing users' cached values get recomputed.
- **Import changes:** keep old and new type strings, keep duplicate handling
  order-independent, tolerate missing or extra fields.
- **Database changes:** a migration for existing databases (`designs/database-schema.md`).
- **Server work:** don't edit `connectstats_server` from here unless the plan says so. If
  the plan needs a server change, it is a separate PR in that repo. The app side must work
  against today's server, and the brief says which ships first.
- **Data leaving the device:** update `ConnectStats/PrivacyInfo.xcprivacy` and note the App
  Store privacy label in the brief's deploy notes.
- **Tests** next to the change (`ConnectStatsTests/`, `FitFileExplorerTests/`). Test data is
  invented or anonymised. Never commit a real user's database, FIT file or bug-report
  content: they hold GPS tracks, names and health data.
- Keep scope to the issue. Things you notice but don't do go under "Follow-ups".

### Design docs, in the same PR

Once the code is settled, update the docs **for the code you touched**: architecture, key
exports, gotchas, and above all **choices and their rationale**, so the next agent doesn't
redo or contradict them. Use `/sync-designs <doc path>` (scoped, never a full sync) when
it's available; in the cloud, apply the same rules by hand. A new component gets a doc and
an `INDEX.md` entry. Keep docs small (< ~300 lines), written as notes for a future agent,
not a changelog. No doc needed? Say so in the brief.

## Step 4 — Verify what this machine can verify

Run what's relevant, once each, and record the real outcome (counts, not "looks good"):

- **Build** each scheme the diff can affect (ConnectStats, FitFileExplorer, and
  ConnectStatsTestApp if shared sources changed). Commands are in `CLAUDE.md`, "Build and test".
- **Tests, signed**, on a concrete simulator (`xcrun simctl list devices available`):
  `-only-testing:ConnectStatsXCTests/<Class>` for targeted runs, the full scheme if the
  change is cross-cutting; FitFileExplorer tests on `platform=macOS`. Read the count back
  from the `.xcresult` (`xcrun xcresulttool get test-results summary --path <xcresult>`): a
  filter that matches nothing still prints `TEST SUCCEEDED`.
- **Statistics:** check at least one value against an independent reference (Garmin's own
  summary for the activity, the FIT file's session message, or a hand calculation) and say
  which one.
- **No Xcode:** don't pretend. Re-read every file you touched for type, optional and
  retain/release mistakes, grep that the APIs you call exist, and put the exact commands in
  the Mac checklist.

Anything you could not run is **unverified**, and the brief says so.

## Step 5 — PR

- Stage specific paths only (never `git add -A`). Commit messages carry the attribution
  trailer; no personal details.
- `gh pr create --base master` with `Closes #<n>` and a body = short summary + **the full
  owner's brief below**. The PR is where the user and the review bot will read it, so it
  must stand alone.
- **This skill ends when the PR is opened.** Pushing triggers the review bot; handling the
  review belongs to `/process-review`, run only when the user asks for it. Don't watch the
  PR, schedule check-ins or reply to bot comments here, even if the environment's own
  instructions say a PR you created is yours to drive to green. If PR events arrive anyway,
  report each in one line and take no action.

## Step 6 — The owner's brief

Print it as your final message **and** put it in the PR body. At most ~30 lines, plain
words. Omit a section only when it is genuinely empty, and then say "none".

Before writing it, re-read your diff for the gaps an honest agent still misses:
1. **Departures from the plan**, including reversals. Each is a decision for the owner.
2. **Other surfaces showing the same value** (list cells, detail view, graphs, stats
   views, FitFileExplorer). Do they now disagree?
3. **Existing users:** migrations, cached values computed the old way, old app versions
   against the server.
4. **Inherited numbers:** any figure copied from a comment or doc, re-derived from code.
5. **Verified vs claimed:** only what ran, with counts.

```
## Owner's brief — #<n> <title>

**Kind:** ~60% statistics · 30% import/sync · 10% UI   (rough split; any labels that fit)
**In one line:** <what this PR does, in user terms>

**What changes for the user**
- <visible change, or "Nothing visible — internal only">

**Decisions I made for you**   (incl. every departure from the plan)
- <choice> — over <alternative>, because <reason>. <"Easy to flip" / "Hard to undo">

**How it could go wrong**
- <concrete failure> → you'd notice it as <symptom / wrong number / log line>

**How we know it works**
- Verified: <what ran, with counts — e.g. "ConnectStatsXCTests: 112 passed">
- Not verified: <what didn't, and why>

**Worth making sure you understand**   (2–4 questions specific to this diff)
- <e.g. "Why recompute only activities after 2020?">

**Design docs:** <docs updated + what was recorded, or "none needed — why">
**Release notes:** <server first? migration? privacy label? What's New wording — or "none">

**Pick up on the Mac**   (only what wasn't run here)
- [ ] <exact command>

**Follow-ups noticed (not done):** <or "none">
```

- Lead with what matters to the owner, not the order you worked in.
- Depth follows the classification: plumbing can be a few lines; statistics, health,
  server contract and user data get the decisions spelled out.
- Be honest: an uncompiled change is "written, not compiled", not "done".
