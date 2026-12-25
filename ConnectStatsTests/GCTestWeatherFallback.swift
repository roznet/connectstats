//  MIT License
//
//  Created on 24/12/2026 for ConnectStats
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
import CoreLocation
@testable import ConnectStats
import RZUtils

/// Weather of an opened activity that has none (issue #184): when the server and Apple are
/// asked, what is kept, and who is credited. Places, dates and weather are invented.
@MainActor
class GCTestWeatherFallback: XCTestCase {

    var db: FMDatabase!
    var fallback: WeatherFallback!
    var serverAsked = 0
    var appleAsked: [(CLLocationCoordinate2D, Date)] = []
    var notified: [String] = []
    /// What Apple answers.
    var appleAnswer: Result<GCWeather?, Error> = .success(nil)

    struct NoNetwork: Error {}

    override func setUp() async throws {
        try await super.setUp()
        RZFileOrganizer.removeEditableFile("test_weather_fallback.db")
        db = FMDatabase(path: RZFileOrganizer.writeableFilePath("test_weather_fallback.db"))
        db.open()
        GCActivitiesOrganizer.ensureDbStructure(db)
        serverAsked = 0
        appleAsked = []
        notified = []
        appleAnswer = .success(appleWeather())
        fallback = makeFallback()
    }

    override func tearDown() async throws {
        await settle()
        fallback = nil
        db.close()
        db = nil
        try await super.tearDown()
    }

    /// A new one stands for a new launch of the app: nothing in memory.
    func makeFallback() -> WeatherFallback {
        WeatherFallback(askServer: { [unowned self] _ in self.serverAsked += 1; return true },
                        lookUp: { [unowned self] place, date in
                            self.appleAsked.append((place, date))
                            return try self.appleAnswer.get()
                        },
                        notify: { [unowned self] in self.notified.append($0) })
    }

    func appleWeather() -> GCWeather {
        GCWeather.appleWeather(with: date("2023-05-01T08:00:00Z"), type: 101, summary: "Cloudy", celsius: 12,
                               apparentCelsius: 10, humidityPercent: 80, windKph: 18, windDirection: 270,
                               coordinate: CLLocationCoordinate2D(latitude: 46.52, longitude: 6.63))
    }

    func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    func activity(_ method: gcDownloadMethod = .methodConnectStats, date iso: String = "2023-05-01T08:10:00Z",
                  latitude: Double = 46.51678, longitude: Double = 6.62912) -> GCActivity {
        let act = GCActivity()
        act.activityId = "weather_test"
        act.date = date(iso)
        act.beginCoordinate = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        act.downloadMethod = method
        act.db = db
        act.trackdb = db // its track is already on the phone
        return act
    }

    /// The JSON of the server (`json.php`), in the only format it stores.
    func serverWeather(source: Any? = nil, inProvider: Bool = true, at seconds: Double = 1_682_928_000) -> [String: Any] {
        let values: [String: Any] = ["datetime": seconds * 1000, "temp": 11.5, "wspd": 9.0,
                                     "wdir": 180.0, "humidity": 70.0, "conditions": "Rain"]
        var provider: [String: Any] = ["location": ["values": [values]]]
        var rv: [String: Any] = [:]
        if let source, inProvider { provider["source"] = source }
        if let source, !inProvider { rv["source"] = source }
        rv["visualCrossing"] = provider
        return rv
    }

    /// Enough turns of the worker and main for every step queued so far.
    func settle() async {
        for _ in 0..<4 {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                GCAppGlobal.worker().async {
                    Task { @MainActor in continuation.resume() }
                }
            }
        }
    }

    func savedWeatherCount() -> Int {
        guard let res = db.executeQuery("SELECT COUNT(*) FROM gc_activities_weather_detail", withArgumentsIn: []) else { return -1 }
        defer { res.close() }
        return res.next() ? Int(res.int(forColumnIndex: 0)) : -1
    }

    // MARK: - Who is asked

    func testActivityWithServerWeatherAsksNobody() async {
        let act = activity()
        act.recordWeather(GCWeather(data: serverWeather()))
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(serverAsked, 0)
        XCTAssertTrue(appleAsked.isEmpty)
    }

    func testServerWithWeatherNeverAsksApple() async {
        let act = activity()
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(serverAsked, 1)
        act.recordWeather(GCWeather(data: serverWeather()))
        fallback.serverReplied(act, answered: true, hasWeather: true)
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(serverAsked, 1)
        XCTAssertTrue(appleAsked.isEmpty)
        XCTAssertEqual(act.weather?.source, kGCWeatherSourceVisualCrossing)
    }

    func testServerWithoutWeatherAsksAppleOnceAndShowsIt() async {
        let act = activity()
        fallback.activityOpened(act)
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(serverAsked, 1)
        XCTAssertTrue(appleAsked.isEmpty, "not before the server answered")
        fallback.serverReplied(act, answered: true, hasWeather: false)
        await settle()
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(serverAsked, 1)
        XCTAssertEqual(appleAsked.count, 1)
        XCTAssertEqual(act.weather?.source, kGCWeatherSourceApple)
        XCTAssertEqual(act.weather?.weatherTypeDesc, "Cloudy")
        XCTAssertEqual(notified, ["weather_test"])
    }

    func testApplePlaceIsRounded() async throws {
        fallback.activityOpened(activity(.methodStrava))
        await settle()
        let asked = try XCTUnwrap(appleAsked.first)
        XCTAssertEqual(asked.0.latitude, 46.52, accuracy: 1e-9)
        XCTAssertEqual(asked.0.longitude, 6.63, accuracy: 1e-9)
        XCTAssertEqual(asked.1, date("2023-05-01T08:10:00Z"))
    }

    func testOtherServicesAskAppleWithoutTheServer() async {
        let act = activity(.methodStrava)
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(serverAsked, 0)
        XCTAssertEqual(appleAsked.count, 1)
        XCTAssertEqual(act.weather?.source, kGCWeatherSourceApple)
    }

    func testNothingToAskBeforeAugust2021WithoutGPSOrInTheFuture() async {
        for method in [gcDownloadMethod.methodConnectStats, .methodStrava] {
            fallback.activityOpened(activity(method, date: "2021-07-31T23:59:59Z"))
            fallback.activityOpened(activity(method, latitude: 0, longitude: 0))
            fallback.activityOpened(activity(method, date: "2100-01-01T00:00:00Z"))
        }
        await settle()
        XCTAssertEqual(serverAsked, 0)
        XCTAssertTrue(appleAsked.isEmpty)
        XCTAssertTrue(WeatherFallback.needsWeather(activity(date: "2021-08-01T00:00:00Z")))
    }

    func testReplyForAnActivityNoLongerShownDoesNotAskApple() async {
        let act = activity()
        fallback.activityOpened(act)
        await settle()
        let other = activity(.methodStrava, latitude: 0, longitude: 0)
        other.activityId = "weather_other"
        fallback.activityOpened(other)
        fallback.serverReplied(act, answered: true, hasWeather: false)
        await settle()
        XCTAssertTrue(appleAsked.isEmpty)
    }

    // MARK: - What is remembered

    func testNoWeatherIsRememberedAcrossLaunches() async {
        appleAnswer = .success(nil)
        let act = activity()
        fallback.activityOpened(act)
        await settle()
        fallback.serverReplied(act, answered: true, hasWeather: false)
        await settle()
        XCTAssertEqual(appleAsked.count, 1)
        XCTAssertNil(act.weather)

        fallback = makeFallback()
        fallback.activityOpened(activity())
        await settle()
        XCTAssertEqual(serverAsked, 1)
        XCTAssertEqual(appleAsked.count, 1)
    }

    func testFailuresAreAskedAgain() async {
        appleAnswer = .failure(NoNetwork())
        let act = activity()
        fallback.activityOpened(act)
        await settle()
        fallback.serverReplied(act, answered: false, hasWeather: false)
        await settle()
        XCTAssertTrue(appleAsked.isEmpty, "a failed request doesn't say the server has none")
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(serverAsked, 2)
        fallback.serverReplied(act, answered: true, hasWeather: false)
        await settle()
        XCTAssertEqual(appleAsked.count, 1)
        appleAnswer = .success(appleWeather())
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(appleAsked.count, 2)
        XCTAssertEqual(act.weather?.source, kGCWeatherSourceApple)
    }

    /// The developer agreement forbids storing it (Attachment 8, 1.6).
    func testAppleWeatherIsNeverSaved() async {
        let act = activity(.methodStrava)
        fallback.activityOpened(act)
        await settle()
        XCTAssertNotNil(act.weather)
        act.recordWeather(appleWeather())
        act.weather?.save(toDb: db, forActivityId: act.activityId)
        XCTAssertEqual(savedWeatherCount(), 0)

        // Next launch: asked again
        fallback = makeFallback()
        fallback.activityOpened(activity(.methodStrava))
        await settle()
        XCTAssertEqual(appleAsked.count, 2)
    }

    func testWeatherSavedEarlierComesBackAfterARefresh() async {
        let act = activity()
        act.recordWeather(GCWeather(data: serverWeather()))
        act.weather = nil // what forceReloadTrackPoints does
        fallback.activityOpened(act)
        await settle()
        XCTAssertEqual(act.weather?.source, kGCWeatherSourceVisualCrossing)
        XCTAssertEqual(serverAsked, 0)
        XCTAssertTrue(appleAsked.isEmpty)
    }

    // MARK: - Server format and source

    func testServerWeatherParsesWithAndWithoutSource() throws {
        let cases: [(Any?, String?)] = [(nil, kGCWeatherSourceVisualCrossing),
                                        ("visualCrossing", kGCWeatherSourceVisualCrossing),
                                        ("visual-crossing", kGCWeatherSourceVisualCrossing),
                                        ("openMeteo", kGCWeatherSourceOpenMeteo),
                                        ("open-meteo", kGCWeatherSourceOpenMeteo),
                                        (NSNull(), kGCWeatherSourceVisualCrossing),
                                        ("someone new", "someone new")]
        for (source, expected) in cases {
            for inProvider in [true, false] {
                let weather: GCWeather = try XCTUnwrap(GCWeather(data: serverWeather(source: source, inProvider: inProvider)))
                XCTAssertTrue(weather.weatherCompleteForDisplay())
                XCTAssertEqual(weather.weatherTypeDesc, "Rain")
                XCTAssertEqual(weather.temperature.convert(to: GCUnit.celsius()).value, 11.5, accuracy: 1e-6)
                XCTAssertEqual(weather.source, expected, "\(String(describing: source))")
            }
        }
    }

    func testSourceIsSavedAndInferredForOlderRows() throws {
        let recent = date("2027-01-10T08:00:00Z").timeIntervalSince1970
        let rows: [(String, String?, Double)] = [("a", nil, 1_682_928_000), ("b", "openMeteo", recent),
                                                 ("c", "someone new", 1_682_928_000), ("d", nil, recent)]
        for (id, source, seconds) in rows {
            let weather: GCWeather = try XCTUnwrap(GCWeather(data: serverWeather(source: source, at: seconds)))
            weather.save(toDb: db, forActivityId: id)
        }
        // As saved before the column was added
        XCTAssertTrue(db.executeUpdate("UPDATE gc_activities_weather_detail SET weatherSource = NULL WHERE activityId IN ('a', 'd')", withArgumentsIn: []))
        var found: [String: String] = [:]
        let res = try XCTUnwrap(db.executeQuery("SELECT * FROM gc_activities_weather_detail", withArgumentsIn: []))
        while res.next() {
            let weather: GCWeather = try XCTUnwrap(GCWeather(resultSet: res))
            found[res.string(forColumn: "activityId") ?? ""] = weather.source
        }
        res.close()
        // d: an older app saved it when the server already had Open-Meteo, so it can't be told
        XCTAssertEqual(found, ["a": kGCWeatherSourceVisualCrossing, "b": kGCWeatherSourceOpenMeteo, "c": "someone new"])
        XCTAssertNil(WeatherCredit.credit(forSource: found["c"]), "a source this version doesn't know credits nobody")
    }

    func testSavedHumidityIsReadBack() throws {
        let saved: GCWeather = try XCTUnwrap(GCWeather(data: serverWeather()))
        saved.save(toDb: db, forActivityId: "a")
        saved.save(toDb: db, forActivityId: "b")
        XCTAssertTrue(db.executeUpdate("UPDATE gc_activities_weather_detail SET relativeHumidity = NULL WHERE activityId = 'b'", withArgumentsIn: []))
        var found: [String: GCNumberWithUnit?] = [:]
        let res = try XCTUnwrap(db.executeQuery("SELECT * FROM gc_activities_weather_detail", withArgumentsIn: []))
        while res.next() {
            let weather: GCWeather = try XCTUnwrap(GCWeather(resultSet: res))
            let humidity: GCNumberWithUnit? = weather.relativeHumidity
            found[res.string(forColumn: "activityId") ?? ""] = .some(humidity)
        }
        res.close()
        let humidity = try XCTUnwrap(found["a"] ?? nil)
        XCTAssertEqual(humidity.value, 70, accuracy: 1e-6)
        XCTAssertEqual(humidity.unit.key, "percent")
        XCTAssertEqual(found.count, 2)
        XCTAssertNil(found["b"] ?? nil, "missing isn't zero")
    }

    func testExistingDatabaseGetsTheNewColumn() throws {
        XCTAssertTrue(db.executeUpdate("DROP TABLE gc_activities_weather_detail", withArgumentsIn: []))
        XCTAssertTrue(db.executeUpdate("CREATE TABLE gc_activities_weather_detail (activityId TEXT PRIMARY KEY, weatherDate REAL, weatherType INT DEFAULT 0, weatherTypeDesc TEXT, temperature REAL, apparentTemperature REAL, relativeHumidity REAL, windDirection REAL, windSpeed REAL, windDirectionCompassPoint TEXT, weatherStationId TEXT, weatherStationName TEXT, latitude REAL, longitude REAL)", withArgumentsIn: []))
        XCTAssertTrue(db.executeUpdate("INSERT INTO gc_activities_weather_detail (activityId, weatherType) VALUES ('old', 1)", withArgumentsIn: []))
        GCWeather.ensureDbStructure(db)
        GCWeather.ensureDbStructure(db)
        XCTAssertTrue(db.columnExists("weatherSource", inTableWithName: "gc_activities_weather_detail"))
        XCTAssertEqual(savedWeatherCount(), 1)
    }

    func testOpenWeatherMapIsNoLongerRead() throws {
        let weather: GCWeather = try XCTUnwrap(GCWeather(data: ["openWeatherMap": ["current": ["temp": 20.0]]]))
        XCTAssertFalse(weather.weatherCompleteForDisplay())
    }

    // MARK: - Apple's hours and credits

    func testNearestHour() {
        let hours = ["2023-05-01T07:00:00Z", "2023-05-01T08:00:00Z", "2023-05-01T09:00:00Z"].map(date)
        XCTAssertEqual(AppleWeather.nearest(hours, to: date("2023-05-01T08:10:00Z")), 1)
        XCTAssertEqual(AppleWeather.nearest(hours, to: date("2023-05-01T08:40:00Z")), 2)
        XCTAssertNil(AppleWeather.nearest(hours, to: date("2023-05-02T08:00:00Z")), "another day's hour is not an answer")
        XCTAssertNil(AppleWeather.nearest([], to: date("2023-05-01T08:10:00Z")))
    }

    func testAppleWeatherUnits() {
        let weather = appleWeather()
        XCTAssertEqual(weather.temperature.convert(to: GCUnit.celsius()).value, 12, accuracy: 1e-6)
        XCTAssertEqual(weather.windSpeed.convert(to: GCUnit.kph()).value, 18, accuracy: 1e-6)
        XCTAssertEqual(weather.relativeHumidity.value, 80, accuracy: 1e-6)
        XCTAssertEqual(weather.windDirectionCompassPoint, "W")
        XCTAssertTrue(weather.weatherCompleteForDisplay())
    }

    func testCredits() {
        XCTAssertEqual(WeatherCredit.all.map { $0.source },
                       [kGCWeatherSourceVisualCrossing, kGCWeatherSourceOpenMeteo, kGCWeatherSourceApple])
        let apple = WeatherCredit.credit(forSource: kGCWeatherSourceApple)
        XCTAssertEqual(apple?.text.hasPrefix("\u{F8FF} Weather"), true)
        XCTAssertEqual(apple?.url.absoluteString, "https://weatherkit.apple.com/legal-attribution.html")
        XCTAssertNil(WeatherCredit.credit(forSource: nil), "not known: nobody is credited")
        XCTAssertFalse(WeatherCredit.summary.contains("DarkSky"))
    }
}
