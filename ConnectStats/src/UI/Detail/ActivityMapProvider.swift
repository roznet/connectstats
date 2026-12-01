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

/// How a map is shown: an inline card (no interaction, tap opens the full map) or the
/// full map screen.
struct ActivityMapOptions: Equatable {
    var interactive = false
    var mapType: ActivityMapModel.MapType = .standard
    var showLaps = false
}

/// Draws an `ActivityMapModel` (`designs/ui-modernization.md` §4.6). Providers only draw:
/// gradient buckets, lap markers and bounds come from the model's builder, so a Google
/// provider would be one new type and no screen change.
protocol ActivityMapProvider {
    func view(for model: ActivityMapModel, options: ActivityMapOptions) -> AnyView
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
    func view(for model: ActivityMapModel, options: ActivityMapOptions) -> AnyView {
        AnyView(AppleActivityMapView(model: model, options: options))
    }
}

private struct AppleActivityMapView: View {
    let model: ActivityMapModel
    let options: ActivityMapOptions

    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position, interactionModes: options.interactive ? .all : []) {
            if let compare = model.compareTrack, compare.count > 1 {
                MapPolyline(coordinates: compare)
                    .stroke(Theme.Color.textSecondary.opacity(0.7), lineWidth: 3)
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
