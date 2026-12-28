//  MIT License
//
//  Created on 24/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import Foundation
import FitFileParser
import RZUtilsSwift

/// One `set` message of a FIT file: a set, or the rest between two. Raw, as in the file, which is
/// also how it is stored (`gc_sets`): what it means (skipped, which exercise) is decided when it
/// is read (`StrengthSession`), so a better rule also applies to the activities already saved.
struct StrengthSetMessage: Equatable {
    /// "active" or "rest".
    var setType: String?
    var start: Date?
    /// Seconds.
    var duration: Double?
    /// 0 is in some files, and isn't the same as missing.
    var repetitions: Double?
    /// kg. 0 when none was entered.
    var weight: Double?
    /// The unit the user works in: "kilogram", "pound".
    var weightUnit: String?
    /// Name of the category, several joined by "|" ("squat|squat|squat"), a slot can be empty.
    var category: String?
    /// Number of the exercise in its category, joined the same way.
    var categorySubtype: String?
    /// Step of the planned workout, `nil` in a free session.
    var workoutStep: Int?

    var isRest: Bool { setType == "rest" }
}

extension StrengthSetMessage {

    /// Needs a file parsed with `.generic`: `.fast` keeps almost nothing of a `set` message.
    init(message: FitMessage) {
        func number(_ key: String) -> Double? {
            let field = message.interpretedField(key: key)
            return field?.valueUnit?.value ?? field?.value
        }
        func text(_ key: String) -> String? {
            // An array of one element comes as a plain number
            message.interpretedField(key: key)?.name ?? number(key).map { String(Int($0)) }
        }
        setType = text("set_type")
        start = message.time(field: "start_time")
        duration = number("duration")
        repetitions = number("repetitions")
        weight = number("weight")
        weightUnit = text("weight_display_unit")
        category = text("category")
        categorySubtype = text("category_subtype")
        workoutStep = number("wkt_step_index_value").map { Int($0) }
    }

    /// Keys are the columns of `gc_sets` (`GCActivity.strengthSetColumns`).
    init(row: [String: Any]) {
        func number(_ key: String) -> Double? { (row[key] as? NSNumber)?.doubleValue }
        setType = row["setType"] as? String
        start = number("Time").map { Date(timeIntervalSince1970: $0) }
        duration = number("duration")
        repetitions = number("repetitions")
        weight = number("weight")
        weightUnit = row["weightUnit"] as? String
        category = row["category"] as? String
        categorySubtype = row["categorySubtype"] as? String
        workoutStep = (row["workoutStep"] as? NSNumber)?.intValue
    }

    var row: [String: Any] {
        var rv: [String: Any] = [:]
        rv["Time"] = start?.timeIntervalSince1970
        rv["duration"] = duration
        rv["setType"] = setType
        rv["repetitions"] = repetitions
        rv["weight"] = weight
        rv["weightUnit"] = weightUnit
        rv["category"] = category
        rv["categorySubtype"] = categorySubtype
        rv["workoutStep"] = workoutStep
        return rv
    }
}

extension GCActivity {

    /// Not `GCActivityType.strength_training()`: its key is misspelt ("stength_training"), and
    /// activities from the services and from FIT files have this one.
    static let strengthTypeKey = "strength_training"

    /// `nil`: no FIT file was read for sets. Empty: one was, and has none.
    var strengthSetMessages: [StrengthSetMessage]? {
        get { strengthSetRows?.map { StrengthSetMessage(row: $0) } }
        set { strengthSetRows = newValue.map { $0.map(\.row) } }
    }

    /// Reads the sets of a file `init(withId:fitFile:startTime:)` just read with `.fast`. Only a
    /// session of sport `training` is parsed again: `.fast` can drop the `set` messages
    /// altogether, so their absence says nothing, and other sports stay as fast as before.
    func readStrengthSets(fitFile: FitFile, data: Data, startTime: Date?) {
        if let messages = StrengthSetMessage.messages(fitFile: fitFile, data: data, startTime: startTime) {
            strengthSetMessages = messages
        }
    }

    /// An activity saved before the app read sets: read them from its FIT file if it is still on
    /// the phone, and save them. Returns true if sets were read. Off the main thread.
    @discardableResult
    func readStrengthSetsFromCachedFile() -> Bool {
        guard strengthSetRows == nil, trackpointsReadyNoLoad(), let messages = strengthSetsInCachedFile() else { return false }
        strengthSetMessages = messages
        saveStrengthSets(toDb: trackdb)
        return true
    }

    /// Where the FIT file of the activity is on the phone, if it is. Only for ConnectStats activities: the
    /// file names hold the id of that service.
    func cachedFitFileNames() -> [String] {
        guard downloadMethod == .methodConnectStats else { return [] }
        var names = [GCConnectStatsRequestFitFile(activity: self).fitFileName]
        if let external = externalServiceActivityId {
            names.append("track_csalt_\(external).fit")
        }
        return names
    }

    /// The sets in the FIT file of the activity, `nil` when it isn't on the phone. Loads nothing in the
    /// activity.
    func strengthSetsInCachedFile() -> [StrengthSetMessage]? {
        guard activityTypeDetail.key == GCActivity.strengthTypeKey else { return nil }
        for name in cachedFitFileNames() {
            guard let path = RZFileOrganizer.writeableFilePathIfExists(name),
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)), data.count > 13 else { continue }
            let file = FitFile(data: data)
            var messages = StrengthSetMessage.messages(fitFile: file, data: data, startTime: parentId != nil ? date : nil)
            if messages == nil, !file.messages(forMessageType: FitMessageType.session).isEmpty {
                // Its sport isn't training: no sets, and no need to read it again each time
                messages = []
            }
            if let messages {
                RZSLog.info("\(activityId) read \(messages.count) sets and rests from \(name)")
                return messages
            }
        }
        return nil
    }

    /// The sets the phone has for this activity: in memory, in its track db, or in its FIT file. `nil`:
    /// none of them was read for sets. Loads nothing in the activity; off the main thread.
    func strengthSetsOnPhone() -> [StrengthSetMessage]? {
        if let messages = strengthSetMessages { return messages }
        let path = trackDbFileName
        if FileManager.default.fileExists(atPath: path) {
            // A connection of its own: the activity's may be in use on another thread
            let db = FMDatabase(path: path)
            if db.open() {
                defer { db.close() }
                if let rows = GCActivity.strengthSetRows(inDb: db) {
                    return rows.map { StrengthSetMessage(row: $0) }
                }
            }
        }
        return strengthSetsInCachedFile()
    }
}

extension StrengthSetMessage {

    /// The sets of a file read with `.fast`, `nil` when it isn't of sport `training`.
    static func messages(fitFile: FitFile, data: Data, startTime: Date?) -> [StrengthSetMessage]? {
        let sessions = fitFile.messages(forMessageType: FitMessageType.session)
        let isTraining = { (message: FitMessage) -> Bool in
            message.name(field: "sport") == "training" || message.name(field: "sub_sport") == "strength_training"
        }
        guard sessions.contains(where: isTraining) else { return nil }

        var interval: ClosedRange<Date>?
        if sessions.count > 1 {
            // Several sports in one file: the sets of the activity's own session. The parent, which
            // has no start time here, shows none.
            guard let startTime, let own = sessions.first(where: { $0.time(field: "start_time") == startTime }),
                  isTraining(own) else { return nil }
            let field = own.interpretedField(key: "total_elapsed_time")
            guard let elapsed = field?.valueUnit?.value ?? field?.value else { return nil }
            interval = startTime...startTime.addingTimeInterval(max(0, elapsed))
        }
        return messages(in: FitFile(data: data, parsingType: .generic), during: interval)
    }

    /// The sets and rests of a `.generic` file in the order they were done.
    static func messages(in file: FitFile, during interval: ClosedRange<Date>?) -> [StrengthSetMessage] {
        let all = file.messages(forMessageType: FitMessageType.set).map { StrengthSetMessage(message: $0) }
        let own = all.filter { message in
            guard let interval else { return true }
            return message.start.map { interval.contains($0) } ?? false
        }
        // `timestamp` is the same on every set: only `start_time` orders them. It is in whole
        // seconds, so two can be equal: then the order of the file. Without one, only the file's.
        guard own.allSatisfy({ $0.start != nil }) else { return own }
        return own.enumerated()
            .sorted { ($0.element.start!, $0.offset) < ($1.element.start!, $1.offset) }
            .map(\.element)
    }
}
