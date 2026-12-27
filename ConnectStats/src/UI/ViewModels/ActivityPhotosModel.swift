//  MIT License
//
//  Created on 27/12/2026 for ConnectStats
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

/// A photo of the library, as the matching sees it.
struct PhotoCandidate: Equatable {
    let id: String
    let date: Date
    /// `nil` when the photo has no location.
    let coordinate: CLLocationCoordinate2D?

    static func == (lhs: PhotoCandidate, rhs: PhotoCandidate) -> Bool {
        lhs.id == rhs.id && lhs.date == rhs.date
            && lhs.coordinate?.latitude == rhs.coordinate?.latitude
            && lhs.coordinate?.longitude == rhs.coordinate?.longitude
    }
}

/// What the photos of an activity are matched against. Plain values, read off main.
struct PhotoMatchInput {
    struct Point {
        let time: Date
        let coordinate: CLLocationCoordinate2D?
        /// Distance covered so far, `nil` when not recorded.
        let distanceMeters: Double?
    }
    let start: Date
    let end: Date
    let points: [Point]
    /// Known even when the track isn't on the phone. `nil` indoors.
    let begin: CLLocationCoordinate2D?
    /// Total distance, 0 when unknown.
    let distanceMeters: Double
}

/// The library photos of one activity (`designs/ui-modern-foundation.md`, "Photos").
struct ActivityPhotosModel: Equatable {
    struct Photo: Identifiable, Equatable {
        /// `PHAsset.localIdentifier`
        let id: String
        /// "5.1 km · 18:10"
        let caption: String
    }
    let activityId: String
    let photos: [Photo]
    /// Taken in the activity's time, but with no location to compare with its route.
    let unplaced: [Photo]
    /// The user shares only selected photos with the app: some may be missing.
    let isLimited: Bool

    var isEmpty: Bool { photos.isEmpty && unplaced.isEmpty }
}

/// Which photos belong to an activity: by time first, then only those taken way too far from
/// the route are dropped (owner's design, 2026-12-27).
enum ActivityPhotoMatcher {
    /// Before the start and after the end.
    static let timeMargin: TimeInterval = 10 * 60
    /// "Way too far" from the route.
    static let maxDistanceMeters: Double = 2_000

    static func window(_ input: PhotoMatchInput) -> ClosedRange<Date> {
        let start = input.start.addingTimeInterval(-timeMargin)
        return start...max(start, input.end.addingTimeInterval(timeMargin))
    }

    static func match(_ candidates: [PhotoCandidate],
                      with input: PhotoMatchInput) -> (photos: [PhotoCandidate], unplaced: [PhotoCandidate]) {
        let window = window(input)
        let inTime = candidates.filter { window.contains($0.date) }.sorted { $0.date < $1.date }
        var route = input.points.compactMap { $0.coordinate }.filter(isUsable)
        var limit = maxDistanceMeters
        if route.isEmpty, let begin = input.begin, isUsable(begin) {
            // No track on the phone: nobody is further from the start than the distance covered.
            route = [begin]
            limit += max(0, input.distanceMeters)
        }
        // Indoors: nothing to compare with, time only
        guard !route.isEmpty else { return (inTime, []) }
        var photos: [PhotoCandidate] = []
        var unplaced: [PhotoCandidate] = []
        for candidate in inTime {
            guard let coordinate = candidate.coordinate, isUsable(coordinate) else {
                unplaced.append(candidate)
                continue
            }
            if isWithin(limit, of: route, coordinate) {
                photos.append(candidate)
            }
        }
        return (photos, unplaced)
    }

    /// Distance covered when the photo was taken, `nil` outside the track.
    static func distanceMeters(at date: Date, in points: [PhotoMatchInput.Point]) -> Double? {
        guard let first = points.first, let last = points.last, date >= first.time, date <= last.time else { return nil }
        // Last point at or before the date (points are in time order)
        var low = 0
        var high = points.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if points[middle].time <= date {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return points[low].distanceMeters
    }

    static func isUsable(_ coordinate: CLLocationCoordinate2D) -> Bool {
        CLLocationCoordinate2DIsValid(coordinate) && !(coordinate.latitude == 0 && coordinate.longitude == 0)
    }

    private static func isWithin(_ limit: Double, of route: [CLLocationCoordinate2D], _ coordinate: CLLocationCoordinate2D) -> Bool {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        // A degree of latitude is at least 110.5 km: skips most points without the real distance
        let latitudeLimit = limit / 110_500
        return route.contains { point in
            abs(point.latitude - coordinate.latitude) <= latitudeLimit
                && location.distance(from: CLLocation(latitude: point.latitude, longitude: point.longitude)) <= limit
        }
    }
}

struct ActivityPhotosBuilder {
    let formatter: MetricFormatter
    let distanceUnit: GCUnit
    let calendar: Calendar

    func model(activityId: String, candidates: [PhotoCandidate], input: PhotoMatchInput, isLimited: Bool) -> ActivityPhotosModel {
        let matched = ActivityPhotoMatcher.match(candidates, with: input)
        let time = DateFormatter()
        time.locale = formatter.locale
        time.calendar = calendar
        time.timeZone = calendar.timeZone
        time.dateStyle = .none
        time.timeStyle = .short
        func photo(_ candidate: PhotoCandidate) -> ActivityPhotosModel.Photo {
            var parts: [String] = []
            if let meters = ActivityPhotoMatcher.distanceMeters(at: candidate.date, in: input.points), meters > 0,
               let meter = GCUnit(forKey: "meter"),
               let distance = formatter.format(GCNumberWithUnit(unit: meter, andValue: meters).convert(to: distanceUnit)) {
                parts.append(distance.text)
            }
            parts.append(time.string(from: candidate.date))
            return ActivityPhotosModel.Photo(id: candidate.id, caption: parts.joined(separator: " · "))
        }
        return ActivityPhotosModel(activityId: activityId, photos: matched.photos.map(photo),
                                   unplaced: matched.unplaced.map(photo), isLimited: isLimited)
    }
}

// MARK: - Reading the activity

extension PhotoMatchInput {
    /// Reads the trackpoints already loaded: call it on the worker, after `trackpointsReadyOrLoad`.
    static func make(activity: GCActivity) -> PhotoMatchInput {
        let trackpoints = activity.trackpointsReadyNoLoad() ? (activity.trackpoints ?? []) : []
        let points = trackpoints.map { point in
            Point(time: point.time,
                  coordinate: point.validCoordinate ? point.coordinate2D : nil,
                  distanceMeters: point.distanceMeters > 0 ? point.distanceMeters : nil)
        }
        var distance = 0.0
        if let field = GCField(for: .sumDistance, andActivityType: activity.activityType),
           let number = activity.numberWithUnit(for: field) {
            distance = number.convert(to: GCUnit.meter()).value
        }
        // `endTime` is the start plus the duration, which can leave out pauses: the last
        // point is later then.
        let end = points.last.map { max($0.time, activity.endTime) } ?? activity.endTime
        return PhotoMatchInput(start: activity.startTime, end: end, points: points,
                               begin: activity.validCoordinate() ? activity.beginCoordinate : nil,
                               distanceMeters: distance.isFinite ? distance : 0)
    }
}
