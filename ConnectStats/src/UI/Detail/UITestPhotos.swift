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
import Photos
import UIKit

/// Drawn photos for the UI tests (`designs/ui-testing.md`), never real ones. Only for a test that
/// asks with `CS_PHOTOS=1`, so the App Store screenshots don't change.
enum UITestPhotos {
    static let key = "CS_PHOTOS"

    /// `nil` unless a UI test asked for photos.
    static var source: ActivityPhotoSource? {
        #if DEBUG
        guard UITestFixture.isActive, ProcessInfo.processInfo.environment[key] == "1" else { return nil }
        return DrawnPhotos()
        #else
        return nil
        #endif
    }
}

#if DEBUG
/// Four photos per activity: three in Centennial Park, where the fixture runs (two of them side by
/// side), and one without a location. Activities elsewhere only get the last one.
final class DrawnPhotos: ActivityPhotoSource {
    private struct Drawing {
        let id: String
        let minutes: Double
        let coordinate: CLLocationCoordinate2D?
        let color: UIColor
    }

    private static let drawings = [
        Drawing(id: "drawn-1", minutes: 5, coordinate: .init(latitude: -33.8930, longitude: 151.2330), color: .systemTeal),
        Drawing(id: "drawn-2", minutes: 6, coordinate: .init(latitude: -33.8930, longitude: 151.23302), color: .systemIndigo),
        Drawing(id: "drawn-3", minutes: 20, coordinate: .init(latitude: -33.9020, longitude: 151.2330), color: .systemOrange),
        Drawing(id: "drawn-4", minutes: 25, coordinate: nil, color: .systemGray),
    ]

    let readableAccess: ActivityPhotoAccess? = .full

    func photos(in period: ClosedRange<Date>) -> [PhotoCandidate] {
        let start = period.lowerBound.addingTimeInterval(ActivityPhotoMatcher.timeMargin)
        return Self.drawings.map {
            PhotoCandidate(id: $0.id, date: start.addingTimeInterval($0.minutes * 60), coordinate: $0.coordinate)
        }
    }

    func images(id: String, pixelSize: CGSize, contentMode: PHImageContentMode) -> AsyncStream<UIImage> {
        AsyncStream { continuation in
            if let drawing = Self.drawings.first(where: { $0.id == id }) {
                continuation.yield(Self.image(drawing))
            }
            continuation.finish()
        }
    }

    func original(id: String) -> AsyncThrowingStream<PhotoOriginalStep, Error> {
        AsyncThrowingStream { continuation in
            if let drawing = Self.drawings.first(where: { $0.id == id }), let data = Self.image(drawing).jpegData(compressionQuality: 0.9) {
                continuation.yield(.done(PhotoOriginal(data: data, name: "\(id).jpg")))
            }
            continuation.finish()
        }
    }

    private static func image(_ drawing: Drawing) -> UIImage {
        let size = CGSize(width: 800, height: 600)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            drawing.color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor.white.withAlphaComponent(0.5).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 250, y: 150, width: 300, height: 300))
        }
    }
}
#endif
