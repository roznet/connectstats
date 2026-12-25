//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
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
import RZUtilsSwift

/// Fixture mode for the UI tests and the App Store screenshots (issue #152,
/// `designs/ui-testing.md`).
///
/// Launched with `CS_UITEST=1` and `CS_FIXTURE=<folder>`, a Debug build replaces its
/// Documents folder with the fixture (an `activities.db`, its `track_<id>.db` files and a
/// `settings.plist`) before anything reads it, and starts as if that data had always been
/// there, with no service calls and no permission prompts. The folder is a path on the Mac:
/// a simulator app can read it, so nothing is added to the app bundle.
///
/// A Release build never reads the environment: `isActive` is always false there.
@objc(GCUITestFixture)
final class UITestFixture: NSObject {

    static let activeKey = "CS_UITEST"
    static let folderKey = "CS_FIXTURE"
    /// Optional: a file of invented Garmin nights to add. Only the health tests ask for it, so the
    /// App Store screenshots stay as they are.
    static let healthKey = "CS_HEALTH"

    /// True only in a Debug build **on a simulator** launched by a UI test. Gates every
    /// network, login, notification and rating call made at startup. Never on a device:
    /// installing the fixture wipes Documents, and a developer's phone holds real data
    /// (review of PR 157). UI tests and screenshots only run on simulators.
    @objc static let isActive: Bool = {
        #if DEBUG && targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment[activeKey] == "1"
        #else
        return false
        #endif
    }()

    /// First thing in `didFinishLaunching`: install the fixture if the launch asks for it.
    /// A fixture that can't be installed stops the app: a UI test must never run on
    /// whatever data the simulator happened to have.
    @objc static func installIfRequested() {
        #if DEBUG
        guard isActive else { return }
        guard let path = ProcessInfo.processInfo.environment[folderKey], !path.isEmpty else {
            fatalError("\(activeKey)=1 without \(folderKey)")
        }
        let documents = URL(fileURLWithPath: RZFileOrganizer.writeableFilePath(nil))
        do {
            let days = try install(from: URL(fileURLWithPath: path), into: documents, now: Date(), calendar: Calendar.current)
            RZSLog.info("UI test fixture installed from \(path), dates moved by \(days) days")
            if let health = ProcessInfo.processInfo.environment[healthKey], !health.isEmpty {
                try installHealth(from: URL(fileURLWithPath: health), into: documents, now: Date(), timeZone: .current)
            }
        } catch {
            fatalError("UI test fixture \(path): \(error)")
        }
        #endif
    }
}

#if DEBUG
extension UITestFixture {

    enum FixtureError: Error {
        case missing(String)
        case database(String)
    }

    /// Replace everything in `documents` with the fixture files, then move the dates so the
    /// newest activity is today. Returns the number of days the dates moved.
    @discardableResult
    static func install(from source: URL, into documents: URL, now: Date, calendar: Calendar) throws -> Int {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.appendingPathComponent("activities.db").path) else {
            throw FixtureError.missing(source.appendingPathComponent("activities.db").path)
        }
        try fm.createDirectory(at: documents, withIntermediateDirectories: true)
        let existing = try fm.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil)
        if !existing.isEmpty {
            RZSLog.warning("UI test fixture: deleting \(existing.count) files in \(documents.path)")
        }
        for item in existing {
            try fm.removeItem(at: item)
        }
        for item in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
        where ["db", "plist"].contains(item.pathExtension) {
            try fm.copyItem(at: item, to: documents.appendingPathComponent(item.lastPathComponent))
        }
        return try shiftDates(in: documents, now: now, calendar: calendar)
    }

    /// Add the nights of an answer of `health_days`, moved by whole days so that the last one is
    /// today's. They belong to user 0, as the fixture is signed out.
    static func installHealth(from file: URL, into documents: URL, now: Date, timeZone: TimeZone) throws {
        guard var answer = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any],
              var days = answer["days"] as? [[String: Any]],
              let last = days.compactMap({ $0["date"] as? String }).max().flatMap(GarminHealthDate.noon),
              let today = GarminHealthDate.noon(GarminHealthDate.string(now, in: timeZone)) else {
            throw FixtureError.missing(file.path)
        }
        let delta = today.timeIntervalSince(last)
        for i in days.indices {
            days[i]["date"] = (days[i]["date"] as? String).flatMap { GarminHealthDate.adding(Int(delta / 86_400), to: $0) }
            for key in ["sleep_start_ts", "sleep_end_ts"] {
                days[i][key] = GarminHealthDay.number(days[i][key]).map { $0 + delta }
            }
        }
        answer["days"] = days
        guard let page = GarminHealthPage(answer: answer) else { throw FixtureError.missing("days in \(file.path)") }
        try GarminHealthDatabase(path: documents.appendingPathComponent("health_activities.db").path).store(page, userId: 0)
        if var detail = answer["detail"] as? [String: Any], var day = detail["day"] as? [String: Any] {
            // The curves of the last day
            let date = GarminHealthDate.string(now, in: timeZone)
            func moved(_ value: Any?) -> Any { GarminHealthDay.number(value).map { $0 + delta } ?? NSNull() }
            day["date"] = date
            for key in ["sleep_start_ts", "sleep_end_ts"] { day[key] = moved(day[key]) }
            detail["day"] = day
            for key in ["day_start_ts", "day_data_until_ts"] { detail[key] = moved(detail[key]) }
            detail["sleep_stages"] = (detail["sleep_stages"] as? [[String: Any]] ?? []).map {
                ["stage": $0["stage"] ?? "", "start_ts": moved($0["start_ts"]), "end_ts": moved($0["end_ts"])]
            }
            detail["body_battery"] = (detail["body_battery"] as? [[Any]] ?? []).map { [moved($0.first), $0.last ?? NSNull()] }
            let text = String(decoding: try JSONSerialization.data(withJSONObject: detail), as: UTF8.self)
            try GarminHealthDatabase(path: documents.appendingPathComponent("health_activities.db").path)
                .store(detail: text, date: date, userId: 0)
        }
    }

    /// Every date the fixture stores, as `(table, column)`, in `activities.db` and in each
    /// `track_<id>.db`. All are `REAL` seconds since 1970 (FMDB's date format).
    static let activityDateColumns = [("gc_activities", "BeginTimestamp")]
    static let trackDateColumns = [("gc_track", "Time"), ("gc_laps", "Time"), ("gc_track_extra", "Time"), ("gc_sets", "Time")]

    /// Number of whole days that moves the newest activity to the day of `now`, or to the
    /// day before when its time of day is still to come (an activity is never in the future).
    static func daysToShift(newest: Date, now: Date, calendar: Calendar) -> Int {
        let from = calendar.startOfDay(for: newest)
        let to = calendar.startOfDay(for: now)
        var days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        if let moved = calendar.date(byAdding: .day, value: days, to: newest), moved > now {
            days -= 1
        }
        return days
    }

    /// Move every stored date by whole days (`daysToShift`), so the list, "this week", the
    /// calendar and the stats always look current. Hours stay as recorded. Returns the days.
    @discardableResult
    static func shiftDates(in folder: URL, now: Date, calendar: Calendar) throws -> Int {
        let db = FMDatabase(path: folder.appendingPathComponent("activities.db").path)
        guard db.open() else { throw FixtureError.database("activities.db") }
        defer { db.close() }
        guard let res = db.executeQuery("SELECT MAX(BeginTimestamp) FROM gc_activities", withArgumentsIn: []) else {
            throw FixtureError.database("activities.db: \(db.lastErrorMessage())")
        }
        let newestSeconds = res.next() ? res.double(forColumnIndex: 0) : 0
        res.close()
        guard newestSeconds > 0 else { throw FixtureError.database("no activity in activities.db") }
        let newest = Date(timeIntervalSince1970: newestSeconds)
        let days = daysToShift(newest: newest, now: now, calendar: calendar)
        guard days != 0 else { return 0 }
        // A whole number of calendar days, measured on the newest activity (a DST change in
        // between moves older activities by an hour, which no screen shows).
        guard let moved = calendar.date(byAdding: .day, value: days, to: newest) else { return 0 }
        let delta = moved.timeIntervalSince(newest)

        // `table` and `column` come only from the static lists above, never from outside
        // input: that is why they can be put in the SQL text.
        func shift(_ db: FMDatabase, _ columns: [(String, String)]) throws {
            for (table, column) in columns where db.tableExists(table) {
                if !db.executeUpdate("UPDATE \(table) SET \(column) = \(column) + ?", withArgumentsIn: [delta]) {
                    throw FixtureError.database("\(table).\(column): \(db.lastErrorMessage())")
                }
            }
        }
        try shift(db, activityDateColumns)
        let fm = FileManager.default
        for item in try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where item.lastPathComponent.hasPrefix("track_") && item.pathExtension == "db" {
            let trackdb = FMDatabase(path: item.path)
            guard trackdb.open() else { throw FixtureError.database(item.lastPathComponent) }
            defer { trackdb.close() }
            try shift(trackdb, trackDateColumns)
        }
        return days
    }
}
#endif
