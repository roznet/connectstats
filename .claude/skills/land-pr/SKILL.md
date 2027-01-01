---
name: land-pr
description: Land a PR the user has judged ready — check CI and every review-bot round, build and test the app locally (CI runs no ConnectStats test), merge with rebase, finish remaining findings directly on main, tidy up, and end with a short landing summary. Runs on the Mac; in the cloud it only lands docs/skills-only PRs. Invoke with the PR number. Never releases.
disable-model-invocation: true
---

# Land PR

The user runs this once they have **decided** the PR lands. It is the last step of the
development cycle (`CLAUDE.md`, "Development cycle"). Everything still open — review
findings, follow-ups, polish — is finished with direct commits on `main` after the merge,
not another PR round. Adapted from flyfun-weather's `land-pr`.

`gh` must run with the sandbox disabled, otherwise it returns empty with exit 0. Run heavy
jobs (xcodebuild) one at a time.

**Cloud gate.** If `CLAUDE_CODE_REMOTE=true`, or there is no `xcodebuild`, nothing in this
repo can be built or tested, so Step 2 and the on-main fixes can't be verified. Land only
a PR that touches nothing but docs, skills, commands or workflows (`designs/`, `*.md`,
`.claude/`, `.agents/`, `.github/`). Otherwise stop before merging, with no push, comment
or relabel, and say in two lines that `/land-pr <n>` on the Mac finishes it.

**Only two things pause before the merge:**
1. App code that **doesn't build or whose tests fail** (Step 2).
2. Something that **can't be fixed after the merge**: a finding that would lose or corrupt
   users' activity databases, a security hole, or a close keyword that would wrongly close
   an outside reporter's issue.

When you pause, don't run `/process-review` yourself: report what you found, offer the
options (fix on the branch, land anyway and fix on main, send it back through
`/process-review`) with your recommendation, and let the user decide.

## Input

`<pr-number>` — required; if missing use the PR for the current branch, else ask and stop.

## Step 1 — Pre-merge checks

1. **State:** open, not draft (if draft, say so and offer `gh pr ready`), not conflicting:
   `gh pr view <n> --json state,isDraft,mergeStateStatus,headRefOid,body,commits,files`
2. **CI on the head commit:** `gh pr checks <n>`. Pending → carry on, and see
   "CI still running" below. A failing build of the PR's own code → pause. No `build` check is normal for a branch
   that isn't `claude/…`, and a `cancelled` one never got a runner: Step 2 is the build then.
3. **Review bot:** read **every** comment by `claude` whose first line contains
   "Code Review", not just the last. No review on the head commit → note it and carry on.
4. **Triage every open finding** into "fix on main", "propose an issue (needs design)" or
   "skip (why)". Pause only for the narrow cases above.
5. **Close keywords:** for each linked issue check the author
   (`gh issue view <N> --json author`). The user's own issues → `Closes #N` is fine. An
   **outside reporter's** issue must only be `Addresses #N` in the PR body and every commit
   body (`git log origin/main..<head> --format=%B | grep -inE "close[sd]?|fixe?s?|resolve[sd]?"`);
   a stray close keyword → pause.
6. **Handoff:** read the last `## Handoff →` comment by `roznet` (`designs/cloud-handoff.md`). Its "Not tested" and
   "Do next" are part of your checks. If its commit isn't the head, read what changed since and
   say so: that alone is no reason to pause. No handoff → carry on. It is never the approval to merge.

### CI still running: don't wait for what a local run proves

Do the checks above first, and start Step 2 without waiting for CI. CI builds the ConnectStats
scheme and compiles its tests, and builds and tests FitFileExplorer, for `claude/…` branches (`main.yml`, about 10 minutes),
so Step 2's build and test runs of those two schemes cover it.
A PR with no app code or project change has nothing for that build to prove: don't wait for it either.

**A local pass counts** when all of these hold:
- **Same code:** it ran on a clean tree with the content of the PR's head commit (`git rev-parse <sha>^{tree}` gives
  the same hash), or on that head rebased on `origin/main`. If `origin/main` has since gained commits
  that touch the code under test, rebase in the throwaway worktree and run it again.
- **Same tests:** it covers everything the pending job runs. The workflow file is the list, not memory.
- **Seen result:** a test count and no failures, from this session, `jobq status`, or the PR's brief or handoff by `roznet`
  that names the commit. A bare exit code or "tests pass" isn't enough.

**Then merge at once, without asking:** the user decided this on 2026-12-30. Whichever passes first counts, the local
run or CI. Never call the pending job green: the summary says "local, CI still running".
Still wait for a job with no local equivalent, and for the review bot (about a minute). A check that has **failed** is never
skipped this way, whatever passed locally: look at why first.
**After the merge** nothing builds right away: CI builds `main` once a night.

## Step 2 — Local app verification (only if the PR touches app code or the project)

CI (`.github/workflows/main.yml`) only **builds** the ConnectStats scheme for the simulator,
without running its tests. It builds and tests FitFileExplorer, but not with the real signing.

1. Check the head out in a throwaway worktree (`git worktree add ../land-<n> <head-sha>`)
   and copy `ConnectStats/credentials.json` into it; never switch the main checkout.
2. Build every scheme the diff can affect (ConnectStats, FitFileExplorer, ConnectStatsTestApp)
   and run the tests of the affected ones on a concrete simulator / `platform=macOS`, signed
   (see CLAUDE.md "Build and test"). Read the counts from the `.xcresult` summary.
3. List the specific screens and states the user should look at in the simulator — only the
   ones this diff could affect.
4. A failing build or test → pause, with the error excerpt and which test.
5. Remove the throwaway worktree when done.

## Step 3 — Merge

`gh pr merge <n> --rebase --delete-branch` (fall back to `--merge` if the rebase doesn't
apply, and say so). Confirm linked issues closed, or deliberately didn't for `Addresses`.

## Step 4 — Finish it on main

- Work from a **clean** checkout of `main` synced to `origin/main`; if the main checkout
  has someone else's uncommitted changes, don't touch it — use a fresh worktree.
- Apply **all** "fix on main" findings. Anything that genuinely needs design is
  **proposed** as an issue (root cause, call sites, acceptance criteria) — never filed
  without the user's approval in this session.
- Build and test what you touched before pushing.
- One commit, `Follow-up to #<pr>: …`, specific paths only, attribution trailer. Push.

## Step 5 — Bookkeeping

- **Memory:** grep the memory dir for the PR/issue numbers; update notes that still call
  this work pending, or delete them if now only history.
- **Design docs:** if the PR or your follow-up changed documented behaviour and `designs/`
  wasn't updated, update the affected doc in the follow-up commit (`/sync-designs <doc>`,
  scoped — never a full sync).
- Remove the PR's local worktree if it's clean and merged; leave a dirty one and say so.

## Step 6 — Landing summary (≤ ~12 lines)

```
## Landed #<pr> — <title>   (closes #N)

**What it does:** <one line, user terms>
**For the user:** <visible change, or "nothing visible">
**Fixed on main after merge:** <sha — what; or "none">
**Verified:** CI <green on sha | still running at the merge | no build: Mac branch or no runner> · local <schemes built, tests N passed | no app change>
**Your simulator check:** <specific screens/states, or "none needed">
**Server:** <needs a connectstats_server change/deploy first — which — or "no server dependency">
**Release:** <worth a /release-ios or /release-mac? one-line What's New wording if user-facing — or "nothing to ship">
**Left open / proposed issues (not filed):** <items, or "none">
```

**Then post it for the cloud side,** which can't see this chat: `gh pr comment <n> --body-file <file>` with the short
`## Landed` format of `designs/cloud-handoff.md`. Public repo: nothing private in it.

Never archive, tag or upload — `/release-ios` is the user's separate step.
