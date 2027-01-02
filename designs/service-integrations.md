# ConnectStats Service Integrations

> Garmin, Strava, HealthKit, and ConnectStats Server sync architecture

## Overview

ConnectStats integrates with four data sources, each with different authentication and sync mechanisms.

```
┌─────────────────────────────────────────────────────────────────┐
│                        GCWebConnect                              │
│              Central Request Queue & Status Tracking             │
├─────────────┬─────────────┬─────────────────┬──────────────────┤
│   Garmin    │   Strava    │  ConnectStats   │    HealthKit     │
│   SSO Auth  │  OAuth 2.0  │   OAuth 1.0a    │   Native API     │
└─────────────┴─────────────┴─────────────────┴──────────────────┘
```

## GCWebConnect - Request Coordinator

**Location:** `ConnectStats/src/GCWebConnect.{h,m}`

### Request Flow

1. Requests added via `addRequest:` method
2. Duplicate check via `isSameAsRequest:`
3. Priority requests inserted at front
4. Sequential processing via `next()` method
5. Per-service status tracking

### Status States

```objc
typedef NS_ENUM(NSUInteger, GCWebStatus) {
    GCWebStatusOK,              // Success
    GCWebStatusAccessDenied,    // 401/403/500
    GCWebStatusLoginFailed,     // Invalid credentials
    GCWebStatusParsingFailed,   // Parse error
    GCWebStatusTempUnavailable, // 429/503 (rate limited)
    GCWebStatusResourceNotFound,// 404
    GCWebStatusConnectionError, // Network error
    GCWebStatusRequireModern,   // Garmin version requirement
    GCWebStatusAccountLocked,   // Account locked
};
```

### Error Handling & Retry

When an error occurs and a `remediationReq` is available:

1. Original request re-queued at priority
2. Remediation request (e.g., re-auth) queued first
3. `secondTry` flag set to prevent infinite loops
4. Status reset to continue processing

```objc
// Example: Garmin access denied triggers re-auth
- (GCWebRequest*)remediationReq {
    if (self.status == GCWebStatusAccessDenied && !self.secondTry) {
        return [[GCGarminLoginSSORequest alloc] init];
    }
    return nil;
}
```

---

## Garmin Connect Integration

**Files:** `ConnectStats/src/GCGarmin*.{h,m,swift}`

### Authentication: Garmin SSO

**File:** `GCGarminLoginSSO.swift`

Three-step authentication flow:

```
Step 1: Pre-Start
    GET https://sso.garmin.com/sso/signin
    Headers: nk: NT (anti-bot)
    Params: service, clientId, gauthHost, consumeServiceTicket
    → Establishes session cookies

Step 2: Login
    POST https://sso.garmin.com/sso/signin
    Body: username, password, _eventId=submit, embed=true
    → Parse response for errors:
       - sendEvent('FAIL') → LoginFailed
       - sendEvent('ACCOUNT_LOCK') → AccountLocked
       - renewPassword → RequirePasswordRenew

Step 3: Cookie
    GET https://connect.garmin.com/modern
    → Establishes Garmin Connect session cookies
```

### Request Classes

**GCGarminRequestModernSearch** - Activity list pagination:
```objc
// Fetches 20 activities per page
URL: GCWebModernSearchURL(start, count)
// Chains via initNextWith: for pagination
```

**GCGarminRequestActivityReload** - Single activity details:
```objc
URL: GCWebActivityURLSummary(activityId)
// Three stages: Download → Parse → Save
```

**GCGarminActivityTrack13Request** (Swift) - Track data download.

### HTTP Status Mapping

```objc
200        → OK
401/403/500→ AccessDenied (triggers re-auth)
404        → ResourceNotFound
429/503    → TempUnavailable (rate limited)
Other      → ServiceLogicError
```

### Kill Switch

`CONFIG_GARMIN_KILL_SWITCH` (`[GCGarminReqBase killSwitchTriggered]`, default true) blocks every request to
the Garmin website. Nothing sets it to false, so Garmin data only comes through ConnectStats, and
`GCViewConfig.garminDownloadSource` depends on `CONFIG_CONNECTSTATS_ENABLE` alone.

---

## Strava Integration

**Files:** `ConnectStats/src/GCStrava*.swift`

### Authentication: OAuth 2.0

**File:** `GCStravaRequestBase.swift`

Uses OAuthSwift library with SafariViewController flow:

```swift
// OAuth Configuration
authorize_url: credentials["authenticate_url"]
access_token_url: credentials["access_token_url"]
scope: "activity:read_all,read_all"

// Token Storage
oauthToken → profile login name
oauthTokenSecret, oauthRefreshToken → keychain
```

### Authentication Flow

```
1. Check retrieveCredential() for existing token
2. If not signed in:
   - Launch SafariViewController
   - User authorizes app
   - Receive callback with code
   - Exchange code for tokens
3. Store credentials securely
4. Proceed with request
```

### Automatic Token Refresh

On 401 (Expired Token):
```swift
// Automatic refresh
oauthSwift.renewAccessToken(withRefreshToken: refreshToken) { result in
    switch result {
    case .success(let newTokens):
        // Store new tokens
        // Retry original request
    case .failure(let error):
        // Return error status
    }
}
```

### Request Classes

**GCStravaRequestActivityList** - Paginated activity list:
```swift
URL: https://www.strava.com/api/v3/athlete/activities
Params: page, per_page (20 default, 120 for full reload)
```

**GCStravaRequestStreams** - Detailed activity stream data.

---

## ConnectStats Server Integration

**Files:** `ConnectStats/src/GCConnectStats*.{h,m,swift}`

### Authentication: OAuth 1.0a

**File:** `GCConnectStatsRequest.{h,m}`

Token storage:
```objc
// Config keys
CONFIG_CONNECTSTATS_TOKEN      // OAuth token
CONFIG_CONNECTSTATS_USER_ID    // User ID
CONFIG_CONNECTSTATS_TOKEN_ID   // Token ID

// Keychain
gcServiceConnectStats password // Token secret
```

### Login Flow

1. If navigation controller available → Web-based OAuth flow
2. After login → Validate user request:
```objc
POST GCWebConnectStatsValidateUser()
Params: token_id, notification_device_token, notification_enabled
```

### New Logins with OAuth 2.0

Garmin retires OAuth 1.0 on 31 Dec 2026. Full plan: `designs/oauth2-migration.md` in connectstats_server.

**Signed-in users have no mode.** A stored `server_token` means `Authorization: Bearer`, otherwise OAuth 1.0 signing with the stored token and secret. All requests go through `preparedUrlRequest:params:`. The server setting below plays no part in this, so turning it on or off never affects a signed-in user.

**The setting only picks the flow for a new login.** `GET /api/status/api` returning `"garmin_login": "oauth2"` selects PKCE. Absent or any other value means OAuth 1.0. `GCGarminLoginSetting` saves it in `CONFIG_CONNECTSTATS_GARMIN_LOGIN`.

**Flow** (`GCGarminOAuth2Login.swift`, also compiled in [FitFileExplorer](fitfileexplorer.md), so it can't use the app's globals: those are in `GCGarminLoginSetting.swift`):

1. Create the PKCE verifier, challenge and `state`
2. Open `oauth2Confirm` in an `ASWebAuthenticationSession`, redirect URI `connectstats-oauth://oauth-callback/garmin` (`oauth_callback` in `credentials.json`: the one registered in Garmin's Developer Portal, which only accepts an exact match. It's also the OAuth 1.0 callback, so the portal doesn't change)
3. Check `state`, then POST `code`, `code_verifier` and `redirect_uri` to `/api/connectstats/user_register_oauth2`, form-encoded
4. Save `server_token` in the Keychain and `token_id`, `cs_user_id` in the config

**Gotchas:**

- The app must never call Garmin's token endpoint or hold the client secret. This is why it doesn't use OAuthSwift as Strava does: that would call the token endpoint itself.
- The `server_token` is stored in the Keychain per `token_id`, with the same accessibility as the OAuth 1.0 secret. A reinstall clears the config but not the Keychain, so the old token isn't picked up.
- `garmin_client_id` comes from the same status check, saved in `CONFIG_CONNECTSTATS_GARMIN_CLIENT_ID`, because Garmin only issues it once it converts the app: a build made before that can still turn on OAuth 2.0 without a release. It isn't secret. `credentials.json` (`oauth2_client_id` under `garmin` and `garmin_dev`) is only a fallback. With neither, the app logs an error and uses OAuth 1.0 even if the setting is on.
- The status check queued before login can't be relied on to have answered: after a connection error requests stay in the queue, and on the next sync the new check is inserted behind the left over login. `resolveUseOAuth2` therefore asks the server itself if there's no answer from the last 5 minutes, and otherwise falls back on the last saved value.

### Historical Data Permission

New users get their last 3 months from a server backfill, but only if they allow historical
data on Garmin's consent page. Server contract (connectstats_server#32): a top-level
`"backfill": "needs_permission"` in the `user_register_oauth2` answer and in every `search`
answer. Absent or any other value means nothing to say; older servers never send it.

- One reader for both answers: `GCConnectStatsServerFields historyPermissionNeededInAnswer:`.
- **Flag**: `GCAppProfiles serviceNeedsHistoryPermission:`, per profile. Set by the login,
  then set or cleared by each successful foreground or background search answer
  (`recordHistoryPermissionNeeded:`, which ignores an answer to another login), cleared by
  `signout`.
- **Only a login prompts**, never a search: `GCGarminOAuth2Credentials.notice` picks one
  alert at most. With `activity_export` off only that one shows, since nothing arrives at all.
  "Not now" isn't final: while the flag is set the modern services screen has a row with the
  same choice. The legacy screen doesn't, as it is about to be deleted.
- **"Allow access"** (`GCConnectStatsRequest allowHistoricalData`) signs out and logs in
  again: the one route tried on a device. It is a logout for our server too, so the AI assistants
  have to be connected again (see [Connect Claude](#connect-claude)); Garmin isn't told. A login without
  signing out first should show the same Garmin page, and cancelling it would keep the user
  signed in. Not tried yet; that method is the place to change it.
- Once allowed, the server starts the backfill by itself. The activities have new server ids,
  so the sync cursor picks them up whatever their date.

### Connect Claude

*AI Assistants* in the app (#177, #181): pairs Claude, Google Antigravity or whatever the server
accepts later with the user's data on the server, and ends it. The code, the `ui.claude.*` keys and the
server's docs keep the first name, *Connect Claude*; no text the user sees does. Contract:
`designs/api-endpoints.md` in connectstats_server, "Connect Claude"; why: `mcp-auth.md` there.

| Part | Where |
|---|---|
| Answers, client for `mcp_*`, availability | `GCClaudeAccess.swift` (`ClaudeAccessStatus`, `ClaudeAccessClient`) |
| Telling the server about a logout | `GCClaudeLogout.swift`, `GCConnectStatsRequest logoutWithCompletion:` |
| Pairing steps and connections, screen, opening from a push | `ConnectClaudeStore`, `ConnectClaudeScreen`, `ConnectClaudePresenter` (`UI/Settings/`) |

- **Shown only when the server says so**: field `mcp` of `validateuser`, saved per profile for one
  `token_id`. Absent also means "database failed" or "taken off the list", so known connections
  keep the row. An OAuth 1.0 login gets the row only if new logins are OAuth 2.0
  (`GCGarminLoginSetting.isOAuth2`), else signing in again would change nothing.
- **Nothing is approved from a push, link or QR code.** A push only opens the screen, which asks
  `mcp_state`. Allow exists only in the `typed` state, needs Face ID or the passcode (no passcode:
  refused), and is off when the client's name is missing or a permission is unknown. Refuse
  asks for nothing. Don't add a shortcut.
- **Names come from the server** (`client` in `mcp_state` and `mcp_connections`), never from a list in
  the app: `Phase` carries it from the request to the end, `ConnectClaudeText` puts it in the texts.
  Before it is known, or for all of them, "AI assistant"; missing, "Your AI assistant", never Claude. Only
  two texts name products, always both: who the data goes to, and what it works with. A client added
  on the server means checking those two (`share.footer`, `address.help`). No "MCP" in the texts.
- **Two warnings, for every client**: started by you, else refuse (Allow screen, just above the
  buttons), and never send the code a page shows (Allow screen and after Allow). Antigravity's
  sign-in ends on a page with such a code, and whoever gets it reads the user's data. The server says
  `used` as the browser leaves for that page, *before* the code is pasted, so the second warning has
  to stay on the "connected" screen too: "finishing" lasts seconds.
- **Everything offered starts on, health included** (#181; it was off before). Health is only offered to
  users with health data on. The store keeps what was turned *off*, so a refresh of `status` turns on a
  permission offered later but never one the user turned off. Not saved: a screen opened again starts
  with everything on. Whether a switch already on is explicit consent (GDPR) is to settle in
  connectstats_server#6 before this opens to other users.
- The code is only in memory and on screen: never log it, nor the answer of `mcp_start`. After
  the app was closed, a code not typed yet can't be shown again; a new one replaces it.
- These requests don't use the `GCWebConnect` queue: they poll every 2 s, and a queue stuck behind
  a sync would outlive the code.
- The screen over a push is presented modally on whatever is there, so it also works in the
  legacy UI, which has no row for it.

**Logging out.** `signout` only forgets the login on the phone. `logoutWithCompletion:` also calls
`mcp_logout`, never `user_disconnect` (that removes the user at Garmin, for all devices):

| Caller | Which | Why |
|---|---|---|
| Sign out, modern and legacy | logout | The user leaves |
| `signIn:` (both screens), `allowHistoricalData` | logout | Leaves a login for a new one, maybe another user's. Nobody could end its connections later. Pairing again is accepted |
| `checkNoErrors` on a 401 | `signout` | The server already refuses this login |
| Account deleted | `signout` | The server has ended all logins and connections |
| No `server_token` (OAuth 1.0) | `signout` | Can't have paired |

- `GCClaudeLogout` copies the token to its own keychain item **before** `signout` clears it, so the
  phone never waits. Kept until the server answers 200, 401 or `login_needed`; anything else is
  tried again after 60 s (doubling to 15 min) and each time the app becomes active, with
  `seconds_ago` so that what was paired since stays. Dropped after 180 days, the life of a connection.
- A late one still works after a new login: each OAuth 2.0 login gets its own `token_id`.
- It is sent whatever the app knows (the server asks for that), but the user is warned ("Your AI
  assistants may still have access", an alert then a row) only if there may be a connection. The row can't be
  dismissed: it's true until the server confirms. Leaving a login for a new one shows the row only,
  as an alert would cover Garmin's page.
- Not covered: deleting a profile that is still signed in, which never signed out either.

### Garmin health

`src/GarminHealth/`: `GarminHealthDay` (a day, a page, the averages), `GarminHealthDatabase`
(`database-schema.md`), `GarminHealth` (`shared`: the days of the current login, and the sync). Contract:
`designs/api-endpoints.md` in connectstats_server, "Garmin health".

- **Start**: the `health` field (with `health_history`) of `validateuser` (every refresh) and of the background `search`, through
  `GCGarminHealth`. `on` and `needs_permission` sync, `off` deletes the phone's data, absent or anything else
  changes nothing. So nothing happens on a server without the feature.
- **Beside `GCWebConnect`, not in it**: there a failure would show as a refresh error and hold up the
  activities. A failure here is a line in the log; the next sync goes on from the stored cursor. The background
  wake doesn't wait for it: a sync that is cut off has stored its whole pages or nothing.
- `health_days` pages until `more` is false. 403 `health_off` deletes the phone's data (turned off on another
  device). A 401 isn't a sign-out here: the activity sync finds that out.
- **Never somebody else's data**: `days` compares the login (database path and user) at each read and is empty when it
  changed. The login is checked again after each answer, before storing. Signed out: nothing is shown, the
  file stays for the same user.
- Needs a `server_token` login (OAuth 2.0), like *Connect Claude*. Health answers are never logged, and kept in the health database only.
- **Switch** (`UI/Settings/HealthSwitch*.swift`, a row in Services when the server offers health): turning on is
  the user's consent, so the screen says first everything the *server* stores, which is more than the app shows
  (blood pressure, body composition, VO2 max...). Update that text when the server stores a new type.
  `GarminHealth.state` is the last answer, kept with its `token_id`; absent keeps it, as the server's database may have failed.
- **Turning off keeps the data on the server** (Brice, 2026-12-26), as Garmin gives a month back at most. Only the phone's copy goes,
  once the server answered `off`: it's all sent again when health is on. A page still on its way is dropped (`clearings`).
- **Deleting is a button of its own** (`deleteData()`, `confirm=delete`), with a confirmation. It turns health off too, and works when it's off.
  A server from before 2026-12-26 refuses a plain off with `confirmation_needed`: the screen says to try again, and nothing is lost. `needs_permission` offers a new Garmin login, as the historical data does.
- **`health_history: "needs_permission"`** beside `on` (`GarminHealthStatus.historyMissing`): health is allowed at Garmin, historical data isn't, so
  only new days arrive. The screen then doesn't announce the last month and offers the login (`HealthSwitchStore.loginReason`). A server
  from before 2026-12-28 doesn't send it, and says `on` to users whose permissions it doesn't know.
- After off and on, assistants connected before have no health until they're connected again: said when turning on.
- **7 and 28-day averages are computed here** (`GarminHealthAverage`), not sent: a correction of one day changes the
  averages of 28. The definition and `ConnectStatsTests/health_cases/averages.json` are the server's
  (`setup/health_cases/`), which computes them for Claude: change both or neither. The 7-day line and the usual range
  of the stats are `GarminHealthUsual`, app only (`ui-modern-foundation.md`, "Usual range").
- `GCHealthSleepBlock` and `GCHealthSleepMeasure` are dead code from an earlier attempt, not used here.

### Deleting the account

*Delete account and data* in the services screen (#187). Contract: `designs/api-endpoints.md` in connectstats_server,
"Delete Account"; how the server does it: `user-deletion.md` there.

| Part | Where |
|---|---|
| Request, what the phone remembers, what it does once accepted | `GCAccountDeletion.swift` (`AccountDeletionClient`, `GCAccountDeletion`) |
| Steps and screen | `DeleteAccountStore`, `DeleteAccountScreen` (`UI/Settings/`), last row of the Garmin section |

- **Shown only when the server says so**: `"account_deletion": "available"` in `validateuser`, kept for one `token_id`. For
  both kinds of login. Modern screen only: the legacy one is about to be deleted.
- **Unlike a logout, the phone waits for the server.** An answer with an `error`, or a failure from before the connection
  (`neverSent`), means nothing changed. Anything else may have been accepted.
- **A lost answer**: `asked` is saved before the request is sent. The store asks `validateuser` at once. A 401 there, on a second
  try or at the next sync (`loginRefused:` in `checkNoErrors`) means it was accepted. A 401 with nothing asked is a login that
  ended, not a deletion. A sync that still works clears `asked`.
- **Once accepted** (`finish`): waiting requests are dropped, `signout` (no `mcp_logout`: the server ends the connections), the
  phone's Garmin health is deleted (it could never be shown again), and **the Garmin download is turned off**: with it on, the next
  refresh would open Garmin's sign-in page, and signing in makes a new account. A row in the services screen says so until the
  user puts it away or signs in again, with how to remove ConnectStats at Garmin when the server can't (`garmin: by_user`).
- **The phone's activities stay unless the user turns the switch on.** Removing takes only the `__connectstats__` ones, those hidden
  as duplicates included. Strava's copies that they hid come back: its list is read again in full. When the deletion is only found
  out at a later sync, they stay whatever was chosen. Tracks not downloaded yet can't be had any more: the server doesn't know the old ids.
- No passcode on the phone: the last confirmation alone, as deleting must be possible for everybody (*Connect Claude* refuses).
- **Signing in again is a new account**, with another `cs_user_id`: `signedInAsUser:` compares it with the user the activities came
  with. When it differs, the cursor and `completedFull` are cleared, and the highest server id on the phone is kept as
  `earlierActivityId`: the delete check skips activities up to it, or those the new account doesn't have would go. The same
  activities with new ids are duplicates by time. This also holds for the user's other devices, and for another person's login in
  the same profile. Accepted gap: who signed out on a version from before this, and deleted the account on another device, has no
  known earlier user here, so the delete check can remove what the new account doesn't have.
- **Known limits**: a 401 after a lost answer is taken as accepted, though the login may have ended for another reason. If the app is
  killed while it removes the phone's activities, the rest stays, with no second try.
- 409 at sign-in: the server is still deleting the earlier account, and the app says so.
- **Other devices** get a 401 at their next sync and are signed out, as for any login that ended; the sync after offers Garmin's
  sign-in page. The server's 401 doesn't say why. Their activities stay.

### Request Classes

**GCConnectStatsRequestSearch** - Activity list with pagination:
```objc
URL: GCWebConnectStatsSearch() (OAuth-signed)
Offset page: token_id, start, limit (20 per page), newest first
Cursor page: token_id, after_activity_id, limit (100, the server max), by server id
```

See [Activity sync cursor](#activity-sync-cursor) for how the two are chained.

**GCConnectStatsRequestFitFile** - FIT file download:
```objc
// Primary: ConnectStats server
// Fallback: Garmin if external_service_id available
```

**GCConnectStatsRequestBackgroundSearch** (Swift) - Background sync:
```swift
Two modes:
- downloadAndProcess: Immediate processing when organizer loaded
- downloadAndCache: Store in DB for later processing

Cache System:
- GCWebRequestCache stores JSON responses to database
- Keyed by class name and page number
- Persists across app launches
```

### Activity sync cursor

Server contract: connectstats_server#14 (`designs/api-endpoints.md` there). The server's
`activity_id` is insertion order, so `after_activity_id` returns what arrived since the
last sync whatever its date: a backfill, a late watch upload. Offset paging, newest first,
stops at the first page of 20 known activities and never sees those.

- **Detection**: every search answer of a server with the cursor carries
  `paging.max_activity_id`; older servers omit it (`GCConnectStatsSearchJsonParser.cursorSupported`).
- **Cursor**: `GCAppProfiles serviceCursor:` for ConnectStats, the last
  `paging.max_activity_id` stored (never the highest id of the list: the server re-sends
  multisport children with lower ids, and rows without json still move it). Cleared with
  `serviceCompletedFull:set:NO` (reload all) and when a cursor answer has no
  `max_activity_id` (server rolled back). Signing out keeps it: a new login is the same
  server user, and what arrives later has higher ids. Another server user clears it ([Deleting the account](#deleting-the-account)). When none is stored, the first cursor request
  starts after the highest ConnectStats server id in the organizer
  (`cursorSeedForOrganizer:`): a lower bound of what the app has, so at worst it re-reads
  some known activities.
- **Foreground sync** (`servicesSearch`): one offset page `start=0` as before (it detects
  activities deleted on the server and downloads the tracks of the newest). If its answer
  has the cursor, cursor pages follow until `paging.more` is false (or the cursor stops
  moving), storing the cursor after each page. Without it, offset paging as before.
- **Reload all**: the offset walk to the end as before (resumable through the anchor),
  then the cursor pages.
- **Cursor pages** are ordered by id, not date: registered with `isFirst:NO` and
  `detectDeletes = false` on `GCActivitiesOrganizerListRegister` (the delete check walks
  the organizer by date between the first and last of the list, and would delete
  everything dated in between). Duplicate handling is the usual register, order-independent.
- **Background sync**: with a stored cursor, one cursor request per wake
  (`GCConnectStatsRequestBackgroundSearch`, `background=1`), stores the new cursor; the
  next wake or foreground sync picks up any rest. Without one (until a foreground sync
  stored it, or old server), offset paging as before.
- Not covered, as before: edits of an activity already synced, and deletes outside the
  first offset page.

### FIT Summary Fields

When the FIT file arrives, `updateSummaryDataFromActivity:` merges the FIT session values
into the activity, so the FIT is the only source for fields the server's Health API summary
lacks. FIT field names map to ConnectStats fields in `ConnectStats/sqlite/out/fit_map.json`
(per message; a name mapped to itself is ignored), read by `FITFitFieldMap`, with FIT unit
names in `GCUnit+FIT.m`. Swims: `avg_swolf` -> `WeightedMeanSwolf`, `avg_strokes_per_length`
-> `WeightedMeanStrokes` (preferred over `avg_stroke_count`, which is per lap),
`num_lengths` / `num_active_lengths` -> `SumNumLengths` / `SumNumActiveLengths`, in session
and lap. Garmin Connect JSON gives Swolf too (`averageSWOLF`); a ConnectStats-only swim had
none before FitFileParser 2.x, whose newer FIT profile decodes these fields. FITs already
downloaded are not parsed again, so older swims keep their values until their FIT is downloaded
again.

### FIT File Fallback Logic

If ConnectStats server doesn't have the FIT file:
```objc
- (BOOL)validAlternativeService {
    // Check if Garmin enabled and activity has external service ID
    return garminEnabled && externalServiceActivityId != nil;
}
```

### No track file on the server

The server has no FIT file for some activities (never got it from Garmin, or not yet), and says so with an empty 200 (#176).

- **It arrives as text**: without a file the server sets no `Content-Type`, so PHP sends `text/html` and `RZRemoteDownload`
  calls the text version of `process`. `GCConnectStatsRequestFitFile` handles both. Any other status, or a body, isn't
  "no track": it stays on the error path and is asked again.
- **Recorded with the time** in `trackEmptyDate`, not as completed: the file can come later. Not recorded when the
  Garmin fallback above will be tried. A background download (`GCBackgroundSync`) ignores empty answers.
- **Asked again** (`trackDownloadOnHold`) after 5 minutes if the activity had started less than 24 hours before we asked,
  as a file normally arrives minutes after the summary, else after 24 hours. Checked when something wants the track, there is
  no timer. Pull to refresh (`clearTrackdb`) forgets the date. A file that arrives by any request does too.
- **Two questions, two methods**: `trackPointsRequireDownload` says if the track is there, and stays true: best efforts
  calculate from activities where it is false, and would mark an empty one as done. To choose what to download, use
  `trackPointsShouldDownload`: else the stats rebuild waits for a download that is never queued.

### No track will come (#234)

- `trackCanBeDownloaded` says if the activity's source can send a track **now**. `loadTrackPoints` asks nothing when it is
  false, so a new download method goes in both switches, which are next to each other in `GCActivity.m`.
- False for `FitFile`, `Tennis`, `Withings`, `SportTracks`, HealthKit workouts (saved with their track), and for an activity
  of a service that is off. The rule per service is `+[GCWebConnect canDownloadTracksFromService:]`, which the requests use
  too: ConnectStats and Garmin need on **or** signed in, Strava needs on, Garmin also its kill switch off.
- `loadTrackPoints` doesn't mark such an activity as requested, so switching its service on is enough to have it asked.
- Signed out of ConnectStats but still on counts as "can": the request opens the login.
- A FIT file opened in the app has the **default** download method, not `FitFile`, like old Garmin activities. Its id, the
  name of the file, tells them apart (`isOpenedFromFitFile`), so it is never asked from Garmin.
- **Pull to refresh keeps what can't come back (#222):** `forceReloadTrackPoints` deletes the track and the weather only when
  `trackCanBeDownloaded`. Else it changes nothing on the phone and only forgets the earlier requests. Still open: when the
  source can send it but the download then fails, or the server no longer has the file, the old track is already gone.
- Not covered, the spinner stays until a pull to refresh: a download that fails, and a request dropped because there is no
  navigation controller. It stays for good for an obsolete track on the phone whose source can't send it again, as the
  refresh keeps it.

---

## HealthKit Integration

**Files:** `ConnectStats/src/GCHealthKit*.{h,m}`

### Native API Access

Uses Apple's HKHealthStore directly:

```objc
// Request authorization
HKHealthStore *store = [GCAppGlobal healthKitStore];
[store requestAuthorizationToShareTypes:nil
                             readTypes:workoutTypes
                            completion:...];
```

### Request Classes

**GCHealthKitActivityRequest** - Fetch workouts:
```objc
// Query HKWorkout objects
// Convert to GCActivity via GCHealthKitActivityParser
```

### Activity Conversion

HealthKit workouts mapped to ConnectStats model:
```objc
// GCActivity+Import
- (instancetype)initWithId:(NSString*)aId
          andHealthKitWorkout:(HKWorkout*)workout
                  withSamples:(NSArray*)samples;
```

---

## Sync Status Tracking

**File:** `GCService.{h,m}`

### Database Table

```sql
CREATE TABLE gc_activities_sync (
    activityId TEXT,
    date REAL,
    service INTEGER
);
```

### Service Enumeration

```objc
typedef NS_ENUM(NSUInteger, gcService) {
    gcServiceGarmin = 0,
    gcServiceStrava = 1,
    gcServiceHealthStore = 2,
    gcServiceConnectStats = 3,
    gcServiceEnd
};
```

### Sync Recording

```objc
// Record sync timestamp
[GCService recordSync:activityId forService:gcServiceGarmin];

// Query last sync
NSDate *lastSync = [GCService lastSync:activityId forService:gcServiceStrava];
```

---

## Background Sync

**Files:** `GCBackgroundSync.swift` (`GCBackgroundSync`, `GCNotificationRouter`), `GCConnectStatsRequestBackgroundSearch.swift`, `GCConnectStatsRequestRegisterNotifications.swift`, `GCAppDelegate+Swift.m`. Server side: `designs/notifications.md` in connectstats_server.

The server pushes one alert per new activity once its FIT file is saved, with `content-available: 1` and the server `activity_id`. The alert always shows; the background import is best effort, and the refresh on open catches up whatever it missed.

### Entry points

| Entry | When | What |
|---|---|---|
| `didReceiveRemoteNotification:fetchCompletionHandler:` | push, app suspended or terminated by the system (never after a force quit, nor with Background App Refresh or Low Power Mode off) | `GCBackgroundSync.handleRemoteNotification` |
| `BGAppRefreshTask` `net.ro-z.connectstats.refresh` | scheduled when the scene goes to the background (earliest in 2 h), run when iOS decides | same sync |
| `handleEventsForBackgroundURLSession` | a background FIT download finished while the app was not running | iOS relaunches the app, the session delegate imports the file |
| refresh on open | every foreground | the usual `servicesSearch` (unchanged) |

### Sync

1. Only when ConnectStats is enabled, signed in and its first full sync is done (`canSync`).
2. Start the organizer's summary load if it has not started (`ensureSummaryLoaded`): after a launch in the background no scene becomes active, so nothing else loads it. Then wait for it (polls `fullyLoaded`, at most 15 s). Summary is enough, details are not needed (`GCTestsParsing` covers this case). The FIT import after a relaunch for the background session does the same.
3. `servicesBackgroundUpdate` queues `GCConnectStatsRequestBackgroundSearch` in download and process mode: it registers the new activities in the database. With a stored sync cursor it is one `after_activity_id` request (see [Activity sync cursor](#activity-sync-cursor)), else offset paging.
4. New activities get their FIT downloaded on a background `URLSession` (`GCConnectStatsRequestBackgroundSearch.fitDownloader`, at most 5), so the download continues after the app is suspended. On completion the file is saved as `track_cs_<id>.fit` and parsed with `processParseData` under a `beginBackgroundTask`.
5. The completion handler is called once, when the web queue ends or after 25 s (iOS allows 30 s and throttles apps that overrun).
6. A foreground refresh that already set `GCWebConnect.notificationHandler` keeps it: the sync then ends on the 25 s timer. A FIT download answering anything but 200 with a real body (401 after an expired sign-in, 404 before the FIT is in) is logged as a warning and left to the normal load when the activity is opened. After an import the list is told (`kNotifyOrganizerListChanged`).

The state machine talks to the app through `GCBackgroundSyncHost` (`canSync`, organizer loaded, web queue handler, scheduling on the main queue), so `GCTestNotifications` drives it with a fake clock: finish once on end, error or deadline, waiting for the organizer, keeping a foreground handler, one sync at a time. `GCNotificationRouter` has the same kind of seams (`hasActivity`, `openActivity`, `now`) for the tap tests. CI compiles the tests (`build-for-testing`); they run on a Mac.

The earlier cache mode (`downloadAndCache` / `processCache`, used when the organizer was not loaded) is no longer used by the app: its cached data was never read back outside a debug action. The code stays for the parsing tests.

### Notifications in the app

- Tap on a push with `mcp` (`asks`, `connected`): opens [Connect Claude](#connect-claude).
- Tap (`GCNotificationRouter`): opens the activity for `activity_id` (`GCService.activityIdFromServiceId`), as soon as it is in the organizer (waits up to 60 s for the load or the refresh to bring it).
- In the foreground: banner, list and sound (only for users who granted sound: permission asked before this version was alert and badge only); the background sync runs as for any push.
- Badge: set by the server, cleared when the scene becomes active.
- Permission: asked when the user turns notifications on or signs in (`register(prompt: true)`), never at launch. At launch, an authorized app re-registers for its token.
- Turning notifications off sends the disabled state to the server at once.
- With the token, the app sends `notification_environment` (`sandbox` for builds with `GC_USE_SANDBOX_APN`, else `production`) and `notification_units` (`metric` / `imperial` from the unit setting, or the locale) on `notifications/register` and `validateuser`. Servers before connectstats_server PR 13 ignore them.
- Debug builds (`GC_USE_SANDBOX_APN`, Debug configuration, `aps-environment` development) register with the server they are signed in to, production included: they used to skip `notifications/register` against production and send it to the dev server instead, because the server only knew the production APNs host. Release and TestFlight builds get production tokens.
- The app keeps the token, environment and units the server last confirmed (`GCNotificationRegisteredSignature` in user defaults) and registers again when they differ: after a unit change, and at launch after an upgrade from a version that never sent them (`registerIfChanged`).

---

## Error Recovery Summary

| Service | Auth Error | Rate Limit | Network Error |
|---------|------------|------------|---------------|
| Garmin | Re-auth via SSO | Wait/retry | Retry later |
| Strava | Auto token refresh | Wait/retry | Retry later |
| ConnectStats | Web re-auth | Wait/retry | Retry later |
| HealthKit | Re-request permissions | N/A | Retry later |

---

## Multi-Service Duplicate Handling

When multiple services are configured (e.g., Garmin + Strava), the same activity may arrive from both. The duplicate system makes import **order-independent** — the result is the same regardless of which service syncs first.

**Key files:**
- `GCActivitiesOrganizer.m` → `checkIfActivityIsDuplicate:`
- `GCActivity+Import.m` → `updateWithActivity:newOnly:fromPreferred:verbose:`
- `GCActivitiesOrganizerListRegister.m` → `addToOrganizer:` (delete logic)

### Service Priority

`GCService.preferredOver:` defines priority: Garmin > ConnectStats > Strava > HealthKit. The "preferred" service's name and activity type always win.

### Duplicate Detection

`findDuplicate:` + `testForDuplicate:` check for:
- `gcDuplicateSynchronizedService` — same activity linked across services
- `gcDuplicateTimeOverlapping` — activities that overlap in time

Always checked, on import and when the list loads (no setting since #196). On load, duplicates are only left out of the list, not deleted from the database.

Duplicates are recorded in `gc_duplicate_activities` table and the `duplicateActivityIds` dictionary (maps duplicate → existing).

### Merge Rules (checkIfActivityIsDuplicate:)

When a duplicate is detected, the **first** activity to arrive stays in the organizer. The second is skipped but its data is merged:

| Incoming service | Action on existing activity |
|---|---|
| **Preferred** (e.g., Garmin after Strava) | `updateMissingFromActivity:fromPreferred:YES` — overwrites name, activity type, and fills missing summary fields |
| **Non-preferred** (e.g., Strava after Garmin) | `updateMissingFromActivity:` — fills only missing summary fields (name/type untouched) |

The `fromPreferred` flag controls whether name and type are updated in `newOnly` mode. Summary fields (distance, duration, speed, HR) always use fill-missing semantics regardless.

### Delete-Sync Rules

When a service syncs and an activity is missing from the response:
- **Same service**: activity is deleted (normal sync behavior)
- **Cross-service**: activity is **never** deleted — prevents a Garmin sync from removing Strava-only activities

### Gotchas

- The first activity to arrive keeps its `activityId` in the organizer. In Strava-first scenarios, activities have Strava IDs even after Garmin data is merged in.
- `updateMissingFromActivity:` (without `fromPreferred:`) defaults to `fromPreferred:NO` — preserves backward compatibility.
- The `connectstatsFromGarmin` special case allows ConnectStats-sourced activities to get names from Garmin even without the preferred flag.

---

## Known Issues & Considerations

### Garmin direct access (retired)

Direct Garmin access (SSO login and Garmin Connect requests) is no longer used: every Garmin
request is blocked by `CONFIG_GARMIN_KILL_SWITCH`, which defaults to true and is never cleared.
Garmin data reaches the app through the ConnectStats server. The remaining Garmin code is
scheduled for removal, see "Service modernization" in `swift-modernization.md`.

### Strava Rate Limits

Strava has strict rate limits. The app uses:
- 20 activities per page normally
- 120 per page during full reload (fewer requests)

### ConnectStats Server Dependency

FIT file access often requires the ConnectStats server. When unavailable, falls back to Garmin direct (if enabled).

### Token Storage

- Garmin: Session cookies (temporary)
- Strava: Keychain (OAuth tokens)
- ConnectStats: Config + Keychain (OAuth 1.0a secret, or `server_token` for OAuth 2.0 logins)
