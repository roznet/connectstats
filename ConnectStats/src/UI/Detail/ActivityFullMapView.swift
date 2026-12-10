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
import RZUtils

/// The full map screen pushed from the detail's map card (`designs/ui-modernization.md`
/// §5.2 "Map screen"): gradient field choice, map type, lap markers, legend, compare
/// overlay, wind.
///
/// Not yet carried over from the legacy map (`GCMapViewController`), see the PR brief:
/// tap a point for its values, the lap panel, "fastest unit" markers.
struct ActivityFullMapView: View {
    let activity: GCActivity
    let compare: GCActivity?
    /// Wind direction (degrees, where it comes from) and its text, when recorded.
    let wind: (degrees: Double, text: String)?

    @State private var fieldKey: String?
    @State private var options = ActivityMapOptions(interactive: true,
                                                    mapType: ActivityFullMapView.storedMapType,
                                                    showLaps: true)
    @State private var model: ActivityMapModel?
    @State private var fields: [TrackChartModel.FieldChoice] = []

    var body: some View {
        ZStack(alignment: .bottom) {
            if let model = model {
                ActivityMaps.provider.view(for: model, options: options)
                    .ignoresSafeArea(edges: .bottom)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(alignment: .bottom) {
                if let model = model, let legend = model.legend, let name = model.gradientFieldName {
                    MapLegend(name: name, low: legend.low, high: legend.high, count: model.bucketCount)
                }
                Spacer()
                if let wind = wind {
                    WindBadge(degrees: wind.degrees, text: wind.text)
                }
            }
            .padding(Theme.Spacing.m)
        }
        .accessibilityIdentifier("fullMap")
        .background(Theme.Color.background)
        .navigationTitle(L10n.string("ui.detail.map"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker(L10n.string("ui.map.field"), selection: $fieldKey) {
                        Text(L10n.string("ui.map.field.none")).tag(String?.none)
                        ForEach(fields) { field in
                            Text(field.name).tag(Optional(field.key))
                        }
                    }
                } label: {
                    Image(systemName: "paintpalette")
                }
                .accessibilityLabel(L10n.string("ui.map.field"))
                Menu {
                    Picker(L10n.string("ui.map.type"), selection: $options.mapType) {
                        Text(L10n.string("ui.map.type.standard")).tag(ActivityMapModel.MapType.standard)
                        Text(L10n.string("ui.map.type.satellite")).tag(ActivityMapModel.MapType.satellite)
                        Text(L10n.string("ui.map.type.hybrid")).tag(ActivityMapModel.MapType.hybrid)
                    }
                    Toggle(L10n.string("ui.map.laps"), isOn: $options.showLaps)
                } label: {
                    Image(systemName: "map")
                }
                .accessibilityLabel(L10n.string("ui.map.type"))
            }
        }
        .task(id: fieldKey) {
            await build()
        }
        .onAppear {
            if fields.isEmpty {
                fields = ActivityMapModel.gradientFields(for: activity).map { .init(key: $0.key, name: $0.displayName() ?? $0.key) }
                if fieldKey == nil {
                    fieldKey = TrackChartBuilder.defaultField(in: ActivityMapModel.gradientFields(for: activity),
                                                              activityType: activity.activityType)?.key
                }
            }
        }
        .onChange(of: options.mapType) {
            ActivityFullMapView.storedMapType = options.mapType
        }
    }

    private func build() async {
        let activity = activity
        let compare = compare
        let key = fieldKey
        let system = GCUnit.getGlobalSystem()
        let locale = Locale.autoupdatingCurrent
        let built: ActivityMapModel? = await withCheckedContinuation { continuation in
            GCAppGlobal.worker().async {
                let field = key.flatMap { k in ActivityMapModel.gradientFields(for: activity).first(where: { $0.key == k }) }
                continuation.resume(returning: ActivityMapModel.make(activity: activity, field: field, compare: compare,
                                                                     system: system, locale: locale))
            }
        }
        model = built
    }

    /// Last map type chosen on this screen (the modern screen's own setting).
    static var storedMapType: ActivityMapModel.MapType {
        get { ActivityMapModel.MapType(rawValue: UserDefaults.standard.integer(forKey: "net.ro-z.connectstats.modern.mapType")) ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "net.ro-z.connectstats.modern.mapType") }
    }
}

private struct MapLegend: View {
    let name: String
    let low: String
    let high: String
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Text(name)
                .font(Theme.Font.metricCaption)
                .foregroundStyle(Theme.Color.textSecondary)
            HStack(spacing: Theme.Spacing.s) {
                Text(low)
                HStack(spacing: 0) {
                    ForEach(0..<count, id: \.self) { bucket in
                        Rectangle()
                            .fill(ActivityMaps.color(bucket: bucket, count: count))
                            .frame(width: 18, height: 6)
                    }
                }
                .clipShape(Capsule())
                Text(high)
            }
            .font(Theme.Font.secondary)
            .foregroundStyle(Theme.Color.textPrimary)
        }
        .padding(Theme.Spacing.s)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.pill).fill(Theme.Color.card))
        .accessibilityElement(children: .combine)
    }
}

private struct WindBadge: View {
    let degrees: Double
    let text: String

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            // The arrow points where the wind blows to.
            Image(systemName: "location.north.fill")
                .rotationEffect(.degrees(degrees + 180))
                .foregroundStyle(Theme.Color.accentInk)
            Text(text)
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .padding(Theme.Spacing.s)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.pill).fill(Theme.Color.card))
        .accessibilityElement(children: .combine)
    }
}
