//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import XCTest
import RZUtils
@testable import ConnectStats

/// The Garmin download switch, and the settings removed in issue #196: a value stored by an
/// older version must not change anything, or whoever changed it would be stuck with it.
class GCTestSettingsDefaults: XCTestCase {

    private static let profileKeys: [(String, Bool)] = [
        (CONFIG_CONNECTSTATS_ENABLE, false), (CONFIG_GARMIN_ENABLE, false), (CONFIG_STRAVA_ENABLE, false),
        (CONFIG_HEALTHKIT_ENABLE, false), (CONFIG_DUPLICATE_CHECK_ON_IMPORT, true),
        (CONFIG_DUPLICATE_CHECK_ON_LOAD, true), (CONFIG_TODATE_LAST_ACTIVITY, true),
    ]
    private var savedProfile: [String: Bool] = [:]
    private var savedSource = 0
    private var savedGlobal: [String: Any] = [:]

    private var profile: GCAppProfiles { GCAppGlobal.profile() }

    override func setUp() {
        super.setUp()
        for (key, value) in Self.profileKeys {
            savedProfile[key] = profile.configGetBool(key, defaultValue: value)
        }
        savedSource = profile.configGetInt(CONFIG_GARMIN_LAST_SOURCE, defaultValue: Int(gcGarminDownloadSource.both.rawValue))
        savedGlobal = GCAppGlobal.settings() as? [String: Any] ?? [:]
    }

    override func tearDown() {
        for (key, value) in savedProfile {
            profile.configSet(key, boolVal: value)
        }
        profile.configSet(CONFIG_GARMIN_LAST_SOURCE, intVal: savedSource)
        GCAppGlobal.settings().setDictionary(savedGlobal)
        GCAppGlobal.saveSettings()
        super.tearDown()
    }

    // MARK: - Garmin download

    func testGarminDownloadSwitch() {
        GCModernServicesBridge.set(.garminDownload, on: true)
        XCTAssertTrue(GCModernServicesBridge.isOn(.garminDownload))
        XCTAssertTrue(profile.serviceEnabled(.connectStats))
        GCModernServicesBridge.set(.garminDownload, on: false)
        XCTAssertFalse(GCModernServicesBridge.isOn(.garminDownload), "off shows as off")
        XCTAssertFalse(profile.serviceEnabled(.connectStats))
        GCModernServicesBridge.set(.garminDownload, on: true)
        XCTAssertTrue(GCModernServicesBridge.isOn(.garminDownload), "and on again")
    }

    /// What turning the switch off left in profiles until 11.2, or an old user of the Garmin website.
    func testStoredConnectStatsOffGarminOn() {
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: false)
        profile.configSet(CONFIG_GARMIN_ENABLE, boolVal: true)
        profile.configSet(CONFIG_STRAVA_ENABLE, boolVal: false)
        profile.configSet(CONFIG_HEALTHKIT_ENABLE, boolVal: false)
        profile.configSet(CONFIG_GARMIN_LAST_SOURCE, intVal: Int(gcGarminDownloadSource.garminWeb.rawValue))
        XCTAssertFalse(GCModernServicesBridge.isOn(.garminDownload))
        XCTAssertFalse(profile.serviceIncomplete(.garmin), "no website credentials to ask for")
        XCTAssertTrue(profile.profileRequireSetup(), "nothing downloads")
        GCModernServicesBridge.set(.garminDownload, on: true)
        XCTAssertTrue(GCModernServicesBridge.isOn(.garminDownload), "the website as last source doesn't block it")
        XCTAssertTrue(profile.serviceEnabled(.connectStats))
        XCTAssertFalse(profile.profileRequireSetup())
    }

    // MARK: - Duplicates

    private func run(_ id: String, minutesLater: Double = 0) -> GCActivity {
        let act = GCActivity()
        act.activityId = id
        act.activityName = "Invented run"
        act.location = "Nowhere"
        act.date = Date(timeIntervalSince1970: 1_790_000_000 + minutesLater * 60)
        act.changeActivityType(GCActivityType.running())
        var values: [GCField: GCActivitySummaryValue] = [:]
        for (flag, unit, value) in [(gcFieldFlag.sumDistance, GCUnit.meter(), 10_000.0),
                                    (.sumDuration, GCUnit.second(), 3_000.0),
                                    (.weightedMeanSpeed, GCUnit.mps(), 10.0 / 3.0)] {
            let field = GCField(for: flag, andActivityType: act.activityType)!
            values[field] = GCActivitySummaryValue(for: field, value: GCNumberWithUnit(unit: unit, andValue: value))
        }
        act.updateSummaryData(values)
        return act
    }

    /// Checked on import whatever was stored: by the switch (profile) or, before it, app wide.
    func testDuplicatesAlwaysCheckedOnImport() {
        profile.configSet(CONFIG_DUPLICATE_CHECK_ON_IMPORT, boolVal: false)
        GCAppGlobal.configSet(CONFIG_DUPLICATE_CHECK_ON_IMPORT, boolVal: false)
        let organizer = GCActivitiesOrganizer()
        XCTAssertTrue(organizer.registerActivity(run("__connectstats__1"), forActivityId: "__connectstats__1"))
        XCTAssertFalse(organizer.registerActivity(run("__strava__1", minutesLater: 1), forActivityId: "__strava__1"))
        XCTAssertEqual(organizer.countOfActivities(), 1)
    }

    /// And when the list loads: both are in the db, one shows.
    func testDuplicatesAlwaysHiddenOnLoad() throws {
        profile.configSet(CONFIG_DUPLICATE_CHECK_ON_LOAD, boolVal: false)
        let db = FMDatabase(path: nil)
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        run("__connectstats__1").save(toDb: db)
        run("__strava__1", minutesLater: 1).save(toDb: db)
        let rows = try XCTUnwrap(db.executeQuery("SELECT COUNT(*) FROM gc_activities", withArgumentsIn: []))
        XCTAssertTrue(rows.next())
        XCTAssertEqual(rows.int(forColumnIndex: 0), 2)
        rows.close()
        XCTAssertEqual(GCActivitiesOrganizer(testModeWithDb: db).countOfActivities(), 1)
    }

    // MARK: - Refresh at startup

    /// Always on, but never the Garmin login page by itself at start.
    func testRefreshAtStartupNeedsNoSignIn() {
        let signedIn = profile.serviceSuccess(.connectStats)
        let stravaSignedIn = profile.serviceSuccess(.strava)
        defer {
            profile.serviceSuccess(.connectStats, set: signedIn)
            profile.serviceSuccess(.strava, set: stravaSignedIn)
        }
        for key in [CONFIG_CONNECTSTATS_ENABLE, CONFIG_STRAVA_ENABLE, CONFIG_HEALTHKIT_ENABLE] {
            profile.configSet(key, boolVal: false)
        }
        XCTAssertFalse(profile.canRefreshWithoutSignIn(), "no service")
        profile.configSet(CONFIG_STRAVA_ENABLE, boolVal: true)
        profile.serviceSuccess(.strava, set: false)
        XCTAssertFalse(profile.canRefreshWithoutSignIn(), "would show an alert at each launch")
        profile.serviceSuccess(.strava, set: true)
        XCTAssertTrue(profile.canRefreshWithoutSignIn())
        profile.configSet(CONFIG_CONNECTSTATS_ENABLE, boolVal: true)
        profile.serviceSuccess(.connectStats, set: false)
        XCTAssertFalse(profile.canRefreshWithoutSignIn(), "would open the login")
        profile.serviceSuccess(.connectStats, set: true)
        XCTAssertTrue(profile.canRefreshWithoutSignIn())
    }

    // MARK: - Removed settings

    func testPeriodIsCalendar() {
        GCAppGlobal.configSet(CONFIG_PERIOD_TYPE, intVal: Int(gcPeriodType.rolling.rawValue))
        let config = GCStatsCalendarAggregationConfig.globalConfig(for: .month)
        XCTAssertEqual(config.periodType, .calendar)
        XCTAssertNil(config.referenceDate)
    }

    func testToDateStopsAtLastActivity() {
        profile.configSet(CONFIG_TODATE_LAST_ACTIVITY, boolVal: false)
        let config = GCStatsCalendarAggregationConfig.globalConfig(for: .month)
        config.periodType = .toDate
        XCTAssertEqual(config.cutOff, GCAppGlobal.organizer().lastActivity()?.date)
    }

    /// The switches are gone, the limits stay.
    func testBadValuesAlwaysFiltered() throws {
        for key in [CONFIG_FILTER_BAD_VALUES, CONFIG_FILTER_BAD_ACCEL] {
            GCAppGlobal.configSet(key, boolVal: false)
        }
        GCAppGlobal.configSet(CONFIG_FILTER_SPEED_BELOW, doubleVal: 2.25)
        GCAppGlobal.configSet(CONFIG_FILTER_POWER_ABOVE, doubleVal: 750)
        let act = run("__connectstats__1")
        let speed = try XCTUnwrap(GCField(for: .weightedMeanSpeed, andActivityType: act.activityType))
        let power = try XCTUnwrap(GCField(for: .power, andActivityType: act.activityType))
        let filters = GCActivitySettings.defaults(for: act).serieFilters
        let speedFilter = try XCTUnwrap(filters[speed])
        XCTAssertTrue(speedFilter.filterMinValue)
        XCTAssertTrue(speedFilter.filterHighAcceleration)
        XCTAssertEqual(speedFilter.minValue, 2.25)
        XCTAssertEqual(filters[power]?.maxValue, 750)
        XCTAssertEqual(GCActivitiesOrganizer().standardFilter(for: speed)?.minValue, 2.25, "stats use the same limit")
    }

    /// 100 s at 5 m/s, a 100 s stop, 100 s at 5 m/s: 1000 m in 300 s, not in 200 s of moving time.
    func testCalculatedLapsUseActualTime() throws {
        GCAppGlobal.configSet(CONFIG_USE_MOVING_ELAPSED, boolVal: true)
        let act = run("__connectstats__1")
        let start = act.date
        let distance = try XCTUnwrap(GCField(for: .sumDistance, andActivityType: act.activityType))
        let nowhere = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        var points: [GCTrackPoint] = []
        // From 1 m: a distance of 0 is no distance for a track point
        for t in Array(stride(from: 0.0, through: 100, by: 5)) + Array(stride(from: 200.0, through: 300, by: 5)) {
            let meters = 1 + 5 * (t <= 100 ? t : t - 100)
            let value: GCActivitySummaryValue = GCActivitySummaryValue(for: distance, value: GCNumberWithUnit(unit: GCUnit.meter(), andValue: meters))
            points.append(try XCTUnwrap(GCTrackPoint(coordinate2D: nowhere, at: start.addingTimeInterval(t),
                                                     for: [distance: value], in: act)))
        }
        act.trackpoints = points
        let laps = try XCTUnwrap(act.calculatedLap(for: 10_000, match: act.matchDistanceBlockGreater(), inLap: 0))
        XCTAssertEqual(laps.count, 1)
        XCTAssertEqual(laps[0].elapsed, 300, accuracy: 1e-6)
        XCTAssertEqual(laps[0].distanceMeters, 1_000, accuracy: 1e-6)
        XCTAssertEqual(laps[0].speed, 1_000.0 / 300, accuracy: 1e-6)
    }

    /// A field name language chosen before applies in debug mode only.
    func testFieldNamesOnlyInDebugMode() throws {
        let debug = GCModernSettingsBridge.isOn(.debugMode)
        defer {
            GCAppGlobal.settings().setDictionary(savedGlobal)
            GCModernSettingsBridge.set(.debugMode, on: debug)
            GCAppGlobal.setupFieldCache()
        }
        let field = try XCTUnwrap(GCField(for: .sumDistance, andActivityType: GC_TYPE_RUNNING))

        GCModernSettingsBridge.set(.debugMode, on: false)
        GCAppGlobal.configSet(CONFIG_LANGUAGE_SETTING, intVal: 0)
        GCAppGlobal.setupFieldCache()
        let standard = field.displayName()

        // A language whose name for the field isn't the one shown now
        GCModernSettingsBridge.set(.debugMode, on: true)
        let other = (Int(gcLanguageSetting.predefinedStart.rawValue)..<GCModernSettingsBridge.choices(for: .language).count).first {
            GCModernSettingsBridge.select($0, for: .language)
            return field.displayName() != standard
        }
        let stored = try XCTUnwrap(other)
        GCModernSettingsBridge.set(.debugMode, on: false)
        XCTAssertEqual(GCAppGlobal.configGetInt(CONFIG_LANGUAGE_SETTING, defaultValue: 0), stored)
        XCTAssertEqual(field.displayName(), standard, "stored, not in debug mode")
        GCModernSettingsBridge.set(.debugMode, on: true)
        XCTAssertNotEqual(field.displayName(), standard)
        GCModernSettingsBridge.set(.debugMode, on: false)
        XCTAssertEqual(field.displayName(), standard, "and back")
    }

    // MARK: - Bug report

    func testBugReportContent() throws {
        let with = try XCTUnwrap(GCModernSettingsBridge.bugReportController(includingActivities: true, errorFiles: false) as? GCSettingsBugReportViewController)
        XCTAssertTrue(with.includeActivityFiles)
        XCTAssertTrue(with.includeErrorFiles)
        GCAppGlobal.configSet("config_bug_include_data_v2", boolVal: true)
        let without = try XCTUnwrap(GCModernSettingsBridge.bugReportController(includingActivities: false, errorFiles: false) as? GCSettingsBugReportViewController)
        XCTAssertFalse(without.includeActivityFiles, "a stored choice doesn't add them")
        XCTAssertFalse(without.includeErrorFiles)
    }
}
