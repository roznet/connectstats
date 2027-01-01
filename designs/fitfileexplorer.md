# FitFileExplorer

> macOS app: opens FIT files, and downloads the user's own from the ConnectStats server

## Intent

A viewer of what is inside a FIT file (messages, fields, graphs, map, CSV export), for people who want the
raw data. Since 3.6 (#165) it lists and downloads activities from the ConnectStats server, with the same
Garmin OAuth 2.0 login as ConnectStats. It no longer asks for a Garmin username and password.

Two parts that hardly know each other:

- **Document viewer**: `FITDocument` and its split view. Works on any `.fit` file, no login.
- **Download window**: the list, sign-in and downloads. A downloaded file opens as a document.

## Download window

| File (`FitFileExplorer/src/`) | Role |
|---|---|
| `FITDownloadManager` | Sign-in state, list refresh, file queue, status text. One per app, main thread |
| `ConnectStatsClient` | The requests: `status`, `search`, `file`. `ConnectStatsServer` says where |
| `ConnectStatsSummaryInterpreter` | One activity of a `search` answer to an `Activity` |
| `FITSettings` | `settings.json`, login storage (`ServerLoginStore`), one-time clean-up (`FITGarminCleanup`) |
| `ActivitiesOrganizer`, `Activity` | The list and its SQLite database |

Shared with ConnectStats, compiled in both apps: `GCGarminOAuth2Login.swift` (the PKCE flow; what depends
on the app's config is in `GCGarminLoginSetting.swift`, app only) and `GCConnectStatsServerFields` (keys of
the server's activity summary to fields and units, and the historical data flag). A new summary key goes
there, so that both apps get it.

### Files it writes

All in the app's own folder (sandbox container):

- `settings.json`: server, `token_id`, `cs_user_id`, current list database. No secret
- `activities_cs_<cs_user_id>.db`: the list, one per user
- `<activityId>.fit`: the downloads
- Keychain: the `server_token`, by server and `token_id`

## Choices

- **Files are asked for by `cs_activity_id`**, the server's id, never Garmin's `activityId`. `search` doesn't
  return `file_id`. An older summary has only `summaryId`, which then names the activity here.
- **Each refresh gets the whole list**, 100 at a time: an activity can arrive late whatever its date. One
  deleted on the server stays in the list.
- **Signing out is local.** The server's `user_disconnect` would end the user's Garmin link for the phone too.
  A 401 or 403 drops the login and asks to sign in again.
- **The old list survives until the first sign-in.** Upgrading from 3.5 deletes Garmin's username and password
  at the first launch, but shows the old list until then, and never deletes its database or the FIT files:
  the server may hold only the user's last 3 months.
- **Statistics of the Data tab** (`FITFitFileInterpret.statsForMessage`, also behind the totals of a multisport
  file on the iPhone): a `total_` field is summed, an `avg_` one is weighted by timer time, so that the laps give
  the session back. For records, distance is the sum of the differences. A lap belongs to the session it starts in.
- **Same reading of values as ConnectStats**: zero means missing unless the field allows it. Pace is always
  min/km, because a column has one unit.

## Gotchas

- **`FitFile` and its messages aren't thread safe**: they cache what they interpret. Use them on the main thread.
  `Activity` never changes, and `ActivitiesOrganizer` swaps its whole list under a lock: the worker builds it
  while the window reads it.
- **Sort keys that come from a dictionary** (columns, CSV, menus): its order is another one at each launch.
- **Units and field language are global**, so each window follows `kNotificationToolBarSettingsChanged`.
- **`file` answers 200 with an empty body** when the server has no file. The client also checks for `.FIT` in
  the header, so that an error page is never saved as a FIT file.
- **A short page isn't the last one**: `search` counts activities without a summary in the page, then leaves
  them out. The paging total decides.
- **Label names become SQL columns**, and `activityId` a file name: both come from the server and are
  checked in the interpreter. Don't pass new keys through without it.
- The callback on macOS uses the `callbackURLScheme:` initialiser: the newer one needs macOS 14.4, the app
  supports 13.
- Files are added to the target by hand, unlike a synchronized folder: check with `scripts/check_pbxproj.py`.

## Testing against a local server

There is no hosted dev server: use the Docker stack of connectstats_server. Debug builds only:

```bash
defaults write net.ro-z.FitFileExplorer ConnectStatsServerURL http://localhost:8080/prod
defaults write net.ro-z.FitFileExplorer ConnectStatsAuthorizeURL <page standing in for Garmin's>
```

The stand-in page redirects to `connectstats-oauth://oauth-callback/garmin?code=<code>&state=<state>`, with
the `state` it was given. The stack's mock accepts `code.<base64url of a user id>`. Delete both defaults
to go back to production; the logins and lists of the two are kept apart.

Unit tests (`FitFileExplorerTests/`) use invented answers, a mocked `URLSession` and secrets in memory.

## References

- [service-integrations.md](service-integrations.md): the login and the server, from the iOS app's side
- `designs/api-endpoints.md` in connectstats_server: the contract
