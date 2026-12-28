# Best Efforts

> The best power, heart rate and pace curves: how one activity's are calculated, and how the month, year and all-time ones are kept (#186).

## The calculation is not here

It is the `BestEfforts` library of **FitFileParser** (`designs/best-efforts.md` there), by the definition of **connectstats_server** (`designs/best-efforts.md` there, with the reason for every limit). The three have one version number. Never correct a value in the app: change the definition, on both sides.

What the app adds is in `GCActivity+BestEfforts.swift`:

- **Input**: the records of the cached FIT file (`cachedFitFileNames()`). Without one (Strava, HealthKit, a cleared file), the same columns from the track points. The track points of a FIT activity give nearly the same (within 2% on the samples): a pause that starts between two records isn't in them.
- **Foot pod power** (Stryd) is a developer field that the server's definition doesn't read. The app shows it as the activity's power everywhere, so it gives it to the calculation when the file has no `power`. **The server has no curve for those runs** (matters for #210).
- **`bestEffortSizes`**: about 120 durations and 110 distances: the standard grid, the server's points, and more for a smooth graph. Heart rate has the short ones too, which the server leaves out.
- **A curve is always the beginning of that list**, for every activity. `GCDerivedOrganizer` compares curves index by index and relies on it.
- The point at x = 0 is the value of the first size. The graphs and the derived history start there.
- Only unbroken efforts are shown. The library also gives the ones joined over a pause; nothing uses them yet.
- **No speed curve for cycling**: wind, descents and drafting decide it more than the rider. `canHaveBestEfforts(for:)` says it for the graphs' menus and the stored curves. Pace is for running, walking and hiking.

All the curves of an activity are calculated at once, as reading the file is most of the time.

## Month, year, all time

`GCDerivedOrganizer`: the best of the activities' curves, merged by maximum and saved one file per curve.

- **A new version starts from empty, in new files.** Merging on top would keep old values that are too high. The version is in the file names (`GCAppProfiles`, `derived_v4_<profile>`) and in `kDerivedCurrentVersion`: change both.
- The files of version 3 stay on the phone, unused, so that going back is possible. To delete in a later release.
- **Only the last 12 months are calculated by themselves** (whole months), also when an older track is downloaded. An older month only if it is rebuilt by hand. So "all time" means since then: #210 is to say it.
- Activities whose track isn't on the phone aren't in the curves. Their old values are not kept: they can't be compared with the new ones.
- **It catches up by itself**: `processSome`, at every refresh, does 8 activities, most recent first, saves, and goes on through the worker until all are done. Closed in the middle, the next refresh goes on from there.
- **Nothing of an activity stays in memory once it is done**: an autorelease pool per activity, as the worker goes from one to the next without a break, and `purgeCache`, except for the one on screen. Without them it grew by about 5 MB per activity (`testCatchUpKeepsNoMemoryPerActivity`).
- What gives no curve is recorded as done, and what can't be recorded (an obsolete track) isn't tried twice in a session. Without both, it would never end.
- Automatic power zones are made from these curves (95% of the best 20 min), so they are made again when a catch-up ends. Until then after the update, there are none.

## What changed for the user

30 s and 1 min of power read 7 to 14% too low before, 5 and 20 min 2 to 9% on two sample rides. The old way took one instant every 10 s, averaged one sample too many, and lowered later points to keep the curve falling.

## Tests

`GCTestBestEfforts`: the figures of #186 on two rides, file against track points, the grid, the catch-up. The definition's own cases run in FitFileParser.
