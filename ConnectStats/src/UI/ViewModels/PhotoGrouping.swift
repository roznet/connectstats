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
import MapKit

/// Photos drawn as one marker on the full map, because their own would overlap.
struct PhotoMapGroup: Identifiable, Equatable {
    /// In the order they were taken, never empty.
    fileprivate(set) var photos: [ActivityPhotosModel.Photo]
    /// Where the first one was taken: a real place, and one that stays when the group splits.
    let coordinate: CLLocationCoordinate2D

    var id: String { photos[0].id }

    static func == (lhs: PhotoMapGroup, rhs: PhotoMapGroup) -> Bool { lhs.photos == rhs.photos }
}

enum PhotoGrouping {
    /// Each photo joins the closest group within `meters` of it, else starts its own: two markers
    /// are never closer than that. Photos without a position are left out.
    static func groups(_ photos: [ActivityPhotosModel.Photo], within meters: Double) -> [PhotoMapGroup] {
        var groups: [PhotoMapGroup] = []
        for photo in photos {
            guard let coordinate = photo.position?.coordinate else { continue }
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let distances = groups.map {
                location.distance(from: CLLocation(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude))
            }
            if let closest = distances.indices.min(by: { distances[$0] < distances[$1] }), distances[closest] <= meters {
                groups[closest].photos.append(photo)
            } else {
                groups.append(PhotoMapGroup(photos: [photo], coordinate: coordinate))
            }
        }
        return groups
    }
}

/// What part of the map shows given places. The map has no edge at the 180° meridian, but its
/// coordinates do: a place is looked for one turn away on either side too.
enum PhotoMapArea {
    static func contains(_ coordinate: CLLocationCoordinate2D, in area: MKMapRect) -> Bool {
        turns(MKMapPoint(coordinate)).contains { area.contains($0) }
    }

    /// The area to move to so that every place shows, `nil` when they all do already.
    static func widened(_ area: MKMapRect, toShow coordinates: [CLLocationCoordinate2D]) -> MKMapRect? {
        let missing = coordinates.filter { !contains($0, in: area) }
        guard !missing.isEmpty else { return nil }
        var wider = area
        for coordinate in missing {
            guard let point = turns(MKMapPoint(coordinate)).min(by: { abs($0.x - area.midX) < abs($1.x - area.midX) }) else { continue }
            wider = wider.union(MKMapRect(origin: point, size: MKMapSize(width: 1, height: 1)))
        }
        // Room for the markers at the edge
        return wider.insetBy(dx: -wider.width * 0.1, dy: -wider.height * 0.1)
    }

    private static func turns(_ point: MKMapPoint) -> [MKMapPoint] {
        [0, MKMapSize.world.width, -MKMapSize.world.width].map { MKMapPoint(x: point.x + $0, y: point.y) }
    }
}
