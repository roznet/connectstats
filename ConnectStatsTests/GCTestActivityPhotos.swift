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

import XCTest
import CoreLocation
import Photos
@testable import ConnectStats
import RZUtils

/// Which library photos are shown with an activity. Photos and routes are invented.
class GCTestActivityPhotos: XCTestCase {

    let start = Date(timeIntervalSince1970: 1_796_023_800)
    let begin = CLLocationCoordinate2D(latitude: 51.5, longitude: -0.1)

    /// 30 minutes straight north, a point every 10 s, 5 km in all.
    func input(points: Bool = true, begin: CLLocationCoordinate2D? = CLLocationCoordinate2D(latitude: 51.5, longitude: -0.1),
               distance: Double = 5_000) -> PhotoMatchInput {
        let track: [PhotoMatchInput.Point] = points ? (0...180).map { i in
            let meters = Double(i) / 180 * 5_000
            return .init(time: start.addingTimeInterval(Double(i) * 10),
                         coordinate: CLLocationCoordinate2D(latitude: 51.5 + meters / 111_200, longitude: -0.1),
                         distanceMeters: meters)
        } : []
        return PhotoMatchInput(start: start, end: start.addingTimeInterval(1_800), points: track, begin: begin, distanceMeters: distance)
    }

    /// `north` in metres from the start.
    func photo(_ id: String, minutes: Double, north: Double? = 0) -> PhotoCandidate {
        PhotoCandidate(id: id, date: start.addingTimeInterval(minutes * 60),
                       coordinate: north.map { CLLocationCoordinate2D(latitude: 51.5 + $0 / 111_200, longitude: -0.1) })
    }

    func testTimeMarginIsTenMinutesEachSide() {
        let photos = [photo("early", minutes: -10.1), photo("before", minutes: -9.9), photo("during", minutes: 15),
                      photo("after", minutes: 39.9), photo("late", minutes: 40.1)]
        XCTAssertEqual(ActivityPhotoMatcher.match(photos, with: input()).photos.map(\.id), ["before", "during", "after"])
    }

    func testOnlyWayTooFarIsDropped() {
        // The route ends 5 km north
        let photos = [photo("onRoute", minutes: 5, north: 2_500), photo("near", minutes: 6, north: 6_900),
                      photo("far", minutes: 7, north: 7_200), photo("elsewhere", minutes: 8, north: 400_000)]
        let matched = ActivityPhotoMatcher.match(photos, with: input())
        XCTAssertEqual(matched.photos.map(\.id), ["onRoute", "near"])
        XCTAssertEqual(matched.unplaced, [])
    }

    func testNoLocationIsKeptApart() {
        let zero = PhotoCandidate(id: "zero", date: start, coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0))
        let matched = ActivityPhotoMatcher.match([photo("none", minutes: 5, north: nil), zero, photo("placed", minutes: 6)], with: input())
        XCTAssertEqual(matched.photos.map(\.id), ["placed"])
        XCTAssertEqual(matched.unplaced.map(\.id), ["zero", "none"], "0,0 is no location")
    }

    func testIndoorsMatchesOnTimeOnly() {
        let photos = [photo("a", minutes: 5, north: 400_000), photo("b", minutes: 6, north: nil), photo("late", minutes: 60)]
        let matched = ActivityPhotoMatcher.match(photos, with: input(points: false, begin: nil))
        XCTAssertEqual(matched.photos.map(\.id), ["a", "b"])
        XCTAssertEqual(matched.unplaced, [])
    }

    func testWithoutTrackTheDistanceCoveredWidensTheLimit() {
        let photos = [photo("end", minutes: 29, north: 6_900), photo("far", minutes: 29, north: 7_200)]
        XCTAssertEqual(ActivityPhotoMatcher.match(photos, with: input(points: false)).photos.map(\.id), ["end"])
    }

    func testCaption() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let builder = ActivityPhotosBuilder(formatter: MetricFormatter(system: .metric, locale: Locale(identifier: "en_GB")),
                                            distanceUnit: GCUnit.kilometer(), calendar: calendar)
        let model = builder.model(activityId: "a", candidates: [photo("before", minutes: -5), photo("half", minutes: 15)],
                                  input: input(), isLimited: true)
        XCTAssertEqual(model.photos.map(\.caption), ["07:25", "2.50 km · 07:45"], "no distance before the start")
        XCTAssertTrue(model.isLimited)
        XCTAssertFalse(model.isEmpty)
    }

    func testAccess() {
        XCTAssertTrue(ActivityPhotoLibrary.access(.limited).canRead)
        XCTAssertTrue(ActivityPhotoLibrary.access(.authorized).canRead)
        XCTAssertFalse(ActivityPhotoLibrary.access(.denied).canRead)
        XCTAssertFalse(ActivityPhotoLibrary.access(.restricted).canRead)
        XCTAssertFalse(ActivityPhotoLibrary.access(.notDetermined).canRead)
    }
}
