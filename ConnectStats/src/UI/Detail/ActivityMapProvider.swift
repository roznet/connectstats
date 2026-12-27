//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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

import SwiftUI
import MapKit
import RZUtilsSwift

/// How a map is shown: an inline card (no interaction, tap opens the full map) or the
/// full map screen.
struct ActivityMapOptions: Equatable {
    var interactive = false
    var mapType: ActivityMapModel.MapType = .standard
    var showLaps = false
    var showCompare = true
}

/// What the full map draws on top of the track: the tapped point and the fastest km or
/// mile (issue #169). Built by `MapSelectionData`, the provider only draws it.
struct ActivityMapOverlay {
    var selected: CLLocationCoordinate2D?
    var fastest: FastestWindow?
    /// The photo page: where the photo was taken.
    var place: PhotoPosition?
    /// `nil` when no photo is shown.
    var photos: ActivityMapPhotos?
    /// Told how many metres a point of the screen covers, each time the zoom may have changed.
    var onScale: ((_ metersPerPoint: Double) -> Void)?
}

/// Photos on the full map. Grouped for the current zoom by the screen (`PhotoGrouping`).
struct ActivityMapPhotos {
    let groups: [PhotoMapGroup]
    let source: ActivityPhotoSource
    let onOpen: (PhotoMapGroup) -> Void
}

/// A tap on the map: where, and how many metres the tap tolerance (about a fingertip)
/// covers at the current zoom, for `MapPointIndex.nearest(to:within:)`.
typealias ActivityMapTap = (_ coordinate: CLLocationCoordinate2D, _ toleranceMeters: Double) -> Void

/// Draws an `ActivityMapModel` (`designs/ui-modernization.md` §4.6). Providers only draw:
/// gradient buckets, lap markers and bounds come from the model's builder, and the
/// nearest-point lookup from `MapPointIndex`, so a Google provider would be one new type
/// and no screen change.
protocol ActivityMapProvider {
    func view(for model: ActivityMapModel, options: ActivityMapOptions,
              overlay: ActivityMapOverlay, onTap: ActivityMapTap?) -> AnyView
}

extension ActivityMapProvider {
    func view(for model: ActivityMapModel, options: ActivityMapOptions) -> AnyView {
        view(for: model, options: options, overlay: ActivityMapOverlay(), onTap: nil)
    }
}

/// The provider the modern screens use.
enum ActivityMaps {
    static var provider: ActivityMapProvider = AppleActivityMap()

    /// Colour of a gradient bucket, low to high. Theme tokens, so both appearances work.
    static func color(bucket: Int?, count: Int) -> Color {
        guard let bucket = bucket, count > 1 else {
            return Theme.color(.accentInk)
        }
        let tokens: [Theme.ColorToken] = [.chart1, .chart2, .sportHiking, .chart3]
        let index = min(tokens.count - 1, max(0, bucket * tokens.count / count))
        return Theme.color(tokens[index])
    }
}

/// Apple Maps (MapKit for SwiftUI), the only provider for now.
struct AppleActivityMap: ActivityMapProvider {
    func view(for model: ActivityMapModel, options: ActivityMapOptions,
              overlay: ActivityMapOverlay, onTap: ActivityMapTap?) -> AnyView {
        AnyView(AppleActivityMapView(model: model, options: options, overlay: overlay, onTap: onTap))
    }
}

private struct AppleActivityMapView: View {
    let model: ActivityMapModel
    let options: ActivityMapOptions
    let overlay: ActivityMapOverlay
    let onTap: ActivityMapTap?

    /// Tap tolerance in points, about a fingertip.
    private static let tapTolerance: CGFloat = 44

    /// The camera as of the last move. A class: moving the map must not draw it again.
    private final class Shown {
        var area: MKMapRect?
        var camera: MapCamera?
    }

    @State private var position: MapCameraPosition = .automatic
    @State private var shown = Shown()
    @State private var size: CGSize = .zero
    /// The groups of `overlay.photos`, drawn once the camera is held (`draw`).
    @State private var photoGroups: [PhotoMapGroup] = []
    /// Groups that came near what the map shows: the others don't load their image.
    @State private var seenPhotos: Set<String> = []

    var body: some View {
        MapReader { proxy in
            map
                .onTapGesture { location in
                    // The photos first: a tap on one must not select a track point too
                    if let photos = overlay.photos, let group = photo(at: location, in: proxy) {
                        photos.onOpen(group)
                        return
                    }
                    guard options.interactive, let onTap = onTap,
                          let coordinate = proxy.convert(location, from: .local) else { return }
                    // Metres covered by the tolerance at this zoom: convert a point one
                    // tolerance away and measure (the other side if that one can't be converted).
                    guard let edge = proxy.convert(CGPoint(x: location.x + Self.tapTolerance, y: location.y), from: .local)
                            ?? proxy.convert(CGPoint(x: location.x - Self.tapTolerance, y: location.y), from: .local) else {
                        RZSLog.warning("map tap ignored: no scale at \(location)")
                        return
                    }
                    let tolerance = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
                        .distance(from: CLLocation(latitude: edge.latitude, longitude: edge.longitude))
                    onTap(coordinate, tolerance)
                }
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .onMapCameraChange(frequency: .onEnd) { context in
                    guard let onScale = overlay.onScale else { return }
                    shown.area = context.rect
                    shown.camera = context.camera
                    markSeen(photoGroups)
                    if let scale = metersPerPoint(proxy, area: context.rect) {
                        onScale(scale)
                    }
                }
        }
        .onChange(of: overlay.photos?.groups ?? [], initial: true) { _, groups in
            draw(groups)
        }
        .onChange(of: overlay.place, initial: true) {
            guard let place = overlay.place else { return }
            // Back to the whole route for each photo, wherever the last one was looked at
            position = model.isEmpty
                ? .region(MKCoordinateRegion(center: place.coordinate, latitudinalMeters: 1_000, longitudinalMeters: 1_000))
                : .automatic
        }
    }

    // MARK: - Photos

    /// The automatic camera frames everything drawn, so it would move with the photos, and again
    /// each time they are grouped: hold it where it is before drawing them. It moves only when a
    /// photo would be out of view.
    private func draw(_ groups: [PhotoMapGroup]) {
        if photoGroups.isEmpty, !groups.isEmpty, let area = shown.area {
            let places = groups.flatMap(\.photos).compactMap { $0.position?.coordinate }
            if let wider = PhotoMapArea.widened(area, toShow: places) {
                position = .rect(wider)
            } else if !position.positionedByUser, let camera = shown.camera {
                position = .camera(camera)
            }
        }
        photoGroups = groups
        markSeen(groups)
    }

    /// Everything within a screen of what is shown.
    private func markSeen(_ groups: [PhotoMapGroup]) {
        guard let area = shown.area, !groups.isEmpty else { return }
        let near = area.insetBy(dx: -area.width, dy: -area.height)
        let seen = seenPhotos.union(groups.filter { PhotoMapArea.contains($0.coordinate, in: near) }.map(\.id))
        if seen != seenPhotos {
            seenPhotos = seen
        }
    }

    private func photo(at location: CGPoint, in proxy: MapProxy) -> PhotoMapGroup? {
        let distances = photoGroups.compactMap { group -> (group: PhotoMapGroup, points: CGFloat)? in
            guard let point = proxy.convert(group.coordinate, to: .local) else { return nil }
            return (group, hypot(point.x - location.x, point.y - location.y))
        }
        // The marker and its edge
        return distances.filter { $0.points <= PhotoMarker.size / 2 + 4 }.min { $0.points < $1.points }?.group
    }

    /// Measured in the middle of the map, or over its whole width when that can't be converted.
    private func metersPerPoint(_ proxy: MapProxy, area: MKMapRect) -> Double? {
        guard size.width > 0 else { return nil }
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        if let from = proxy.convert(middle, from: .local),
           let to = proxy.convert(CGPoint(x: middle.x + 100, y: middle.y), from: .local) {
            return MKMapPoint(from).distance(to: MKMapPoint(to)) / 100
        }
        return area.width * MKMetersPerMapPointAtLatitude(MKMapPoint(x: area.midX, y: area.midY).coordinate.latitude) / size.width
    }

    private var map: some View {
        Map(position: $position, interactionModes: options.interactive ? .all : []) {
            if options.showCompare, let compare = model.compareTrack, compare.count > 1 {
                MapPolyline(coordinates: compare)
                    .stroke(Theme.Color.textSecondary.opacity(0.7), lineWidth: 3)
            }
            // The fastest km/mile: a wide casing under the gradient, so the section stands
            // out and keeps its colours.
            if let fastest = overlay.fastest {
                MapPolyline(coordinates: fastest.track)
                    .stroke(Theme.Color.textPrimary.opacity(0.85),
                            style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
            }
            ForEach(model.segments) { segment in
                MapPolyline(coordinates: segment.coordinates)
                    .stroke(ActivityMaps.color(bucket: segment.bucket, count: model.bucketCount), lineWidth: 4)
            }
            if options.showLaps {
                ForEach(model.laps) { lap in
                    Annotation(lap.title, coordinate: lap.coordinate) {
                        Text("\(lap.id + 1)")
                            .font(Theme.Font.pill)
                            .foregroundStyle(Theme.Color.onAccent)
                            .padding(5)
                            .background(Circle().fill(Theme.Color.accent))
                    }
                }
            }
            if let photos = overlay.photos {
                ForEach(photoGroups) { group in
                    Annotation("", coordinate: group.coordinate, anchor: .center) {
                        PhotoMarker(group: group, source: photos.source, isNeeded: seenPhotos.contains(group.id))
                            // The map's own tap opens it too, where that one gets the touch:
                            // opening the same photos twice is opening them once.
                            .onTapGesture { photos.onOpen(group) }
                            .accessibilityAction { photos.onOpen(group) }
                    }
                }
            }
            if let place = overlay.place {
                Annotation("", coordinate: place.coordinate, anchor: .center) {
                    PhotoPlaceMarker(isEstimated: place.source == .estimated)
                }
            }
            if let fastest = overlay.fastest {
                Annotation(fastest.title, coordinate: fastest.start) {
                    FastestFlag(systemImage: "flag")
                }
                Annotation("", coordinate: fastest.end) {
                    FastestFlag(systemImage: "flag.checkered")
                }
            }
            if let selected = overlay.selected {
                Annotation("", coordinate: selected, anchor: .center) {
                    Circle()
                        .fill(Theme.Color.card)
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(Theme.Color.accent, lineWidth: 4))
                        .shadow(radius: 2)
                        .accessibilityHidden(true)
                }
            }
        }
        .mapStyle(mapStyle)
        .onChange(of: model.activityId) {
            position = .automatic
        }
    }

    private var mapStyle: MapStyle {
        switch options.mapType {
        case .standard: return .standard(elevation: .realistic)
        case .satellite: return .imagery(elevation: .realistic)
        case .hybrid: return .hybrid(elevation: .realistic)
        }
    }
}

/// Start and end marker of the fastest km/mile.
private struct FastestFlag: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(Theme.Font.pill)
            .foregroundStyle(Theme.Color.card)
            .padding(5)
            .background(Circle().fill(Theme.Color.textPrimary))
    }
}
