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
import ImageIO
import MapKit
import Photos
import UniformTypeIdentifiers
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

    // MARK: - Where a photo was taken

    func position(_ candidate: PhotoCandidate, _ input: PhotoMatchInput) -> PhotoPosition? {
        ActivityPhotoMatcher.position(of: candidate, in: input.points)
    }

    func point(_ seconds: Double, _ latitude: Double?, _ longitude: Double = -0.1) -> PhotoMatchInput.Point {
        .init(time: start.addingTimeInterval(seconds),
              coordinate: latitude.map { CLLocationCoordinate2D(latitude: $0, longitude: longitude) }, distanceMeters: nil)
    }

    func testRecordedPositionIsKeptEvenOffTheRouteOrOutsideTheTrack() {
        for minutes in [-5.0, 15, 35] {
            let taken = photo("a", minutes: minutes, north: 6_000)
            XCTAssertEqual(position(taken, input()), PhotoPosition(source: .recorded, coordinate: taken.coordinate!))
        }
        let indoors = photo("a", minutes: 15, north: 6_000)
        XCTAssertEqual(position(indoors, input(points: false, begin: nil))?.source, .recorded)
    }

    func testPositionIsEstimatedBetweenTwoPoints() throws {
        // 5 s after a point, half way to the next: 900 s is 2,500 m, 10 s is 27.8 m
        let estimated = try XCTUnwrap(position(photo("a", minutes: 905.0 / 60, north: nil), input()))
        XCTAssertEqual(estimated.source, .estimated)
        XCTAssertEqual((estimated.coordinate.latitude - 51.5) * 111_200, 2_513.9, accuracy: 0.1)
        XCTAssertEqual(estimated.coordinate.longitude, -0.1, accuracy: 1e-9)

        let zero = PhotoCandidate(id: "zero", date: start.addingTimeInterval(900), coordinate: CLLocationCoordinate2D(latitude: 0, longitude: 0))
        XCTAssertEqual(position(zero, input())?.source, .estimated, "0,0 is no location")
    }

    func testNoPositionOutsideTheTrack() {
        XCTAssertNil(position(photo("before", minutes: -0.1, north: nil), input()))
        XCTAssertNil(position(photo("after", minutes: 30.1, north: nil), input()))
        XCTAssertNil(position(photo("noTrack", minutes: 15, north: nil), input(points: false)))
        XCTAssertNotNil(position(photo("start", minutes: 0, north: nil), input()))
        XCTAssertNotNil(position(photo("end", minutes: 30, north: nil), input()))
    }

    func testEstimateGoesByTimeOnAnOutAndBack() throws {
        let track = [point(0, 51.5), point(100, 51.6), point(200, 51.5)]
        for (seconds, latitude) in [(25.0, 51.525), (175.0, 51.525), (100.0, 51.6)] {
            let candidate = PhotoCandidate(id: "a", date: start.addingTimeInterval(seconds), coordinate: nil)
            let found = try XCTUnwrap(ActivityPhotoMatcher.position(of: candidate, in: track))
            XCTAssertEqual(found.coordinate.latitude, latitude, accuracy: 1e-9)
        }
    }

    func testEstimateWhereTheTrackHasNoLocation() throws {
        func latitude(_ track: [PhotoMatchInput.Point]) -> Double? {
            ActivityPhotoMatcher.position(of: PhotoCandidate(id: "a", date: start.addingTimeInterval(50), coordinate: nil), in: track)?.coordinate.latitude
        }
        XCTAssertEqual(try XCTUnwrap(latitude([point(0, 51.5), point(40, nil), point(60, nil), point(100, 51.6)])), 51.55, accuracy: 1e-9)
        XCTAssertEqual(latitude([point(0, 51.5), point(100, nil)]), 51.5)
        XCTAssertEqual(latitude([point(0, nil), point(100, 51.6)]), 51.6)
        XCTAssertNil(latitude([point(0, nil), point(100, nil)]), "indoors")
    }

    func testEstimateAcrossTheMeridian() throws {
        let candidate = PhotoCandidate(id: "a", date: start.addingTimeInterval(75), coordinate: nil)
        let found = try XCTUnwrap(ActivityPhotoMatcher.position(of: candidate, in: [point(0, -17, 179.99), point(100, -17, -179.99)]))
        XCTAssertEqual(found.coordinate.longitude, -179.995, accuracy: 1e-9)
    }

    func testOnlyLocatedPhotosAreOfferedOnTheFullMap() {
        let builder = ActivityPhotosBuilder(formatter: MetricFormatter(system: .metric, locale: Locale(identifier: "en_GB")),
                                            distanceUnit: GCUnit.kilometer(), calendar: Calendar(identifier: .gregorian))
        let unplaced = builder.model(activityId: "a", candidates: [photo("none", minutes: 5, north: nil)], input: input(), isLimited: false)
        XCTAssertEqual(unplaced.unplaced.first?.position?.source, .estimated)
        XCTAssertTrue(unplaced.located.isEmpty, "the toggle isn't offered")
        let mixed = builder.model(activityId: "a", candidates: [photo("none", minutes: 5, north: nil), photo("here", minutes: 6)],
                                  input: input(), isLimited: false)
        XCTAssertEqual(mixed.located.map(\.id), ["here"])
    }

    // MARK: - Photos on the full map

    func placed(_ id: String, _ latitude: Double, _ longitude: Double) -> ActivityPhotosModel.Photo {
        .init(id: id, caption: id, position: PhotoPosition(source: .recorded, coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)))
    }

    func ids(_ photos: [ActivityPhotosModel.Photo], within meters: Double) -> [[String]] {
        PhotoGrouping.groups(photos, within: meters).map { $0.photos.map(\.id) }
    }

    func testGrouping() {
        // a and b are 111 m apart, c is 1.1 km further
        let photos = [placed("a", 51.500, -0.1), placed("b", 51.501, -0.1), placed("c", 51.511, -0.1)]
        XCTAssertEqual(ids(photos, within: 50), [["a"], ["b"], ["c"]])
        XCTAssertEqual(ids(photos, within: 200), [["a", "b"], ["c"]])
        XCTAssertEqual(ids(photos, within: 5_000), [["a", "b", "c"]])
        XCTAssertEqual(ids([photos[0]], within: 200), [["a"]])
        XCTAssertEqual(ids([], within: 200), [])
        XCTAssertEqual(ids([photos[0], placed("same", 51.5, -0.1)], within: 0), [["a", "same"]], "the same place, at any zoom")
        XCTAssertEqual(ids([.init(id: "none", caption: "")], within: 200), [], "no position, no marker")
    }

    func testGroupingAcrossTheMeridian() {
        // 42 m apart on either side of it
        let photos = [placed("west", 0.1, 179.9998), placed("east", 0.1, -179.9998)]
        XCTAssertEqual(ids(photos, within: 100), [["west", "east"]])
        XCTAssertEqual(ids(photos, within: 20), [["west"], ["east"]])
    }

    func testMapMovesOnlyForAPhotoOutOfView() throws {
        let center = CLLocationCoordinate2D(latitude: 51.5, longitude: -0.1)
        let point = MKMapPoint(center)
        let area = MKMapRect(x: point.x - 5_000, y: point.y - 5_000, width: 10_000, height: 10_000)
        XCTAssertNil(PhotoMapArea.widened(area, toShow: [center]))
        XCTAssertNil(PhotoMapArea.widened(area, toShow: []))
        let away = CLLocationCoordinate2D(latitude: 51.6, longitude: -0.1)
        let wider = try XCTUnwrap(PhotoMapArea.widened(area, toShow: [center, away]))
        XCTAssertTrue(PhotoMapArea.contains(away, in: wider))
        XCTAssertTrue(wider.contains(area))
    }

    // MARK: - Shared file

    /// An invented picture taken in the middle of nowhere.
    func picture(_ type: UTType) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240), format: format).image { context in
            for i in 0..<32 {
                UIColor(hue: CGFloat(i) / 32, saturation: 1, brightness: 1, alpha: 1).setFill()
                context.fill(CGRect(x: i * 10, y: 0, width: 10, height: 240))
            }
        }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data as CFMutableData, type.identifier as CFString, 1, nil) else {
            throw XCTSkip("this simulator can't write \(type.identifier)")
        }
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: 6,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 12.5, kCGImagePropertyGPSLatitudeRef: "S",
                                            kCGImagePropertyGPSLongitude: 100.25, kCGImagePropertyGPSLongitudeRef: "W"] as [CFString: Any],
        ]
        CGImageDestinationAddImage(destination, try XCTUnwrap(image.cgImage), properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            throw XCTSkip("this simulator can't write \(type.identifier)")
        }
        return data as Data
    }

    func checkLocationIsRemoved(_ type: UTType) throws {
        let original = try picture(type)
        let before = try XCTUnwrap(CGImageSourceCreateWithData(original as CFData, nil))
        XCTAssertTrue(PhotoShareFile.hasLocation(before), "else this checks nothing")

        let shared = try PhotoShareFile.withoutLocation(original)
        let after = try XCTUnwrap(CGImageSourceCreateWithData(shared.data as CFData, nil))
        XCTAssertFalse(PhotoShareFile.hasLocation(after))
        XCTAssertEqual(shared.type, type, "not converted")
        let properties = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(after, 0, nil) as? [CFString: Any])
        XCTAssertEqual(properties[kCGImagePropertyPixelWidth] as? Int, 320)
        XCTAssertEqual(properties[kCGImagePropertyPixelHeight] as? Int, 240)
        XCTAssertEqual(properties[kCGImagePropertyOrientation] as? Int, 6, "still the right way up")
        // The same pixels: it wasn't compressed again
        let pixels = [before, after].map { CGImageSourceCreateImageAtIndex($0, 0, nil)?.dataProvider?.data as Data? }
        XCTAssertNotNil(pixels[0])
        XCTAssertEqual(pixels[0], pixels[1])
    }

    func testLocationIsRemovedFromAJPEG() throws { try checkLocationIsRemoved(.jpeg) }

    func testLocationIsRemovedFromAHEIC() throws { try checkLocationIsRemoved(.heic) }

    func testSharedFile() throws {
        defer { PhotoShareFile.removeAll() }
        // Edited in Photos: named as the original, but the bytes are a JPEG
        let url = try PhotoShareFile.write(PhotoOriginal(data: try picture(.jpeg), name: "IMG_0001.HEIC"))
        XCTAssertEqual(url.deletingPathExtension().lastPathComponent, "IMG_0001")
        XCTAssertEqual(UTType(filenameExtension: url.pathExtension), .jpeg)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        PhotoShareFile.removeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))

        XCTAssertThrowsError(try PhotoShareFile.write(PhotoOriginal(data: Data("not a photo".utf8), name: "a.jpg")))
    }

    /// A photo deleted from the library ends without `done`.
    @MainActor
    func testSharingAPhotoThatIsGone() async throws {
        let share = PhotoShare()
        share.start(id: "gone", source: GCTestActivityDetailStore.FakePhotos())
        for _ in 0..<100 where share.progress != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(share.failed)
        XCTAssertNil(share.file)
    }
}
