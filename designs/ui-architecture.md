# ConnectStats UI Architecture

> The app shell: what holds the screens on iPhone and iPad, how the system opens one, and how a
> screen gets its data. The screens themselves are in `ui-modern-foundation.md`.

There is one UI. The classic one, its skins and the "Modern UI" switch were deleted in #197.

## The shell

`GCAppSceneDelegate` (Swift) makes the window. Its root is `GCTabBarController` on iPhone and iPad:

| Tab | iPhone | iPad |
|---|---|---|
| Activities | `GCModernActivityListViewController` | `GCActivitiesSplitController`: the list beside the detail |
| Details | `GCModernActivityDetailViewController` | no such tab |
| Stats | `GCModernStatsViewController` | same |
| Calendar | `GCModernCalendarViewController` | same |
| Config | `GCModernSettingsViewController` | same |

- The shell is Obj-C without ARC and only holds and routes; each screen is a UIKit host of SwiftUI content
  under `ConnectStats/src/UI/` (the list is a collection view with SwiftUI cells).
- `loadView` is the only place that looks at the device. In the iPad's split, what shows at which width is
  in `ActivitiesSplitController.swift` (`ui-modern-foundation.md`, "iPad").
- Each screen above has its own `UINavigationController`. Tabs are selected by screen, never by index:
  the positions differ.
- The bug report form is the one Obj-C screen left (`GCSettingsBugReportViewController`, a web page).

## Opening a screen from outside it

`GCAppActionDelegate` is the protocol the shell implements, and the **only** way the rest of the app
moves between screens. `[GCAppGlobal focusOn…]` and `GCAppSceneDelegate.actionDelegate` lead to it. A new
entry point calls it; it never reaches for a controller.

| From | Goes through | Lands on |
|---|---|---|
| Tap on an activity (list, calendar, record) | `focusOnActivityId:` | detail |
| Quick action: refresh / statistics / last activity | `GCAppDelegate handleShortcutItem:` | list, refreshing / stats / detail |
| Spotlight, Handoff | `handleUserActivity:` → `focusOnActivityId:` | detail |
| `/app-ios/c/…` links | `GCAppActions` → `focusOn…`, then `statsViewController showConfig:` | detail, list or stats on the link's choices |
| Period in the stats or calendar | `focusOnListWithFilter:` | list, filtered |
| First run, incomplete profile | `startWorkflow` | services screen in the settings |
| Strava sign in | `currentNavigationController` | presented over the screen in view |

- A quick action or user activity that **launched** the app is kept by the scene delegate and run in
  `sceneDidBecomeActive`, once the summaries are loaded: run earlier, "last activity" finds none.
- In `GCAppActions`, the method names are the link format (`RZAction` calls them by name). Renaming one
  breaks links already sent out, and the compiler doesn't say so.
- `showCurrentActivity` on the detail re-reads `organizer.currentActivity`, so set it first.
- A UI test fixture has no service on purpose: `startWorkflow` skips the services screen
  for an incomplete profile there, but not on first run (`testFirstRunOpensServices`).
- First run shows the services screen and no alert over it (#233). Don't present one from
  `startWorkflow`: it runs in `viewWillAppear`, before the view is on screen, and the old one never showed.

## How a screen gets its data

```
organizer / web / derived / settings
   │  attach: (RZChildObject), kNotify… notifications
   ▼
ModelObserver ──► store (@Observable, main actor) ──► SwiftUI view
                     │            ▲
                     ▼            │ model (plain values)
              GCAppGlobal.worker: source (reads Obj-C) ► builder (pure)
```

- Views show a model and call the store. They don't aggregate, convert units or build strings.
- Sources read the Obj-C model, the statistics through `GCModern*Bridge`. **The numbers are computed there,
  not in the UI** (`PerformanceLoad`, in Swift, is the exception): fix a wrong one at its source.
- Builders are pure, and are what the unit tests cover.

Details, file list and the reasons: `ui-modern-foundation.md`.

## Shared helpers

- `GCViewConfig`: choices and orders shared by settings, stats and services (unit systems, week start,
  next graph field, the list filter of a period). No colours or fonts: those are `Theme`.
- `GCViewIcons`: tab bar icons only. Sport icons are SF Symbols in `Theme`.
- `MetricFormatter` is the only way from a `GCNumberWithUnit` to text.
- Swift sees Obj-C through `ConnectStats/ConnectStats-Bridging-Header.h`. A header that only came in
  through another one is easy to lose: import what Swift uses directly.
