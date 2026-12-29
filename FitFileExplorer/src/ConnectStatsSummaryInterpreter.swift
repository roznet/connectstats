//  MIT License
//
//  Created on 29/12/2026 for FitFileExplorer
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
import GenericJSON
import RZUtils

/// Reads one activity of the ConnectStats server's `search` answer: Garmin's activity summary, plus the
/// server's own ids. Same rules as `parseConnectStatsJson:` in ConnectStats, and the same table of
/// fields (`GCConnectStatsServerFields`), except that an unknown type gives `other` instead of nothing.
struct ConnectStatsSummaryInterpreter {
    /// Only these become labels. Labels are column names in the database, so never take
    /// whatever key the answer has
    enum Label {
        static let serverActivityId = "cs_activity_id"
        /// The type as Garmin names it: says what an `other` was
        static let serverActivityType = "serverActivityType"
        static let copied = [ "summaryId", "parentSummaryId", serverActivityId, "cs_parent_activity_id", "deviceName", "activityName" ]
    }

    let json : [String:JSON]

    init(json : [String:JSON]) {
        self.json = json.filter { !$0.value.isNull }
    }

    /// Ids come as string or number
    static func identifier(_ value : JSON?) -> String? {
        if let string = value?.stringValue {
            return string.isEmpty ? nil : string
        }
        if let number = value?.doubleValue, number > 0, number < 9.0e15 {
            return String(format: "%.0f", number)
        }
        return nil
    }

    /// Garmin's id, which names the FIT file on disk. Older summaries only have `summaryId`, which is the same
    /// number for an activity. nil if it can't be a file name
    var activityId : ActivityId? {
        guard let found = Self.identifier(self.json["activityId"]) ?? Self.identifier(self.json["summaryId"]),
              found.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || $0 == "-" || $0 == "_" }) else {
            return nil
        }
        return found
    }

    var activityType : GCActivityType {
        if let name = self.json["activityType"]?.stringValue, let found = GCActivityType(forConnectStatsType: name) {
            return found
        }
        return GCActivityType.other()
    }

    /// An instant: the offset plays no part in it
    var startTime : Date? {
        guard let seconds = self.json["startTimeInSeconds"]?.doubleValue else {
            return nil
        }
        return Date(timeIntervalSince1970: seconds)
    }

    func numbers() -> [String:GCNumberWithUnit] {
        var rv : [String:GCNumberWithUnit] = [:]
        let typeKey = self.activityType.primary().key

        for (key,value) in self.json {
            guard let number = value.doubleValue,
                  let fieldKey = GCConnectStatsServerFields.fieldKey(forSummaryKey: key),
                  let unitName = GCConnectStatsServerFields.unitName(forSummaryKey: key) else {
                continue
            }
            // As in ConnectStats: a zero heart rate or speed is a missing one
            if number == 0.0 && !(GCField(forKey: fieldKey, andActivityType: typeKey)?.isZeroValid ?? false) {
                continue
            }
            rv[fieldKey] = GCNumberWithUnit(name: unitName, andValue: number)
        }

        // Always min/km, for swims too: the list and the csv have one unit per column
        if let speed = rv["WeightedMeanSpeed"], speed.value > 0.0, GCFields.pacePreferred(forActivityType: typeKey) {
            rv["WeightedMeanPace"] = speed.convert(to: GCUnit.minperkm())
        }
        return rv
    }

    /// Named as they were with Garmin Connect, so the csv keeps its columns. `startTimeLocal` is the
    /// local time written as if it were GMT, as Garmin does
    func dates() -> [String:Date] {
        var rv : [String:Date] = [:]
        if let start = self.startTime {
            rv["startTimeGMT"] = start
            if let offset = self.json["startTimeOffsetInSeconds"]?.doubleValue {
                rv["startTimeLocal"] = start.addingTimeInterval(offset)
            }
        }
        return rv
    }

    func labels() -> [String:String] {
        var rv : [String:String] = [:]
        for key in Label.copied {
            if let label = Self.identifier(self.json[key]) {
                rv[key] = label
            }
        }
        if let type = self.json["activityType"]?.stringValue {
            rv[Label.serverActivityType] = type
        }
        return rv
    }

    func coordinates() -> [String:CLLocationCoordinate2D] {
        if let latitude = self.json["startingLatitudeInDegree"]?.doubleValue,
           let longitude = self.json["startingLongitudeInDegree"]?.doubleValue {
            return [ "start": CLLocationCoordinate2DMake(latitude, longitude) ]
        }
        return [:]
    }
}
