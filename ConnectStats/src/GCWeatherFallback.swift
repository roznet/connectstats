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

import Foundation
import CoreLocation
import RZUtils
import RZUtilsSwift
import WeatherKit

/// Weather for an opened activity that has none: asks our server first, then Apple's
/// WeatherKit on the phone.
///
/// Apple's weather is only kept in memory, never saved: the developer agreement
/// (Attachment 8, 1.6) forbids storing it other than temporarily. What is remembered in the
/// database (`gc_activities_weather_none`) is our own: that a source had no weather, so that
/// it isn't asked again at each opening. A failed request isn't remembered.
@MainActor
@objc(GCWeatherFallback)
final class WeatherFallback: NSObject {

    /// The weather at a place and time, `nil` when there is none. Throws when it can't tell.
    typealias LookUp = @MainActor (CLLocationCoordinate2D, Date) async throws -> GCWeather?

    @objc static let shared = WeatherFallback(
        askServer: { activity in
            // Only with a login that works: opening an activity must not ask to sign in.
            guard GCAppGlobal.profile().serviceSuccess(gcService.connectStats) else { return false }
            // Without it the request isn't queued, and no answer would ever come.
            guard GCAppGlobal.currentNavigationController() != nil else { return false }
            GCAppGlobal.web().connectStatsDownloadWeather(activity)
            return true
        },
        lookUp: { try await AppleWeather.weather(at: $0, date: $1) },
        notify: { GCAppGlobal.organizer().notify(for: $0) })

    /// Start of Apple's hourly history (documentation of `WeatherQuery.hourly(startDate:endDate:)`).
    nonisolated static let historyStart = Date(timeIntervalSince1970: 1_627_776_000) // 2021-08-01 UTC
    /// "No weather" is only remembered for good once the activity is this old: the server may
    /// still be working on a recent one.
    nonisolated static let settledAge: TimeInterval = 86_400
    /// A request to the server without an answer after this can be sent again.
    nonisolated static let serverTimeout: TimeInterval = 60

    private let askServer: (GCActivity) -> Bool
    private let lookUp: LookUp
    private let notify: (String) -> Void

    private var openedId: String?
    private var inFlight: Set<String> = []
    private var awaitingServer: [String: Date] = [:]
    /// Sources with no weather, as `source` + activity id: this session's, also for recent activities.
    private var noWeather: Set<String> = []

    init(askServer: @escaping (GCActivity) -> Bool, lookUp: @escaping LookUp, notify: @escaping (String) -> Void) {
        self.askServer = askServer
        self.lookUp = lookUp
        self.notify = notify
        super.init()
    }

    // MARK: - Events

    /// A detail screen shows this activity. Cheap to call again for the same one.
    @objc func activityOpened(_ activity: GCActivity) {
        openedId = activity.activityId
        // Without its track yet, `loadTrackPoints` asks the server for both, unless the server had no track (#176).
        if isFromServer(activity) && !activity.hasTrackDb() && !activity.trackDownloadOnHold() { return }
        step(activity)
    }

    /// A weather request was queued, from here or with the track.
    @objc func serverRequested(_ activity: GCActivity) {
        awaitingServer[activity.activityId] = Date()
    }

    /// - Parameter answered: false when the request failed, which says nothing on the weather.
    @objc func serverReplied(_ activity: GCActivity, answered: Bool, hasWeather: Bool) {
        let id: String = activity.activityId
        guard awaitingServer.removeValue(forKey: id) != nil, answered, !hasWeather else { return }
        remember(noWeatherFrom: GCWeatherFallbackSource.server, for: activity)
        if openedId == id {
            step(activity)
        }
    }

    // MARK: - Steps

    private func isFromServer(_ activity: GCActivity) -> Bool {
        activity.downloadMethod == .methodConnectStats
    }

    static func needsWeather(_ activity: GCActivity, now: Date = Date()) -> Bool {
        if let weather = activity.weather, weather.weatherCompleteForDisplay() { return false }
        let start = activity.beginCoordinate
        // 0 is how the app stores "no GPS"
        guard start.latitude != 0, start.longitude != 0, CLLocationCoordinate2DIsValid(start) else { return false }
        return activity.date >= historyStart && activity.date <= now
    }

    private func step(_ activity: GCActivity) {
        let id: String = activity.activityId
        guard WeatherFallback.needsWeather(activity), !inFlight.contains(id) else { return }
        if let asked = awaitingServer[id], Date().timeIntervalSince(asked) < WeatherFallback.serverTimeout { return }
        inFlight.insert(id)
        // The database belongs to the worker.
        GCAppGlobal.worker().async {
            let saved = WeatherFallback.saved(for: activity)
            Task { @MainActor in
                self.inFlight.remove(id)
                self.proceed(activity, savedWeather: saved.weather, savedNone: saved.none)
            }
        }
    }

    private func proceed(_ activity: GCActivity, savedWeather: GCWeather?, savedNone: Set<String>) {
        let id: String = activity.activityId
        guard WeatherFallback.needsWeather(activity) else { return }
        if let savedWeather, savedWeather.weatherCompleteForDisplay() {
            // Cleared by a refresh whose request then failed.
            activity.weather = savedWeather
            notify(id)
            return
        }
        func hasNone(_ source: String) -> Bool {
            savedNone.contains(source) || noWeather.contains(source + id)
        }
        if isFromServer(activity) && !hasNone(GCWeatherFallbackSource.server) {
            awaitingServer[id] = Date()
            if !askServer(activity) {
                awaitingServer[id] = nil
            }
            return
        }
        if !hasNone(GCWeatherFallbackSource.apple) {
            askApple(activity)
        }
    }

    private func askApple(_ activity: GCActivity) {
        let id: String = activity.activityId
        let start = activity.beginCoordinate
        let date: Date = activity.date
        // About 1 km: enough for the weather, without sending where someone lives.
        let place = CLLocationCoordinate2D(latitude: (start.latitude * 100).rounded() / 100,
                                           longitude: (start.longitude * 100).rounded() / 100)
        inFlight.insert(id)
        Task { @MainActor in
            defer { self.inFlight.remove(id) }
            do {
                if let weather = try await self.lookUp(place, date) {
                    // The server's, if it came meanwhile, is kept.
                    guard WeatherFallback.needsWeather(activity) else { return }
                    activity.weather = weather
                    self.notify(id)
                } else {
                    RZSLog.info("No Apple weather for \(id)")
                    self.remember(noWeatherFrom: GCWeatherFallbackSource.apple, for: activity)
                }
            } catch {
                RZSLog.warning("Apple weather failed for \(id): \(error)")
            }
        }
    }

    // MARK: - What is remembered

    private func remember(noWeatherFrom source: String, for activity: GCActivity) {
        let id: String = activity.activityId
        noWeather.insert(source + id)
        guard Date().timeIntervalSince(activity.date) > WeatherFallback.settledAge else { return }
        GCAppGlobal.worker().async {
            guard let db = activity.db else { return }
            if !db.executeUpdate("INSERT OR REPLACE INTO gc_activities_weather_none (activityId, source, asked) VALUES (?,?,?)",
                                 withArgumentsIn: [id, source, Date()]) {
                RZSLog.error("Failed to save no weather for \(id): \(db.lastErrorMessage())")
            }
        }
    }

    /// On the worker.
    nonisolated private static func saved(for activity: GCActivity) -> (weather: GCWeather?, none: Set<String>) {
        guard let db = activity.db else { return (nil, []) }
        let id: String = activity.activityId
        var weather: GCWeather?
        if let res = db.executeQuery("SELECT * FROM gc_activities_weather_detail WHERE activityId = ?", withArgumentsIn: [id]) {
            if res.next() {
                weather = GCWeather(resultSet: res)
            }
            res.close()
        }
        var none: Set<String> = []
        if let res = db.executeQuery("SELECT source FROM gc_activities_weather_none WHERE activityId = ?", withArgumentsIn: [id]) {
            while res.next() {
                if let source = res.string(forColumn: "source") {
                    none.insert(source)
                }
            }
            res.close()
        }
        return (weather, none)
    }
}

/// The values of `gc_activities_weather_none.source`.
enum GCWeatherFallbackSource {
    static let server = "connectstats"
    static let apple = "appleWeather"
}

/// The hourly weather of Apple's WeatherKit, as a `GCWeather`.
enum AppleWeather {

    @MainActor
    static func weather(at place: CLLocationCoordinate2D, date: Date) async throws -> GCWeather? {
        let hours = try await WeatherService.shared.weather(
            for: CLLocation(latitude: place.latitude, longitude: place.longitude),
            including: .hourly(startDate: date.addingTimeInterval(-3_600), endDate: date.addingTimeInterval(3_600)))
        let list = Array(hours)
        guard let index = nearest(list.map { $0.date }, to: date) else { return nil }
        let hour = list[index]
        return GCWeather.appleWeather(with: hour.date,
                                      type: weatherType(hour.condition),
                                      summary: hour.condition.description,
                                      celsius: hour.temperature.converted(to: .celsius).value,
                                      apparentCelsius: hour.apparentTemperature.converted(to: .celsius).value,
                                      humidityPercent: hour.humidity * 100,
                                      windKph: hour.wind.speed.converted(to: .kilometersPerHour).value,
                                      windDirection: hour.wind.direction.converted(to: .degrees).value,
                                      coordinate: place)
    }

    /// The hour closest to `date`, at most one hour away: before its history starts, Apple can
    /// answer with the first hour it has.
    static func nearest(_ dates: [Date], to date: Date) -> Int? {
        guard let index = dates.indices.min(by: {
            abs(dates[$0].timeIntervalSince(date)) < abs(dates[$1].timeIntervalSince(date))
        }), abs(dates[index].timeIntervalSince(date)) <= 3_600 else { return nil }
        return index
    }

    /// The app's weather types (`GCWeather.m`), which choose the icon.
    static func weatherType(_ condition: WeatherCondition) -> UInt {
        switch condition {
        case .clear, .hot, .frigid: return 100
        case .cloudy: return 101
        case .rain, .freezingRain: return 103
        case .foggy: return 105
        case .drizzle, .freezingDrizzle: return 106
        case .heavyRain: return 107
        case .sunShowers, .hail: return 202
        case .thunderstorms, .isolatedThunderstorms, .scatteredThunderstorms, .strongStorms,
             .tropicalStorm, .hurricane: return 203
        case .mostlyCloudy: return 300
        case .mostlyClear, .breezy, .windy: return 301
        case .snow, .heavySnow, .flurries, .sunFlurries, .blizzard, .blowingSnow, .sleet, .wintryMix: return 302
        case .partlyCloudy: return 303
        case .haze, .smoky, .blowingDust: return 305
        @unknown default: return 1 // shown, without an icon
        }
    }
}
