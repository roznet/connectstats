//  MIT License
//
//  Created on 26/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import RZUtils

/// The strength activities of a period and the sets known for them. A value: the reading fills it one
/// activity after the other.
struct StrengthPeriod {
    /// Newest first, as the organizer has them.
    let activities: [GCActivity]
    /// By activity id. An activity without sets has an empty list, one that wasn't read has no entry.
    private(set) var sets: [String: [StrengthSetMessage]]

    var unread: [GCActivity] { activities.filter { sets[$0.activityId] == nil } }

    /// In the order they were done.
    var sessions: [StrengthSession] {
        activities.reversed().compactMap { sets[$0.activityId].map { StrengthSession(messages: $0) } }
    }

    mutating func add(_ messages: [StrengthSetMessage], for activity: GCActivity) {
        sets[activity.activityId] = messages
    }

    /// Whether the stats are of strength: on that type, or on fitness, which it belongs to.
    static func applies(to controls: StatsControls) -> Bool {
        controls.typeKey == GCActivity.strengthTypeKey || (controls.typeKey == GC_TYPE_FITNESS && controls.matchPrimaryType)
    }

    /// The strength activities of the current week, month or year, the ones the header counts.
    static func activities(_ request: StatsSource.Request) -> [GCActivity] {
        guard applies(to: request.controls),
              let interval = request.calendar.dateInterval(of: request.controls.calendarComponent, for: request.now) else { return [] }
        let mode = StatsSource.ignoreMode(request.controls.typeKey)
        return request.activities.filter {
            $0.activityTypeDetail.key == GCActivity.strengthTypeKey
                && $0.date >= interval.start && $0.date < interval.end && $0.date <= request.now && !$0.ignore(forStats: mode)
        }
    }

    /// With the sets saved in the main database, on its thread.
    init(activities: [GCActivity], db: FMDatabase?) {
        self.activities = activities
        self.sets = db.map { StrengthPeriod.saved(for: Set(activities.map(\.activityId)), db: $0) } ?? [:]
    }

    // MARK: Main database

    /// `gc_activities_strength_sets`: the raw sets, never what follows from them. A better rule or table
    /// of muscles then also applies to the past.
    static func saved(for ids: Set<String>, db: FMDatabase) -> [String: [StrengthSetMessage]] {
        guard !ids.isEmpty, db.tableExists("gc_activities_strength_sets"),
              let result = db.executeQuery("SELECT activityId, sets FROM gc_activities_strength_sets WHERE activityId IN ("
                                           + ids.map { _ in "?" }.joined(separator: ",") + ")", withArgumentsIn: Array(ids)) else { return [:] }
        defer { result.close() }
        var rv: [String: [StrengthSetMessage]] = [:]
        while result.next() {
            guard let id = result.string(forColumn: "activityId"), let text = result.string(forColumn: "sets"),
                  let rows = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: Any]] else { continue }
            rv[id] = rows.map { StrengthSetMessage(row: $0) }
        }
        return rv
    }

    static func save(_ messages: [StrengthSetMessage], for activity: GCActivity, db: FMDatabase) {
        GCActivity.saveStrengthSetRows(messages.map(\.row), forActivityId: activity.activityId, toMainDb: db)
    }
}
