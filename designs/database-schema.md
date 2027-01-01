# ConnectStats Database Schema

> SQLite persistence layer and data organization

## Database Architecture

ConnectStats uses these SQLite databases:

1. **Main Database** (`activities.db`) - Activity metadata, summaries, settings
2. **Track Database** (per-activity) - GPS trackpoints and laps
3. **Garmin Health Database** (`health_<main database>`, per profile) - Garmin's sleep and other daily values

```
┌─────────────────────────────────────┐
│         Main Database               │
│  ┌───────────────────────────────┐  │
│  │     gc_activities             │  │
│  │     gc_activities_values      │  │
│  │     gc_activities_meta        │  │
│  │     gc_activities_calculated  │  │
│  │     gc_activities_data        │  │
│  │     gc_activities_weather_*   │  │
│  │     gc_activities_sync        │  │
│  └───────────────────────────────┘  │
└─────────────────────────────────────┘

┌─────────────────────────────────────┐
│    Track Database (per activity)    │
│  ┌───────────────────────────────┐  │
│  │     gc_track                  │  │
│  │     gc_laps                   │  │
│  │     gc_laps_info              │  │
│  │     gc_track_extra_idx        │  │
│  │     gc_track_extra            │  │
│  └───────────────────────────────┘  │
└─────────────────────────────────────┘
```

---

## Main Database Tables

### gc_activities

Core activity metadata and summary values.

```sql
CREATE TABLE gc_activities (
    activityId TEXT PRIMARY KEY,
    activityName TEXT,
    activityType TEXT,              -- Deprecated, kept for compatibility
    activityTypeDetail TEXT,        -- Current type key (e.g., "running")
    BeginTimestamp REAL,            -- NSDate as Unix timestamp
    SumDistance REAL,               -- Total distance in meters
    SumDuration REAL,               -- Total duration in seconds
    WeightedMeanHeartRate REAL,
    WeightedMeanSpeed REAL,
    BeginLatitude REAL,
    BeginLongitude REAL,
    Location TEXT,                  -- Reverse geocoded location
    Flags INT,                      -- gcFieldFlag bitfield
    trackFlags INT,                 -- Available trackpoint fields
    garminSwimAlgorithm INT,
    downloadMethod INT,             -- gcDownloadMethod enum
    serviceStatus INT,              -- Download completion status
    trackEmptyDate REAL             -- When the server last had no track file, else NULL (migration 15)
);
```

`trackEmptyDate`: see "No track file on the server" in `service-integrations.md`. Loaded with the activity, as the list
and the screens read it on any thread; changed only with `markTrackEmptyAt:`.

### gc_activities_values

Custom summary field values beyond standard columns.

```sql
CREATE TABLE gc_activities_values (
    activityId TEXT,
    field TEXT,         -- Field key (e.g., "SumElapsedDuration")
    value REAL,
    uom TEXT,           -- Unit of measure
    FOREIGN KEY (activityId) REFERENCES gc_activities(activityId)
);

CREATE INDEX idx_activities_values_id ON gc_activities_values(activityId);
```

### gc_activities_meta

Arbitrary metadata (type, service info, etc.).

```sql
CREATE TABLE gc_activities_meta (
    activityId TEXT,
    field TEXT,         -- Metadata key (e.g., "activityType")
    display TEXT,       -- Human-readable value
    key TEXT,           -- Machine-readable value
    FOREIGN KEY (activityId) REFERENCES gc_activities(activityId)
);

CREATE INDEX idx_activities_meta_id ON gc_activities_meta(activityId);
```

### gc_activities_calculated

Computed/derived field values.

```sql
CREATE TABLE gc_activities_calculated (
    activityId TEXT,
    field TEXT,
    value REAL,
    uom TEXT,
    FOREIGN KEY (activityId) REFERENCES gc_activities(activityId)
);

CREATE INDEX idx_activities_calculated_id ON gc_activities_calculated(activityId);
```

### gc_activities_data

Serialized data blobs for complex structures.

```sql
CREATE TABLE gc_activities_data (
    activityId TEXT PRIMARY KEY,
    summaryData BLOB,   -- NSKeyedArchiver serialized summaryData dict
    metaData BLOB       -- NSKeyedArchiver serialized metaData dict
);
```

### gc_activities_weather_detail

Weather per activity (`GCWeather`, see `weather.md`). `gc_activities_weather` is an older key/value table, empty in
new databases.

```sql
CREATE TABLE gc_activities_weather_detail (
    activityId TEXT PRIMARY KEY,
    weatherDate REAL,
    weatherType INT DEFAULT 0,      -- 0: no usable weather, 1: Visual Crossing format, others choose an icon
    weatherTypeDesc TEXT,
    temperature REAL, apparentTemperature REAL, relativeHumidity REAL,
    windDirection REAL, windSpeed REAL, windDirectionCompassPoint TEXT,
    weatherStationId TEXT, weatherStationName TEXT,
    latitude REAL, longitude REAL,
    weatherSource TEXT              -- added for #184, NULL in older rows
);
```

### gc_activities_weather_none

Sources that had no weather for an activity, so they aren't asked again.

```sql
CREATE TABLE gc_activities_weather_none (
    activityId TEXT,
    source TEXT,        -- 'connectstats' or 'appleWeather'
    asked REAL,
    PRIMARY KEY (activityId, source)
);
```

### gc_activities_sync

Service sync tracking to prevent duplicate downloads.

```sql
CREATE TABLE gc_activities_sync (
    activityId TEXT,
    date REAL,          -- Last sync timestamp
    service INTEGER,    -- gcService enum value
    PRIMARY KEY (activityId, service)
);
```

### gc_activities_strength_sets

The sets of strength activities, copied from `gc_sets` of their track db, so that Stats reads a year without opening
every track db (#194).

```sql
CREATE TABLE gc_activities_strength_sets (activityId TEXT PRIMARY KEY, sets TEXT);  -- JSON array of the rows of gc_sets
```

- No row: not read yet. `[]`: read, has none. Raw rows, nothing derived: what they mean is decided when they are read.
  NaN and infinite numbers are left out, as missing (they aren't valid JSON).
- Written with every `gc_sets` (`copyStrengthSetsToMainDb`, dispatched to the worker, which owns this db), deleted with
  the activity. A track db that is purged or downloaded again keeps the row until the new sets replace it.
- No migration: created empty (`GCActivitiesOrganizer ensureDbStructure:`), filled by the Stats card
  (`ui-modern-foundation.md`, "Muscles worked").

### gc_activities_recompute_min

Activities whose `Min*` summary fields must be recomputed from their track once (#159: they
were saved as half the first sample). Migration 14 inserts every activity that exists at
upgrade time; a fresh db starts empty, and new activities never enter it.

```sql
CREATE TABLE gc_activities_recompute_min (activityId TEXT PRIMARY KEY);
```

When a queued activity's track loads (`loadTrackPointsFromDb:`, dispatched to the worker
that owns the main db) or is downloaded again (`updateWithTrackpoints:andLaps:`), its `Min*`
fields computed from trackpoints overwrite the saved ones, the activity is saved and its row
deleted (`recomputeMinFieldsFromTrackpointsIfPending`, `GCActivity+Database.m`).
- Per db, not an `isFirstTimeForFeature` flag: settings are app-wide, dbs are per profile.
- The db can't tell a service min from one computed here, so a queued activity loses a
  service-provided min in favour of the track's (which skips the last point and zeros).
  Accepted: the two should be close, and outside this one-off repair a min from the track
  is only stored when the service sent none.
- If the track was cleared before the repair block ran on the worker, the row stays queued
  for the next load.
- FitFileExplorer doesn't compile `GCActivity+Import.m`; it has no copy of this bug.
- Activities without a local track are never repaired until their track is loaded; rows
  for them stay in the table (harmless).

### gc_activities_recompute_multisport

Multisport activities whose totals must be read from their FIT file again, once (#244: the app saved a wrong distance,
duration and averages over Garmin's). Migration 16 inserts those of the ConnectStats service (`downloadMethod`) that
exist at upgrade time; a fresh db starts empty.

```sql
CREATE TABLE gc_activities_recompute_multisport (activityId TEXT PRIMARY KEY);
```

- All of them after the load at launch, not when they are opened: lists and statistics show the totals too
  (`recomputeMultisportTotals`, `GCActivity+MultisportTotals.swift`). One activity per block of the worker, and only the
  sessions of the file are read.
- File no longer on the phone: downloaded again, at most 15 per launch, and the row stays until the answer was read
  (`GCConnectStatsRequestFitFile`). "No file on the server" is an answer, an error isn't.
- Legs leave the queue unchanged: their totals come from their own session.
- Found by type. A file with several sessions for an activity of another type is missed, and logged when it is read.

---

## Track Database Tables

Each activity has its own track database file for GPS/sensor data.

### gc_track

Individual trackpoint data.

```sql
CREATE TABLE gc_track (
    Time REAL,              -- Unix timestamp
    LatitudeDegrees REAL,
    LongitudeDegrees REAL,
    DistanceMeters REAL,    -- Cumulative distance
    HeartRateBpm REAL,
    Speed REAL,
    Cadence REAL,
    Altitude REAL,
    Power REAL,
    VerticalOscillation REAL,
    GroundContactTime REAL,
    lap INTEGER,            -- Lap index
    elapsed REAL,           -- Seconds from activity start
    trackflags INTEGER      -- Available data bitfield
);

CREATE INDEX idx_track_time ON gc_track(Time);
CREATE INDEX idx_track_lap ON gc_track(lap);
```

### gc_laps

Lap summary data.

```sql
CREATE TABLE gc_laps (
    lap INTEGER PRIMARY KEY,
    Time REAL,
    LatitudeDegrees REAL,
    LongitudeDegrees REAL,
    DistanceMeters REAL,
    HeartRateBpm REAL,
    Speed REAL,
    Altitude REAL,
    Cadence REAL,
    Power REAL,
    VerticalOscillation REAL,
    GroundContactTime REAL,
    elapsed REAL,
    trackflags INTEGER
);
```

### gc_laps_info

Extra lap metadata.

```sql
CREATE TABLE gc_laps_info (
    lap INTEGER,
    field TEXT,
    value REAL,
    uom TEXT,
    PRIMARY KEY (lap, field)
);
```

### gc_sets

The `set` messages of a strength activity's FIT file, one row per set **or rest**, raw (#180).

```sql
CREATE TABLE gc_sets (
    idx INTEGER PRIMARY KEY,  -- order of start_time
    Time REAL, duration REAL,
    setType TEXT,             -- active, rest
    repetitions REAL, weight REAL, weightUnit TEXT,  -- kg; 0 = none entered
    category TEXT, categorySubtype TEXT,             -- "squat|squat|squat", "20|20|20"
    workoutStep INTEGER
);
```

- **Table absent = never read for sets; empty = read, has none.** So it is only created by a FIT
  import that looked for sets, and `createTrackDb:` neither creates nor drops it: a save made
  while the sets aren't in memory keeps them.
- No migration: `readStrengthSetsFromCachedFile` fills it when the modern detail opens an older
  strength activity whose `track_cs_<id>.fit` is still on the phone. Else pull to refresh.
- What the rows mean (skipped, which exercise) is decided when they are read, so a better rule
  needs no re-import.

### gc_track_extra_idx

Index for non-standard trackpoint fields.

```sql
CREATE TABLE gc_track_extra_idx (
    field TEXT PRIMARY KEY,
    idx INTEGER,        -- Column index in gc_track_extra
    uom TEXT
);
```

### gc_track_extra

Dynamic columns for extra trackpoint fields.

```sql
-- Table structure varies based on what fields are present
-- Columns added dynamically as col_0, col_1, col_2, etc.
CREATE TABLE gc_track_extra (
    Time REAL PRIMARY KEY,
    col_0 REAL,
    col_1 REAL,
    ...
);
```

---

## Garmin Health Database

`GarminHealthDatabase` (`src/GarminHealth/`). One file per profile, `GCAppProfiles.currentHealthDatabasePath`
(`health_activities.db`), deleted with the profile.

**Why not a table of `activities.db`:** a bug report uploads that file, and health isn't covered by what the
user agrees to there. A file of its own is also deleted at once when health is turned off, and isn't in the
phone's backup (the server sends it again).

| Table | |
|---|---|
| `gc_garmin_health_days` | `date` (`YYYY-MM-DD`, primary key, the day of waking up), `night`, `day_complete`, `sleep_quality`, then a `REAL` column per entry of `GarminHealthDay.numbers`, named as in the server's answer. NULL is "not measured", never 0 |
| `gc_garmin_health_info` | `key`, `value`: `user` (whose days these are), `cursor`, `data_since`, `watch_synced_until` |
| `gc_garmin_health_detail` | `date`, `answer`: the JSON of `health_day` for the last 60 days opened (`GarminHealthDatabase.keptDetails`), for reading them offline. Deleted when the day changes in a sync |

- Days, cursor and user are written in one transaction, so they can't disagree.
- Read with another user than `user`, it is empty; when another user logs in, it is deleted or replaced.
- Migration: missing columns are added when the file is opened. A new number is one line in
  `GarminHealthDay.numbers`. The server answers `reset` when its fields change, so old days get it too.

---

## Field Reference Database

**Location:** `ConnectStats/sqlite/`

Pre-built database with field definitions and translations.

### fields.db Tables

```sql
-- Field definitions
CREATE TABLE gc_fields (
    field TEXT PRIMARY KEY,
    activityType TEXT,
    fieldDisplayName TEXT,
    uom TEXT,
    fieldOrder INTEGER
);

-- Activity type definitions
CREATE TABLE gc_activity_types (
    key TEXT PRIMARY KEY,
    typeId INTEGER,
    parentKey TEXT,
    displayName TEXT
);

-- Translations (multiple tables per language)
CREATE TABLE gc_fields_en (...);
CREATE TABLE gc_fields_fr (...);
```

---

## Data Access Patterns

### Loading an Activity

```objc
// 1. Load from main table
GCActivity *activity = [GCActivity activityWithId:activityId andDb:db];

// 2. Load summary data (lazy)
[activity loadSummaryData];

// 3. Load trackpoints (on demand)
if ([activity trackpointsReadyOrLoad]) {
    // Trackpoints available
}
```

### Saving an Activity

```objc
// 1. Save to main database
[activity saveToDb:db];

// 2. Save trackpoints to track database
[activity saveTrackpointsAndLapsToDb:trackdb];
```

### Query Patterns

```objc
// All activities sorted by date
FMResultSet *rs = [db executeQuery:
    @"SELECT * FROM gc_activities ORDER BY BeginTimestamp DESC"];

// Activities with filter
FMResultSet *rs = [db executeQuery:
    @"SELECT * FROM gc_activities WHERE activityTypeDetail = ? ORDER BY BeginTimestamp DESC",
    @"running"];

// Summary value lookup
FMResultSet *rs = [db executeQuery:
    @"SELECT value, uom FROM gc_activities_values WHERE activityId = ? AND field = ?",
    activityId, fieldKey];
```

---

## Migration Strategy

### Schema Versioning

Check for column existence before adding:

```objc
+ (BOOL)ensureDbStructure:(FMDatabase*)db {
    if (![db columnExists:@"activityTypeDetail" inTableWithName:@"gc_activities"]) {
        RZEXECUTEUPDATE(db, @"ALTER TABLE gc_activities ADD COLUMN activityTypeDetail TEXT");
    }
    // ... more migrations
    return YES;
}
```

### Data Migration

When loading old records, convert deprecated fields:

```objc
// Convert activityType string to activityTypeDetail
if (self.activityTypeDetail == nil && self.activityType != nil) {
    self.activityTypeDetail = [GCActivityType activityTypeForKey:self.activityType];
}
```

---

## File Organization

```
App Documents/
├── activities.db           # Main database
├── health_activities.db    # Garmin's health days (not in bug reports, not backed up)
├── activities/
│   ├── {activityId}.db    # Track database per activity
│   └── ...
├── derived.db             # Derived statistics cache
└── health.db              # HealthKit data cache
```

---

## Performance Considerations

### Lazy Loading

- Summary data loaded on first access
- Trackpoints loaded only when needed
- Calculated tracks cached after first computation

### Indexes

Critical indexes for common queries:
- `activityId` - Primary key lookups
- `BeginTimestamp` - Date-sorted lists
- `activityTypeDetail` - Type filtering

### Batch Operations

For bulk imports:
```objc
[db beginTransaction];
// Multiple inserts/updates
[db commit];
```
