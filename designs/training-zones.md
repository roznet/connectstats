# Training zones (heart rate and power)

Status: proposal, 2026-12-17, checked against code and FIT samples 2026-12-19. Step 1 of the plan
(§6) is implemented (#171, see §2.1); the rest is not. Review of how zones were built before it, what the training literature does, and a plan for zones that follow the athlete's
history, with a modern editor sized for a phone.

## 1. Summary

Zones today are one fixed set per field, applied to every activity ever recorded, and the set
that wins is usually not the one the user thinks. The automatic zones are percentages of a
single raw maximum, which is the wrong anchor for power and fragile for heart rate. The Garmin
and Strava sources no longer receive anything, and a manual edit is ignored unless the user also
changes the preferred source.

Proposal: stop storing zone boundaries as the primary fact. Store **anchors** (max HR, resting
HR, threshold HR, critical power or FTP, threshold pace) as a **dated history**, each value with
its source and the activity that supports it. Zones are a **scheme** (percentages of an anchor)
applied to the anchor in force on the activity's date. Anchors come, in order of trust, from the
user, from the watch (the FIT file records the zones it used), and from estimators run on the
user's history. When an estimator finds a better value, the app **suggests** it; it never moves
the zones silently.

## 2. How zones are built

### 2.1 Since step 1 (#171)

In `GCHealthOrganizer`, shared by the modern and legacy settings:

- **Lookup order:** the chosen source, the source chosen before an edit switched to Manual, then
  manual, auto, garmin, strava. Garmin and Strava rows are last because nothing updates them, but
  stay selectable. They have no date, so they can't be dropped by age.
- **What counts as a choice:** `CONFIG_ZONE_CHOSEN_SOURCE`. The old key
  `CONFIG_ZONE_PREFERRED_SOURCE` can't tell: `configGetString:defaultValue:` saves the default it
  returns, so nearly every user has `garmin` there without having chosen it. `garmin` in the old key
  is therefore ignored (a user who did choose it must choose again); other values are kept. Always
  go through `preferredSourceKey` / `setPreferredSourceKey:`.
- **Saving an edit** (`saveManualZoneCalculator:`) makes Manual the choice and remembers the
  previous one, so fields without a manual copy don't change source.
- **Opening zones to edit** (`editableCopyOfZoneCalculator:`) starts from the field's manual zones if
  there are some, whatever row was tapped. The list puts the source in use first and ticks the zones
  each field really uses.
- **Reset** in the editor (`removeManualZonesForField:`) deletes the field's manual zones; it goes back
  to the source chosen before, else automatic. With no edit left, the preferred source does too.
- **Refresh** (`forceZoneRefresh`) rebuilds on the worker and swaps on the main thread.
- **Auto HR:** same percentages of max HR, but the max is the third-highest activity max of the last
  6 months (second from 5 activities, highest below that), so one glitch doesn't move the zones.
- **Auto power:** Coggan's 7 zones on FTP = 95 % of the best 20 min, from the monthly best rolling
  curves of the last 6 months, else the all-time curve. No 20 min effort: no auto power zones. A
  fallback to max power would be a plausible wrong number. Used for running too, where the same
  bands are only an approximation until schemes exist (§4.2).
- The derived curves must load before the health organizer, at launch and on a profile switch.
- **`zoneIndex` is not a position:** Garmin zones are numbered from 0, automatic ones and their manual
  copies from 1. Use the place in `calculator.zones`. Laps by zone used the number and were one zone
  off with automatic zones. Don't renumber: saved rows are keyed by it.
- Auto zones are not saved, and new activities only count after a relaunch or a refresh.

### 2.2 Before step 1

Code: `GCHealthZone`, `GCHealthZoneCalculator`, `GCHealthOrganizer` (zones section),
`GCGarminHeartRateZoneParser`, `GCGarminRequestHeartRateZones`, modern UI
`UI/Settings/HealthZonesScreen.swift` (`HealthZonesScreen`, `ZoneEditorScreen`).

- A zone calculator is a sorted list of floors for one `GCField` (activity type + field) and one
  source (`auto`, `manual`, `strava`, `garmin`). Stored in `gc_health_zones`, keyed by
  source + field. No date anywhere.
- Lookup `zoneCalculatorForField:` tries, in order: the preferred source
  (`CONFIG_ZONE_PREFERRED_SOURCE`, default `garmin`), then garmin, strava, auto, manual; for
  each, the field's activity type, then `all`. First hit wins.
- Users: time in zone graph (`TrackGraphSource.zones`), lap by zone
  (`GCActivityAutoLapChoices`), track field choices.

#### Automatic zones (`addDefaultZoneCalculatorFromHistoryTo:`)

| Field | How | Problem |
|---|---|---|
| Running / cycling HR | 50, 60, 70, 80, 90, 100 % of the **single highest** max HR of the last 6 months of that sport | One optical HR spike or cadence lock (a 215 bpm glitch) moves every zone. No resting HR, no threshold. |
| Running power | 50 to 100 % of the single highest **max power** | Max power is a sprint spike, often 2x CP. Zones land where nobody trains. |
| Cycling power | 0, 10, 20, 30, 40, 50, 75, 100 % of max power | Same, worse: most riding falls in 2 of 7 zones. |
| Running pace / cycling speed | Fixed offsets around the median of the sport's average speed | Median of everything, not related to threshold. |
| Daily HR, speed, cadence | Hard-coded activity levels | Fine for what it is. |

Auto zones are recomputed in memory at each load and not saved, so they shift silently when a new
spike arrives, and can come out empty if activities are not loaded yet (to check on device).

#### Findings (confirmed in the code, fixed by step 1 except 4)

1. **Manual edits are ignored by default.** The editor saves a `manual` copy, but the lookup
   order puts manual last, after auto, unless the user also picks Manual as preferred source.
   For running and cycling HR and power, auto always exists, so a fresh edit does nothing.
2. **Garmin and Strava sources are dead.** `GCGarminRequestHeartRateZones` is never scheduled
   (imported in `GCWebConnect+Requests.m`, but nothing calls it), and nothing fills `strava` (the Strava
   OAuth scope has no `profile:read_all`, which `/athlete/zones` needs). But rows saved years ago
   with source `garmin` are still in `gc_health_zones`, and `garmin` is the default preferred
   source: **a long-time user's zones are probably frozen at whatever Garmin Connect returned
   when that request last worked.** This is likely the "frozen" feeling.
3. **Refresh zones empties them.** `refreshZones` calls `forceZoneRefresh` (`self.zones = nil`)
   and nothing reloads them until relaunch or profile change, so time in zone disappears.
4. One set for all history: a 2015 run is analysed with today's zones.

## 3. What the literature and the field do

### Anchors, not boundaries

Every common scheme is a set of percentages of one or two physiological anchors:

| Anchor | Field test | Typical schemes |
|---|---|---|
| Max HR | Highest HR seen in a race or all-out effort | Garmin default 5 zones at 50/60/70/80/90 % HRmax |
| Max HR + resting HR | Above, plus morning resting HR | Karvonen, % of HR reserve |
| Threshold HR (LTHR) | Friel: 30 min solo time trial, average HR of the last 20 min | Friel run zones: < 85, 85 to 89, 90 to 94, 95 to 99, 100 to 102, 103 to 106, > 106 % LTHR; bike slightly different |
| FTP (cycling) | 20 min test x 0.95, or 60 min | Coggan: < 55, 55 to 74, 75 to 89, 90 to 104, 105 to 120, > 120 % FTP (plus a sprint zone) |
| Critical power / critical speed | 2 or 3 all-out efforts of about 3 to 12 min, fitted with the CP model | Stryd 5 running zones relative to CP; intervals.icu eFTP (Morton 3-parameter model on best efforts) |
| VT1 / VT2 (aerobic and anaerobic thresholds) | Lab gas exchange or lactate | Seiler 3-zone model (below VT1, between, above VT2), the basis of polarised / 80-20 training |

Points worth keeping from the research:

- **Age formulas are poor for an individual.** In a survey of 4,375 endurance athletes, Tanaka
  (208 - 0.7 x age) underestimated self-reported max HR by about 5 bpm with limits of agreement
  of roughly -18 to +9 bpm. Use a formula only as a fallback, labelled as such.
- **Thresholds beat max for setting zones.** Friel, Coggan and Seiler all anchor the useful
  boundaries on a threshold. Max HR only pins the top, and % of max puts the threshold boundary
  in the wrong place for many people.
- **Critical power can be estimated from field data.** Three all-out efforts of 3, 7 and 12 min
  outdoors gave the same CP as the lab (234 W vs 234 W in 14 trained cyclists). Tools that run
  this continuously on training data: Stryd auto-CP (last 3 months, needs about 12 runs, at
  least one over 50 min, and a spread of 3 to 5 and 10 to 20 min efforts; it also decays CP when
  there are no hard efforts), intervals.icu eFTP (3-parameter CP model on best efforts),
  Golden Cheetah / WKO (power duration models).
- **Garmin watches auto-detect** max HR, LTHR and FTP during hard activities and prompt the user
  to accept. This "detect, then ask" pattern is the model to copy.
- **HRV thresholds (DFA alpha1)** can place VT1 (alpha1 = 0.75) and VT2 (0.5) from one ramp
  session, with good agreement in power (ICC about 0.93) but weaker in HR, and they need clean
  beat-to-beat data (chest strap, low artifacts). Interesting later, not a first step: we would
  need RR intervals from the FIT file, which we do not import today.
- **Thresholds move with training; max HR barely does** (it drifts down with age, about
  0.7 bpm a year). So max HR can be long-lived, threshold values need recent evidence.

Sources:
[Friel, quick guide to setting zones](https://www.trainingpeaks.com/learn/articles/joe-friel-s-quick-guide-to-setting-zones/),
[field vs lab critical power](https://research.aber.ac.uk/en/publications/high-agreement-between-laboratory-and-field-estimates-of-critical/),
[CP protocols and models](https://pubmed.ncbi.nlm.nih.gov/29203319/),
[HRmax formulas vs athletes' field max](https://www.sponet.de/sponet/Record/4097777?lng=en),
[Stryd auto-calculated CP](https://blog.stryd.com/2019/07/09/introducing-auto-calculated-critical-power/),
[Stryd CP decay](https://blog.stryd.com/2019/08/22/auto-calculated-critical-power-depreciation/),
[intervals.icu eFTP](https://forum.intervals.icu/t/how-does-intervals-icu-calculate-eftp/81001),
[Garmin performance measurement detection](https://www8.garmin.com/manuals/webhelp/GUID-2492EDA1-1182-400B-8F43-D8B3211E4F3C/EN-US/GUID-0EDC68E3-D886-48D2-B624-AA634739B421.html),
[DFA alpha1 reliability and validity](https://pmc.ncbi.nlm.nih.gov/articles/PMC10875128/),
[DFA alpha1 anaerobic threshold](https://pmc.ncbi.nlm.nih.gov/articles/PMC8167649/),
[Seiler, intensity distribution](https://pmc.ncbi.nlm.nih.gov/articles/PMC4621419/).

## 4. Proposed model

### 4.1 Anchors with a dated history

```
ZoneAnchor
  sport          running | cycling | all | ...
  kind           maxHR | restingHR | thresholdHR | criticalPower | ftp | thresholdPace
  value, unit
  effectiveFrom  date
  source         manual | device | estimated | formula
  evidence       activity id (and the window: "best 20 min, 3 Dec"), or nil
  confidence     high | medium | low
```

The anchor in force for an activity is the latest one with `effectiveFrom <= activity date`,
taking the most trusted source on ties: manual, then device, then estimated, then formula.

### 4.2 Schemes

A scheme is a named list of percentages of one anchor (or two for HR reserve), with zone names
and colours. Built-ins: Garmin 5 zones % HRmax, Karvonen % HRR, Friel run and bike % LTHR,
Seiler 3 zones, Coggan 7 zones % FTP, a CP-based 5-zone running power scheme. Plus **custom**:
explicit boundaries, for users who want to type their own (that is today's manual zones, and
their migration target).

`zones(field, date) = scheme(field).apply(anchor(field.sport, scheme.kind, date))`.

`GCHealthZoneCalculator` stays as the output type, so the time in zone graph, lap by zone and
track field choices keep working. Add `zoneCalculatorForField:date:`; the old method means
"today". Each activity's analysis passes its own date.

### 4.3 Where anchors come from

1. **Manual.** The user sets a value, optionally from a date ("my LTHR is 168 since 1 Sep").
2. **Device, from the FIT file.** Read the `time_in_zone` message whose `reference_mesg` is the
   activity's `session`: max, resting and threshold HR, FTP, the scheme (`hr_calc_type`,
   `pwr_calc_type`) and the exact boundaries. **Not `zones_target`**: in our samples (2018 to 2023)
   it contradicts `time_in_zone` in the same file, e.g. max HR 172 with threshold 180 where
   `time_in_zone` has 203 and 180. `hr_zone` / `power_zone` messages don't occur in the samples, and
   files before 2018 have no `time_in_zone`. Zero means not set. The scheme is per sport: in the same
   week the watch used % LTHR for running and % max for cycling.
   This is a free, dated history of what the watch believed, activity by activity. Nobody reads it
   today. The app's default `.fast` parse has no `time_in_zone`; it needs `.generic`. The server's
   `fitjson` has it, but `fit_extract` stores only the first session, so past activities need the
   stored files reprocessed (same work as connectstats_server#3).
   Two ways in: the app reads it when it parses a downloaded FIT file, or the server extracts it
   at ingestion and adds optional fields to the activity JSON (backward compatible: old builds
   ignore unknown keys). Server-side is better: it also feeds the MCP track.
3. **Estimated from history.** Run per sport after each sync on new activities:
   - *Max HR:* the highest HR **held for at least 10 to 15 s**, ignoring samples that jump more
     than a plausible rate (cadence lock, strap glitch), over the last 12 months; take the
     2nd or 3rd highest qualifying peak across activities rather than the single max. Confidence
     from how many distinct activities reach within 3 bpm of it.
   - *Threshold HR:* best 20 min average HR from efforts of 30 to 60 min in the last 90 days
     (Friel's test, found in races and hard runs instead of a dedicated test). Only from
     activities where HR rises in step with pace or power, to skip heat and drift days.
   - *Critical power / FTP:* fit the 2-parameter CP model to the mean-maximal power at about
     3, 5, 12 and 20 min over the last 90 days. The monthly best rolling curves
     (`GCDerivedOrganizer`, `gcDerivedTypeBestRolling`) have a point every
     `CONFIG_CRITICAL_CALC_UNIT` seconds, so all four. The standard grid
     (`standardSerieSampleForXUnit:`) used per activity and for the history has 2, 5, 10, 15 and
     20 min only: fit on those, or extend it and rebuild. FTP shown
     as CP-derived, with the classic 0.95 x best 20 min as a cross-check.
   - *Threshold pace (critical speed):* the same model on best rolling speed, for runners
     without power.
   - *Resting HR:* from health data (HealthKit or Garmin daily summaries) when present.
4. **Formula.** Tanaka for max HR if an age is known and nothing else exists. Low confidence.

### 4.4 Suggest, do not move

An estimate only becomes an anchor when the user accepts it, or when the user opts into
"update automatically" for that anchor. When an estimate differs from the anchor in force by
more than about 3 % with at least medium confidence, the app shows a suggestion: "Threshold HR
looks like 171 bpm (now 166), from your 10K on 3 Dec. Update from that date?" Accepting
creates an `estimated` anchor dated at the evidence activity.

Staleness instead of silent decay: when no qualifying effort exists in 90 days, the anchor stays
but is marked "last confirmed 4 months ago". Stryd decays CP automatically; I would not, because
the absence of a hard effort is not proof of lost fitness, and a decayed threshold inflates
time in the upper zones.

### 4.5 Recomputation

Changing an anchor or a scheme changes past statistics (time in zone, lap by zone). That is the
point for dated zones, but `CLAUDE.md` warns that cached values go stale. Today time in zone is
computed on the fly from the calculator (the `gcDerivedTypeTimeInZone` derived type exists but
is not produced), so nothing cached needs invalidating yet. If time in zone gets aggregated per
month later, key the cache by anchor version.

### 4.6 Shared with the server

Per the stats-graphs decision (S4: device computes app stats, server computes for MCP, shared
Linux-buildable Swift package), the anchor model, schemes and estimators go in that shared
package. The server then gives the MCP the same zones the app shows. The anchor history is user
data that should sync both ways eventually; a first version can keep it on device and let the
server estimate on its own from FIT files.

## 5. Screens (iPhone first)

One screen per sport, reached from Settings > Health and zones, with a segmented control
HR | Power | Pace at the top.

**Zones screen**

- *Anchor card* at the top: "Threshold HR 168 bpm", source chip (You / Watch / Estimated /
  Formula), evidence line ("from 10K, 3 Dec"), confidence. Tap to edit the number with a stepper
  and keypad. Most users only ever touch this: every zone moves with it.
- *Suggestion banner* under it when an estimate disagrees, with Accept / Dismiss.
- *Zone stack*: a vertical bar of coloured bands, one per zone, labelled with name and range
  ("Z2 Endurance 143 to 150"). Vertical uses the phone's long axis, so bands stay tall enough to
  grab with a thumb. Beside each band, the share of the last 4 weeks' time spent in it, so the
  user sees the consequence of a change immediately.
- *Scheme row*: "Friel, % of threshold HR" opening a list of schemes, each with a small band
  preview computed from the current anchor.
- *History*: a small Swift Charts line of the anchor over time, points coloured by source; tap a
  point to open its activity, long-press to add a manual value from that date.

**Custom boundaries** (only when the scheme is Custom, or "Customise" on any scheme, which
copies it): the same vertical stack with a drag handle on each boundary. Dragging moves one
boundary only (neighbouring zones share it, so they cannot overlap), with haptic ticks at each
bpm or 5 W, and a faint histogram of the last 4 weeks of samples behind the bar so the user
places boundaries against their own data. Tapping a boundary opens a keypad for the exact
value. This replaces both the legacy multi-slider and the current list of text fields, which
accept invalid input and only complain on save.

**Apply from**: saving asks once "Use from today / from a date / for all activities", which
creates the dated anchor. Default: from today.

Per-sport vs shared: HR zones default to one set for all sports (as Garmin's "default"), with
a "Different for cycling" toggle, on when the watch's own zones differ by sport (§4.3). Power and pace are per sport by nature.

## 6. Plan

Coarse issues, each shippable on its own:

1. **Fix today's zones**: done in #171, see §2.1.
2. **Anchors and schemes model** in the shared Swift package, with golden tests on invented
   fixtures; `zoneCalculatorForField:date:`; migration of existing manual zones to Custom.
3. **Device anchors from FIT** (`time_in_zone`): server extraction and
   optional activity JSON fields, app import. Needs a server PR and an app PR.
4. **Estimators and suggestions** (max HR, threshold HR, CP/FTP, critical speed).
5. **Zones screen and custom editor** (Section 5), replacing `HealthZonesScreen` and
   `ZoneEditorScreen`.
6. Later: HRV (DFA alpha1) thresholds if RR intervals get imported; MCP tools for zones and
   time in zone.

## 7. Open questions

- Z1. Dated zones for past activities: default to "from today" (past keeps old zones) or
  re-zone all history with the newest anchors?
- Z2. Auto-update anchors without asking, as an opt-in, or always suggest?
- Z3. Trust order: should a value from the watch override a manual one entered earlier? (Proposed:
  no, manual wins until the user accepts the newer device value.)
- Z4. Default schemes: % max HR (familiar, what Garmin shows) or % threshold HR (better
  physiology, needs a threshold)? Proposed: % threshold HR when a threshold anchor exists, else
  % max HR.
- Z5. Settled 2026-12-19: fix 1 ships first, and old Garmin zones rank below Auto.
