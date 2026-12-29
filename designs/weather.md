# Weather

> Where an activity's weather comes from, what may be saved, and who is credited (issue #184)

## Sources

| Source (`GCWeather.source`) | How it arrives | Saved |
|---|---|---|
| `visualCrossing` | Our server, `json?table=weather` | Yes |
| `openMeteo` | Our server, converted to Visual Crossing's format (server issue 80) | Yes |
| `appleWeather` | WeatherKit, on the phone | **No** |
| `nil` | Dark Sky, or saved by an app that didn't record the source | Yes |

The JSON's provider key (`kGCWeatherProvider...`) is only the *format*. The source is the `source` field, read
inside `visualCrossing` or next to it, in any case and with or without separators. No field means Visual
Crossing, so the app works with a server from before or after issue 80. An unknown name is saved as
it is, credits nobody and logs a warning.

Rows without a source in the phone's database: `weatherType` 1 is the format, so it can also be Open-Meteo's,
saved by an older app. Only those from before 20 December 2026, when the server had nothing else, are credited to
Visual Crossing.

The Dark Sky parser stays until a count on production confirms no `weather` row needs it.

## Apple's weather is never saved

The Developer Program License Agreement, Attachment 8, 1.6, forbids storing Apple Weather Data "other than on a
temporary and limited basis". So it lives on the `GCActivity` in memory, and is asked again after the app quits.
`-[GCWeather saveToDb:forActivityId:]` skips `isTemporary` weather: the guard is there because
`fullSaveToDb:` saves whatever weather the activity has. Don't cache it on disk or send it to our server.

## `WeatherFallback` (`GCWeatherFallback.swift`)

Called by both detail screens when an activity is opened (`activityOpened`), and after a refresh.

1. Only if it has no complete weather, has a start position, and is since 1 August 2021 (start of Apple's hourly
   history).
2. Weather already in the database is put back (a refresh clears it in memory).
3. A ConnectStats activity asks **our server first**. With no track yet, `loadTrackPoints` already asks for both,
   except while the track is on hold because the server had none (`trackDownloadOnHold`): then the weather is asked here.
   Otherwise the fallback sends the request, only with a working login, so that it never opens a sign-in.
   FIT files downloaded in the background come without a weather request, so having a track doesn't mean that the
   server was asked.
4. Only a definite "none" from the server, for the activity still shown, leads to Apple. A failed request doesn't.
5. Other services (Strava, HealthKit) go straight to Apple.

"No weather" is remembered per source in `gc_activities_weather_none`, once the activity is a day old: before
that the server may still be working on it. Failures are never remembered.

The position sent to Apple is rounded to about 1 km. The hour used is the closest one, at most an hour away:
for a date before its history Apple may answer with the first hour it has.

## Credit

Required wherever the weather is shown: `WeatherCredit` gives the text and link. Apple's is its trademark (logo and
"Weather", not translated) with the link to its data sources. Shown on the weather card, the full map's wind badge,
the legacy weather cell (tap opens the link) and the services settings. The legacy map has no room for it, so it
doesn't show wind from Apple.

## Setup and tests

WeatherKit needs `com.apple.developer.weatherkit` in the entitlements, and WeatherKit ticked for the App ID in the
developer portal, under both *Capabilities* and *App Services*. Without it every request fails, which only logs a
warning.

`GCTestWeatherFallback` injects the server and Apple, so no test calls WeatherKit. The app that hosts the unit tests
can, for an activity already on the simulator: an "Apple weather failed" in a test log is that. The UI test fixture has no
fallback at all.
