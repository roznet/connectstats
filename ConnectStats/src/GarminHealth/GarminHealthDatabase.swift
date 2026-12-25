//  MIT License
//
//  Created on 25/12/2026 for ConnectStats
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
import RZUtils
import RZUtilsSwift

/// The health days of one profile, in a database file of their own next to `activities.db`.
///
/// - **Not in `activities.db`**: a bug report uploads that one. Deleting the health data is
///   deleting the file, and it isn't backed up: the server sends it again.
/// - The cursor is in the same file, written in the transaction of its page, so that the two
///   can't disagree, also after a crash or a restored backup.
/// - It belongs to one user of the server. For any other one it is empty.
/// - Opened for each operation, on the caller's queue: no handle outlives a deleted profile.
struct GarminHealthDatabase {
    enum Failure: Error {
        case sql(String)
        /// The page continues from days that aren't there
        case notContinuing
    }

    let path: String

    // MARK: - Reading

    /// Newest first. Empty for another user than the one they were stored for
    func days(userId: Int) throws -> [GarminHealthDay] {
        try read(userId: userId) { db in
            var rv: [GarminHealthDay] = []
            let res = try db.executeQuery("SELECT * FROM gc_garmin_health_days ORDER BY date DESC", values: nil)
            defer { res.close() }
            while res.next() {
                guard let date = res.string(forColumn: "date") else { continue }
                var day = GarminHealthDay(date: date)
                day.night = res.string(forColumn: "night").flatMap(GarminHealthDay.Night.init(rawValue:))
                day.isComplete = res.bool(forColumn: "day_complete")
                day.sleepQuality = res.string(forColumn: "sleep_quality")
                for (name, path) in GarminHealthDay.numbers where !res.columnIsNull(name) {
                    day[keyPath: path] = res.double(forColumn: name)
                }
                rv.append(day)
            }
            return rv
        } ?? []
    }

    /// Where the next sync starts, `nil` for the first one
    func cursor(userId: Int) throws -> String? {
        try read(userId: userId) { try Self.info("cursor", db: $0) } ?? nil
    }

    private func read<T>(userId: Int, _ block: (FMDatabase) throws -> T) throws -> T? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        return try open { db in
            try Self.info("user", db: db) == String(userId) ? block(db) : nil
        }
    }

    /// The answer of `health_day` kept for a date
    func detail(_ date: String, userId: Int) throws -> GarminHealthDetail? {
        try read(userId: userId) { db -> GarminHealthDetail? in
            let res = try db.executeQuery("SELECT answer FROM gc_garmin_health_detail WHERE date = ?", values: [date])
            defer { res.close() }
            guard res.next(), let text = res.string(forColumnIndex: 0),
                  let answer = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return nil }
            return GarminHealthDetail(answer: answer)
        } ?? nil
    }

    // MARK: - Writing

    /// The last opened days are kept, for reading them offline
    static let keptDetails = 60

    /// Kept only beside the days of the same user.
    func store(detail answer: String, date: String, userId: Int) throws {
        _ = try read(userId: userId) { db in
            try db.executeUpdate("INSERT OR REPLACE INTO gc_garmin_health_detail (date, answer) VALUES (?,?)", values: [date, answer])
            try db.executeUpdate("DELETE FROM gc_garmin_health_detail WHERE rowid NOT IN (SELECT rowid FROM gc_garmin_health_detail ORDER BY rowid DESC LIMIT ?)",
                                 values: [Self.keptDetails])
        }
    }

    /// Store a page and its cursor, or nothing at all.
    func store(_ page: GarminHealthPage, userId: Int) throws {
        try open { db in
            guard db.beginTransaction() else { throw Failure.sql(db.lastErrorMessage()) }
            do {
                if !page.reset {
                    // Without a cursor of this user the server always answers with a reset
                    guard try Self.info("user", db: db) == String(userId) else { throw Failure.notContinuing }
                } else {
                    try db.executeUpdate("DELETE FROM gc_garmin_health_days", values: nil)
                    try db.executeUpdate("DELETE FROM gc_garmin_health_info", values: nil)
                    try db.executeUpdate("DELETE FROM gc_garmin_health_detail", values: nil)
                }
                for day in page.days {
                    try Self.insert(day, db: db)
                    // The curves changed with it
                    try db.executeUpdate("DELETE FROM gc_garmin_health_detail WHERE date = ?", values: [day.date])
                }
                for state in page.recent {
                    try db.executeUpdate("INSERT OR IGNORE INTO gc_garmin_health_days (date) VALUES (?)", values: [state.date])
                    try db.executeUpdate("UPDATE gc_garmin_health_days SET night = ?, day_complete = ? WHERE date = ?",
                                         values: [state.night?.rawValue ?? NSNull(), state.isComplete, state.date])
                }
                try Self.set("user", String(userId), db: db)
                try Self.set("cursor", page.cursor, db: db)
                try Self.set("data_since", page.dataSince, db: db)
                try Self.set("watch_synced_until", page.watchSyncedUntil.map { String($0) }, db: db)
                guard db.commit() else { throw Failure.sql(db.lastErrorMessage()) }
            } catch {
                db.rollback()
                throw error
            }
        }
        var url = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    /// Somebody else has logged in: what an earlier user left isn't kept, hidden or not
    func deleteIfNotOf(userId: Int) throws {
        guard FileManager.default.fileExists(atPath: path) else { return }
        if try open({ try Self.info("user", db: $0) }) != String(userId) {
            try delete()
        }
    }

    func delete() throws {
        for file in [path, path + "-journal"] where FileManager.default.fileExists(atPath: file) {
            try FileManager.default.removeItem(atPath: file)
        }
    }

    /// The whole day is replaced: a value that is gone must not stay
    private static func insert(_ day: GarminHealthDay, db: FMDatabase) throws {
        let names = ["date", "night", "day_complete", "sleep_quality"] + GarminHealthDay.numbers.map(\.name)
        let values: [Any] = [day.date, day.night?.rawValue ?? NSNull(), day.isComplete, day.sleepQuality ?? NSNull()]
            + GarminHealthDay.numbers.map { number -> Any in day[keyPath: number.path].map { $0 as Any } ?? NSNull() }
        // The names are the constants above, never from an answer
        let marks = names.map { _ in "?" }.joined(separator: ",")
        try db.executeUpdate("INSERT OR REPLACE INTO gc_garmin_health_days (\(names.joined(separator: ","))) VALUES (\(marks))",
                             values: values)
    }

    private static func info(_ key: String, db: FMDatabase) throws -> String? {
        let res = try db.executeQuery("SELECT value FROM gc_garmin_health_info WHERE key = ?", values: [key])
        defer { res.close() }
        return res.next() ? res.string(forColumnIndex: 0) : nil
    }

    private static func set(_ key: String, _ value: String?, db: FMDatabase) throws {
        try db.executeUpdate("INSERT OR REPLACE INTO gc_garmin_health_info (key, value) VALUES (?,?)", values: [key, value ?? NSNull()])
    }

    // MARK: - Structure

    private func open<T>(_ block: (FMDatabase) throws -> T) throws -> T {
        let db = FMDatabase(path: path)
        guard db.open() else { throw Failure.sql("can't open: \(db.lastErrorMessage())") }
        defer { db.close() }
        try Self.ensureStructure(db)
        return try block(db)
    }

    /// Creates the tables, and adds the columns a later version of the app knows.
    private static func ensureStructure(_ db: FMDatabase) throws {
        if !db.tableExists("gc_garmin_health_info") {
            try db.executeUpdate("CREATE TABLE gc_garmin_health_info (key TEXT PRIMARY KEY, value TEXT)", values: nil)
        }
        if !db.tableExists("gc_garmin_health_detail") {
            // AUTOINCREMENT: the ids are the order of opening, whatever was deleted
            try db.executeUpdate("CREATE TABLE gc_garmin_health_detail (id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT UNIQUE, answer TEXT)", values: nil)
        }
        if !db.tableExists("gc_garmin_health_days") {
            let columns = GarminHealthDay.numbers.map { "\($0.name) REAL" }.joined(separator: ", ")
            try db.executeUpdate("CREATE TABLE gc_garmin_health_days (date TEXT PRIMARY KEY, night TEXT, day_complete INTEGER, sleep_quality TEXT, \(columns))",
                                 values: nil)
            return
        }
        for (name, _) in GarminHealthDay.numbers where !db.columnExists(name, inTableWithName: "gc_garmin_health_days") {
            try db.executeUpdate("ALTER TABLE gc_garmin_health_days ADD COLUMN \(name) REAL", values: nil)
        }
    }
}
