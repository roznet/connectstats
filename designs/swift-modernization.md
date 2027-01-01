# Swift Modernization Strategy

> Strategy for migrating Objective-C to Swift

## Current State

**Language Distribution:**
- Objective-C: ~91% (395 files: 200 .h + 195 .m)
- Swift: ~9% (40 files)

**Already in Swift:**
- App lifecycle: `GCAppDelegate.swift`, `GCAppSceneDelegate.swift`
- Modern UI cells: `GCCellActivity.swift`, `GCCellFieldValue*.swift`
- New service requests: `GCStravaRequest*.swift`, `GCConnectStatsRequest*.swift`, `GCGarminOAuth2Login.swift`
- Some utilities: `GCAppPasswordManager.swift`, `GCWebRequestCache.swift`

---

## Migration Principles

### 1. New Code in Swift

All new features should be written in Swift with `@objc` exposure as needed:

```swift
@objc class GCNewFeature: NSObject {
    @objc func methodForObjC() {
        // Callable from Objective-C
    }
}
```

### 2. Swift Extensions on Obj-C Classes

Extend existing Objective-C classes with Swift:

```swift
// GCActivity+Location.swift
extension GCActivity {
    @objc func locationDescription() -> String {
        // Swift implementation
    }
}
```

### 3. Preserve Interfaces

When migrating a class, keep the same method signatures for compatibility:

```swift
// Before (Objective-C)
- (GCNumberWithUnit*)numberWithUnitForField:(GCField*)field;

// After (Swift)
@objc func numberWithUnit(for field: GCField) -> GCNumberWithUnit?
```

### 4. Incremental Migration

Migrate one category/extension at a time rather than whole classes.

---

## Priority Migration Targets

### Order of the work

The **UI rebuild comes first** (`ui-modernization.md`). Service modernization is a **separate
track**, done after or alongside it, never as a prerequisite. The OAuth 2.0 migration is not part
of either: its code has shipped in the app and the server, and the only step left is turning
`garmin_login` on for everyone.

### Service Modernization (separate track)

The app syncs from two services only: the **ConnectStats server** (our own `connectstats_server`)
and **Strava**, plus HealthKit on the device. Direct Garmin access (SSO login, Garmin Connect
requests) is no longer used. Service work is therefore about **removing the dead Garmin code and
focusing on ConnectStats and Strava**, not about rewriting the networking layer. See
[Service modernization](#service-modernization) below.

| Component | Action | Complexity |
|---|---|---|
| Garmin direct code (`GCGarminLoginSSO*`, `GCGarminRequest*`, Garmin parsers) | Remove, after moving the few shared pieces | Medium |
| `GCConnectStatsRequest*.m` | OAuth 2.0 shipped (switch on for everyone pending); move to Swift when touched | Low to medium |
| `GCStravaRequest*` | Already Swift; keep improving there | Low |
| `GCWebConnect.m` | No rewrite. Simplify once Garmin dispatch is gone | Medium |

### Medium Priority (Code Quality)

| Component | Reason | Complexity |
|-----------|--------|------------|
| `GCActivity+Import.m` | Complex parsing, type safety | High |
| `GCActivitiesOrganizer.m` | Core data management | High |
| `GCField.m` | Type safety benefits | Medium |

### Lower Priority (UI)

The UI rebuild has its own plan: see `ui-modernization.md`.

| Component | Reason | Complexity |
|-----------|--------|------------|
| `GCActivityListViewController.m` | Already has Swift cells | Medium |
| `GCActivityDetailViewController.m` | Partial Swift extension exists | Medium |
| `GCCellGrid+Templates.m` | Being replaced by Swift cells | Low |

---

## Service modernization

**Goal:** keep only the services the app uses (ConnectStats server, Strava, HealthKit), delete
the direct Garmin code, and leave a smaller service layer that is easier to move to Swift.

### Rule

**No direct Garmin access.** Everything Garmin reaches the app through the ConnectStats server.
Any code found during the modernization (UI or services) that still talks to Garmin directly, or
depends on a Garmin-only path, is not ported. It is flagged and discussed first, to agree how to
remove it or route it through ConnectStats, since it may hide a dependency the lists below missed.

### Why Garmin direct is dead code

- Every Garmin request is gated by `[GCGarminReqBase killSwitchTriggered]` (`GCGarminRequest.m:37`),
  which reads `CONFIG_GARMIN_KILL_SWITCH` with default **true**. Nothing in the app sets it to
  false, so Garmin direct never runs.
- Login goes through the ConnectStats server (OAuth 1.0 for most users, OAuth 2.0 PKCE via
  `GCGarminOAuth2Login.swift` for the users switched on so far). Garmin data reaches the app through the server.

### What "Garmin" code must stay

Removing Garmin *network* code is not the same as removing Garmin from the app:

| Keep | Why |
|---|---|
| `gcServiceGarmin` in `GCService` and Garmin activity ids | ConnectStats server activities are Garmin activities. Existing databases store Garmin ids, `externalServiceActivityId` links ConnectStats to Garmin, and duplicate handling uses it (`connectstatsFromGarmin`, see `service-integrations.md`). Must stay order-independent. |
| `GCGarminOAuth2Login.swift` | It is the OAuth 2.0 login for the **ConnectStats** server (Garmin authorizes, the server holds the tokens). Rename it to say so, e.g. `GCConnectStatsOAuth2Login`. |
| `+[GCGarminActivityTrack13Request extractWithFitData:baseName:]` | Used by the ConnectStats FIT download (`GCConnectStatsRequestFitFile.m:202`). Move it to a FIT helper before deleting the class. |
| Garmin activity type names in `GCActivityTypes` | Type strings come from Garmin through the server (`activity-types.md`). |

### What gets removed

- Login: `GCGarminLoginSSO.swift`, `GCGarminLoginSSORequest.{h,m,swift}`,
  `GCGarminLoginSimulatorRequest.{h,m}`, `CONFIG_GARMIN_LOGIN_METHOD`.
- Requests: `GCGarminRequest.{h,m}` (`GCGarminReqBase`), `GCGarminRequestActivityList`,
  `GCGarminRequestActivityReload`, `GCGarminRequestModernSearch`,
  `GCGarminRequestModernActivityTypes`, `GCGarminRequestHeartRateZones`,
  `GCGarminActivityTrack13Request.{h,m,swift}` (after moving the FIT helper).
- Parsers only used by those requests: `GCGarminSearchModernJsonParser`,
  `GCGarminActivitySummaryParser`, `GCGarminActivityDetailJsonParser`,
  `GCGarminActivityLapsParser`, `GCGarminHeartRateZoneParser`. Already unreferenced:
  `GCGarminActivityInterpret`, `GCGarminUserJsonParser`. Check tests and the test-app
  target before deleting each one. FitFileExplorer no longer compiles any Garmin Connect file (#165).
- Call sites:
  - `GCWebConnect+Requests.m`: the Garmin branches of search, login, track download and summary
    reload.
  - `GCConnectStatsRequestFitFile.m:112-135`: the fallback to Garmin when the server can't serve a
    FIT file.
  - `GCAppProfiles.m`, `GCViewConfig.m` (login state and service label logic),
    `GCSettingsServicesViewController.m` (Garmin rows), `GCActivityListViewController.m`
    (Garmin error alert), `GCAppDelegate.m`.
- Config keys: `CONFIG_GARMIN_ENABLE`, `CONFIG_GARMIN_KILL_SWITCH`. Leave the stored values in
  existing profiles alone; they are just no longer read.
- Stored Garmin passwords: on first launch of the version that removes the code, delete any
  stored Garmin username and password from the keychain. Nothing should keep a credential the
  app no longer uses.

### Steps

1. **Switch ConnectStats to OAuth 2.0 for everyone** before Garmin retires OAuth 1.0 on 31 Dec
   2026 (issue #112). The app and server code has shipped and a few users are on it; what is
   left is turning on the server setting. No code to write, independent of the rest.
2. **Move the shared pieces**: FIT extraction helper out of `GCGarminActivityTrack13Request`,
   rename the OAuth 2.0 login class. No behaviour change. Tests green.
3. **Remove the Garmin call sites** in `GCWebConnect+Requests.m`, `GCConnectStatsRequestFitFile.m`,
   profiles, settings and the list's error alert. Check that the ConnectStats and Strava sync
   paths are unchanged, including duplicate handling in both import orders.
4. **Delete the Garmin classes and parsers**, then the config keys and keychain entries.
5. **Update docs**: `service-integrations.md`, `architecture.md`, `designs/INDEX.md` and
   `CLAUDE.md` describe Garmin as a sync source.
6. **Afterwards**: `GCWebConnect` has only ConnectStats, Strava and HealthKit to dispatch. That is
   the point to decide whether to move the request queue to Swift (async/await), not before.

### HealthKit

HealthKit stays. It is used less than the two sync services (workouts, daily summaries, day
detail, body measures and sources, about 24 `GCHealthKit*` files, all Obj-C MRC), but feeds the
day rows in the activity list and the health sections of the detail screen.

It is a modernization candidate, at lower priority than the Garmin removal:
- Move the requests to Swift with the async query descriptors (`HKSampleQueryDescriptor`,
  `HKAnchoredObjectQueryDescriptor`, `HKStatisticsCollectionQueryDescriptor`, iOS 15.4+) instead
  of the callback queries used today (`HKSampleQuery`, `HKAnchoredObjectQuery`,
  `HKStatisticsCollectionQuery`).
- Check the workout parsing against APIs deprecated since iOS 18 (for example workout totals now
  read through `statistics(for:)` rather than `totalDistance` / `totalEnergyBurned`).
- Re-check the authorization request asks only for the types the app still reads, and that
  `PrivacyInfo.xcprivacy` and the App Store privacy label match.
- Do it when the UI rebuild reaches the screens that show health data (list day rows, detail
  health section), so the new view models and the new requests are written together.

### Risks

- An existing user who still has Garmin direct enabled in their profile loses nothing, since
  the kill switch already blocks it. Confirm with server-side logs or bug reports that no recent
  version reaches Garmin directly.
- The FIT fallback removal means an activity the server can't provide has no second source.
  Today the fallback is already blocked by the kill switch, so behaviour is unchanged.
- Duplicate handling: run the existing import tests with activities from ConnectStats and Strava
  in both orders before and after step 3.

---

## Migration Patterns

### Pattern 1: Extension First

Add Swift functionality via extensions, then migrate core:

```swift
// Step 1: Add Swift extension
extension GCActivity {
    @objc func formattedDuration() -> String {
        // New Swift implementation
    }
}

// Step 2: Later, migrate more methods
// Step 3: Eventually migrate entire class
```

### Pattern 2: Protocol Extraction

Extract protocols to enable Swift implementations:

```swift
// Define protocol
@objc protocol ActivityImporting {
    func importFromGarmin(_ data: [String: Any]) -> Bool
    func importFromStrava(_ data: [String: Any]) -> Bool
}

// Swift implementation
class SwiftActivityImporter: NSObject, ActivityImporting {
    func importFromGarmin(_ data: [String: Any]) -> Bool {
        // Modern implementation
    }
}
```

### Pattern 3: Value Type Conversion

Convert Objective-C classes to Swift structs where appropriate:

```swift
// Instead of mutable ObjC class
struct ActivitySummary {
    let distance: Measurement<UnitLength>
    let duration: TimeInterval
    let averageHeartRate: Double?
}

// Bridge for Objective-C
@objc class ActivitySummaryBridge: NSObject {
    @objc let summary: ActivitySummary

    @objc var distanceMeters: Double {
        summary.distance.converted(to: .meters).value
    }
}
```

---

## Bridging Considerations

### Bridging Header

`ConnectStats-Bridging-Header.h` imports Objective-C for Swift:

```objc
// Add imports for Objective-C headers needed in Swift
#import "GCActivity.h"
#import "GCField.h"
#import "GCActivitiesOrganizer.h"
```

### Generated Header

`ConnectStats-Swift.h` exposes Swift to Objective-C (auto-generated).

### Nullability

Mark Objective-C interfaces with nullability:

```objc
NS_ASSUME_NONNULL_BEGIN

@interface GCActivity : NSObject
@property (nonatomic, nullable) NSString *location;
@property (nonatomic) NSDate *date;  // Implicitly nonnull
@end

NS_ASSUME_NONNULL_END
```

---

## Testing Strategy

### Unit Tests in Swift

Write new tests in Swift:

```swift
class GCActivityTests: XCTestCase {
    func testImportFromGarmin() {
        let activity = GCActivity(id: "test123")
        // Test implementation
    }
}
```

### Regression Testing

Before migrating a component:
1. Ensure test coverage for existing behavior
2. Migrate implementation
3. Verify tests still pass

---

## Specific Migration Notes

### GCWebConnect

Current state: Complex Objective-C with request queue.

Migration approach:
1. Create Swift protocol for requests
2. Migrate request classes one at a time (partially done)
3. Migrate coordinator last

### GCActivity

Current state: Large class with many categories.

Migration approach:
1. Keep core class in Objective-C for now
2. Add Swift extensions for new functionality
3. Migrate categories one at a time
4. Core class migration is a major undertaking - defer

### Service Requests

Current state: Mix of Objective-C and Swift.

Migration approach:
1. New requests in Swift (already happening)
2. Remove the unused Garmin requests (see Service modernization)
3. Use async/await for cleaner flow control

```swift
// Modern async approach
func fetchActivities() async throws -> [Activity] {
    let data = try await URLSession.shared.data(from: url)
    return try JSONDecoder().decode([Activity].self, from: data)
}
```

---

## Tooling

### Swiftify

Consider using Swiftify for mechanical conversion of straightforward code.

### Xcode Refactoring

Use Xcode's "Convert to Swift" for simple cases.

### Manual Review

Complex logic requires manual conversion with:
- Null safety analysis
- Error handling modernization
- Protocol-oriented design

---

## Timeline Considerations

Migration is a long-term effort. Priorities:

1. **Immediate**: UI rebuild (`ui-modernization.md`). In parallel, no code: turn OAuth 2.0 on for
   everyone before 31 Dec 2026
2. **Separate track**: Service modernization (remove Garmin direct code), see above
3. **Short-term**: New features in Swift, extensions on existing classes
4. **Medium-term**: Migrate service request layer
5. **Long-term**: Core data model migration

---

## Avoiding Migration Pitfalls

### Don't Break Compatibility

- Preserve `@objc` for Objective-C callers
- Don't change method signatures without updating callers
- Test thoroughly on each migration

### Don't Over-Engineer

- Simple conversions are better than clever rewrites
- Preserve existing patterns unless they're actively problematic
- Avoid introducing new dependencies

### Don't Rush

- Migrate incrementally
- One component at a time
- Full test coverage before and after
