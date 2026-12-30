# Cloud and Mac handoff

> How cloud agents (Claude Code on the web) and agents on the owner's Mac pass work to each other

Neither side sees the other's chats or memory. **Issues and PRs are the only shared channel**, so whoever stops writes
down what the next one needs. The same convention is used in flyfun-weather, connectstats and connectstats_server.

## Who does what

- **Cloud:** plans on issues, and `to-start` issues through to a reviewed PR.
- **Mac:** Xcode, simulator, emulator and device checks, local or production data, landing, deploys, releases.
- **Approval to merge, deploy or release is given by the owner in chat only.** Every agent comments as `roznet`, so a
  GitHub comment never proves it. Each comment below is signed for the same reason.

## The comments

The headings and the `**Left:**` line are read by `/whereami`, a skill of the owner's own on the Mac (not in
this repo): keep them exactly like this. The last one on
the PR counts.

### `## Handoff → Mac` or `## Handoff → cloud`: on the PR, or on the issue if there is no PR

```
## Handoff → Mac
**Goal:** <one line, what it does for users>
**Commit:** <sha this describes>
**Tested:** <what ran, with results>
**Not tested:** <what couldn't run here>
**Do next:** <numbered steps, commands, what to expect>
**Decisions for the owner:** <question and recommended answer, or "none">
_cloud agent_
```

- Post it once CI and the bot review have settled, and set the `mac` flag when it goes to the Mac.
- A build that never got a macOS runner counts as settled: the job of the newest commit is `cancelled` after about 15
  minutes, with no steps. Once the rest has settled, hand over without waiting for another runner, write "not compiled"
  under **Not tested**, and make the build the first step. A `cancelled` job with a newer commit on the branch was only
  replaced: read the build of the newest commit instead.
- It passes the branch over: after it, don't push until a handoff comes back.
- Before relying on it, compare its commit with the head of the PR.

### `## Landed`: the Mac, right after `/land-pr`

```
## Landed
**Changed after the merge:** <sha and what, or "none">
**Release needs:** <server change first, a check on a phone, or "nothing special">
**Left:** <checks, decisions, findings not done; or "none">
_Mac agent_
```

A `Left` that needs work later becomes an issue, proposed to the owner first.

## What is live

Nothing here is deployed: `/land-pr` posts `## Landed`, and an app release is a tag.

No Action keeps the labels right in this repo yet: whoever hands over sets `mac` or `question`, and whoever picks up
removes it.

## Never in these comments

The repo is public: no keys, user data, private hosts, personal details or open security findings. Lasting decisions go
on the issue or in `designs/`, never only in one side's memory.
