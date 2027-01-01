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
import CoreLocation
import RZUtils

/// The full map screen pushed from the detail's map card (`designs/ui-modernization.md`
/// §5.2 "Map screen"): gradient field choice, map type, lap markers, legend, compare
/// overlay, wind, tap a point for its values, the fastest km/mile (issue #169) and the photos
/// (issue #206).
///
/// Not carried over from the classic map, deleted in #197: the lap panel.
struct ActivityFullMapView: View {
    let activity: GCActivity
    let compare: GCActivity?
    /// Wind direction (degrees, where it comes from) and its text, when recorded.
    let wind: (degrees: Double, text: String, credit: WeatherCredit?)?
    /// Has the photos of the activity, which can come after the map is open.
    let store: ActivityDetailStore

    /// Metres a point of the screen covers. A class: zooming must not draw the screen again.
    private final class Scale {
        var metersPerPoint: Double?
    }

    @State private var fieldKey: String?
    @State private var options = ActivityMapOptions(interactive: true,
                                                    mapType: ActivityFullMapView.storedMapType,
                                                    showLaps: true)
    @State private var model: ActivityMapModel?
    @State private var fields: [TrackChartModel.FieldChoice] = []
    /// Tap lookup and values, built once per activity off the main thread.
    @State private var selection: MapSelectionData?
    @State private var tapped: MapTrackPoint?
    @State private var showFastest = false
    @State private var fastest: FastestWindow?
    /// Calculated, and there is none (shorter than a km or mile): the card says so.
    @State private var fastestMissing = false
    @State private var showPhotos = ActivityFullMapView.storedShowPhotos
    @State private var scale = Scale()
    @State private var photoGroups: [PhotoMapGroup] = []
    @State private var openedPhotos: PhotoPages?

    var body: some View {
        ZStack(alignment: .bottom) {
            if let model = model {
                ActivityMaps.provider.view(for: model, options: options,
                                           overlay: ActivityMapOverlay(selected: tapped?.coordinate,
                                                                       fastest: showFastest ? fastest : nil,
                                                                       photos: photos,
                                                                       onScale: { onScale($0) }),
                                           onTap: onTap)
                    .ignoresSafeArea(edges: .bottom)
            } else if trackState == .unavailable {
                DetailCard { TrackUnavailableText() }
                    .padding(Theme.Spacing.l)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if trackState == .missing {
                // Only if the track went away while the map is open: without one the detail has no map to open
                Text(L10n.string("ui.track.unavailable"))
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            VStack(spacing: Theme.Spacing.s) {
                if let card = pointCard {
                    PointCard(card: card) { tapped = nil }
                } else if showFastest, let fastest = fastest {
                    FastestCard(title: fastest.title, time: fastest.time, subtitle: fastest.subtitle)
                } else if showFastest, fastestMissing, let selection = selection {
                    FastestCard(title: selection.fastestTitle, time: nil, subtitle: selection.strings.fastestNone)
                }
                HStack(alignment: .bottom) {
                    if let model = model, let legend = model.legend, let name = model.gradientFieldName {
                        MapLegend(name: name, low: legend.low, high: legend.high, count: model.bucketCount)
                    }
                    Spacer()
                    if let wind = wind {
                        WindBadge(degrees: wind.degrees, text: wind.text, credit: wind.credit)
                    }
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
                    if let selection = selection, selection.distanceUnit != nil {
                        Toggle(selection.fastestTitle, isOn: $showFastest)
                    }
                    if !locatedPhotos.isEmpty {
                        Toggle(L10n.string("ui.map.photos"), isOn: $showPhotos)
                            .accessibilityIdentifier("mapShowPhotos")
                    }
                } label: {
                    Image(systemName: "map")
                }
                .accessibilityLabel(L10n.string("ui.map.type"))
                .accessibilityIdentifier("mapMenu")
            }
        }
        .task(id: BuildKey(fieldKey: fieldKey, track: trackState)) {
            await build()
        }
        .task(id: trackState) {
            await buildSelection()
        }
        .task(id: showFastest) {
            if showFastest, fastest == nil, !fastestMissing {
                await buildFastest()
            }
        }
        .onAppear { loadFields() }
        .onChange(of: trackState) { loadFields() }
        .onChange(of: options.mapType) {
            ActivityFullMapView.storedMapType = options.mapType
        }
        .onChange(of: showPhotos) {
            ActivityFullMapView.storedShowPhotos = showPhotos
            groupPhotos()
        }
        .onChange(of: locatedPhotos) { groupPhotos() }
        .fullScreenCover(item: $openedPhotos) { pages in
            if let source = store.photoSource {
                PhotoViewer(pages: pages, map: model ?? .empty(activityId: activity.activityId), source: source)
            }
        }
    }

    // MARK: - Photos

    /// Of the shown activity only, never of the compare one.
    private var locatedPhotos: [ActivityPhotosModel.Photo] {
        guard let photos = store.photos, photos.activityId == activity.activityId else { return [] }
        return photos.located
    }

    private var photos: ActivityMapPhotos? {
        guard let source = store.photoSource, !photoGroups.isEmpty else { return nil }
        return ActivityMapPhotos(groups: photoGroups, source: source) { group in
            // A single photo opens among the others, a group on its own photos
            let pages = group.photos.count > 1 ? group.photos : locatedPhotos
            openedPhotos = PhotoPages(photos: pages, selection: group.id)
        }
    }

    private func onScale(_ metersPerPoint: Double) {
        scale.metersPerPoint = metersPerPoint
        groupPhotos()
    }

    /// Empty until the map has said how much it shows.
    private func groupPhotos() {
        var groups: [PhotoMapGroup] = []
        if showPhotos, let metersPerPoint = scale.metersPerPoint {
            groups = PhotoGrouping.groups(locatedPhotos, within: metersPerPoint * PhotoMarker.size * 1.2)
        }
        if groups != photoGroups {
            photoGroups = groups
        }
    }

    // MARK: - Track

    private enum TrackState { case ready, loading, unavailable, missing }

    /// From the summary of the detail screen, which follows a track that arrives, or that the server doesn't
    /// have, while the map is open.
    private var trackState: TrackState {
        guard let shown = store.model, shown.activityId == activity.activityId else { return .ready }
        if shown.isTrackUnavailable { return .unavailable }
        if shown.hasNoTrack { return .missing }
        return shown.isLoadingTrack ? .loading : .ready
    }

    /// Built again when the track arrives, not only for another field.
    private struct BuildKey: Hashable {
        let fieldKey: String?
        let track: TrackState
    }

    private func loadFields() {
        guard fields.isEmpty else { return }
        let gradients = ActivityMapModel.gradientFields(for: activity)
        fields = gradients.map { .init(key: $0.key, name: $0.displayName() ?? $0.key) }
        if fieldKey == nil {
            fieldKey = TrackChartBuilder.defaultField(in: gradients, activityType: activity.activityType)?.key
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

    /// The card for the tapped point, values formatted now (the colour field first).
    private var pointCard: MapPointCard? {
        guard let tapped = tapped, let selection = selection else { return nil }
        return selection.card(for: tapped, firstKey: fieldKey, formatter: MetricFormatter.current())
    }

    /// Taps select a point once the lookup is built.
    private var onTap: ActivityMapTap? {
        guard selection != nil else { return nil }
        return { coordinate, tolerance in
            select(coordinate, tolerance: tolerance)
        }
    }

    /// A tap near the track selects the closest point; a tap away from it clears.
    private func select(_ coordinate: CLLocationCoordinate2D, tolerance: Double) {
        guard let selection = selection else { return }
        tapped = selection.index.nearest(to: coordinate, within: tolerance)
    }

    private func buildSelection() async {
        guard selection == nil else { return }
        let activity = activity
        let locale = Locale.autoupdatingCurrent
        let built: MapSelectionData? = await withCheckedContinuation { continuation in
            GCAppGlobal.worker().async {
                continuation.resume(returning: MapSelectionData.make(activity: activity, locale: locale))
            }
        }
        selection = built
    }

    private func buildFastest() async {
        guard let selection = selection else { return }
        let activity = activity
        let formatter = MetricFormatter.current()
        let built: FastestWindow? = await withCheckedContinuation { continuation in
            GCAppGlobal.worker().async {
                continuation.resume(returning: selection.makeFastest(activity: activity, formatter: formatter))
            }
        }
        fastest = built
        fastestMissing = built == nil
    }

    /// Last map type chosen on this screen (the modern screen's own setting).
    static var storedMapType: ActivityMapModel.MapType {
        get { ActivityMapModel.MapType(rawValue: UserDefaults.standard.integer(forKey: "net.ro-z.connectstats.modern.mapType")) ?? .standard }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "net.ro-z.connectstats.modern.mapType") }
    }

    /// Off until the user turns it on, then remembered for every activity.
    static var storedShowPhotos: Bool {
        get { UserDefaults.standard.bool(forKey: "net.ro-z.connectstats.modern.mapPhotos") }
        set { UserDefaults.standard.set(newValue, forKey: "net.ro-z.connectstats.modern.mapPhotos") }
    }
}

/// Values at the tapped point.
private struct PointCard: View {
    let card: MapPointCard
    let onClose: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 92), alignment: .leading)]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            HStack {
                Text(card.title)
                    .font(Theme.Font.cardTitle.monospacedDigit())
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                .accessibilityLabel(L10n.string("ui.map.point.close"))
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: Theme.Spacing.s) {
                ForEach(card.values) { row in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(row.label)
                            .font(Theme.Font.metricCaption)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text(row.value.value)
                                .font(Theme.Font.metricValue)
                                .foregroundStyle(Theme.Color.textPrimary)
                            Text(row.value.unit)
                                .font(Theme.Font.metricUnit)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        .lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Text(card.footnote)
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .padding(Theme.Spacing.m)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.Color.card))
        .accessibilityIdentifier("mapPointCard")
    }
}

/// The fastest km/mile: its time and where it starts, or that there is none.
private struct FastestCard: View {
    let title: String
    let time: String?
    let subtitle: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(title)
                    .font(Theme.Font.metricCaption)
                    .foregroundStyle(Theme.Color.textSecondary)
                if let time = time {
                    Text(time)
                        .font(Theme.Font.summaryHeadline)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                Text(subtitle)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            Spacer()
        }
        .padding(Theme.Spacing.m)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.card).fill(Theme.Color.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("mapFastestCard")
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
    let credit: WeatherCredit?

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: Theme.Spacing.s) {
                // The arrow points where the wind blows to.
                Image(systemName: "location.north.fill")
                    .rotationEffect(.degrees(degrees + 180))
                    .foregroundStyle(Theme.Color.accentInk)
                Text(text)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            .accessibilityElement(children: .combine)
            if let credit {
                WeatherCreditLink(credit: credit)
            }
        }
        .padding(Theme.Spacing.s)
        .background(RoundedRectangle(cornerRadius: Theme.Radius.pill).fill(Theme.Color.card))
    }
}
