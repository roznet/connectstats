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
import Charts

/// What the detail screen asks its host to do (push a screen, show an alert).
struct ActivityDetailActions {
    var openMap: () -> Void = {}
    var openTrackGraph: (_ fieldKey: String) -> Void = { _ in }
    var openLap: (_ index: Int) -> Void = { _ in }
    var openSet: (_ index: Int) -> Void = { _ in }
    var showText: (_ title: String, _ text: String) -> Void = { _, _ in }
    var selectMorePhotos: () -> Void = {}
    var openSystemSettings: () -> Void = {}
    /// The card of a number.
    var openNumber: (NumberRef) -> Void = { _ in }
}

/// The modern activity detail (`designs/ui-modernization.md` §5.2, PR 116 "Option B"):
/// hero header with KPI tiles, map card, chart card, metric cards, info, weather, health
/// and laps. Reads the store through observation; no model access, no formatting.
struct ActivityDetailScreen: View {
    let store: ActivityDetailStore
    let actions: ActivityDetailActions
    /// The number card of this screen. `nil` in a preview, where nothing can be tapped.
    var numbers: NumberCardStore?
    var numberActions = NumberCardActions()

    var body: some View {
        Group {
            if let model = store.model {
                ActivityDetailContent(model: model, map: store.map, chart: store.chart, photos: store.photos,
                                      photoSource: store.photoSource,
                                      onSelectChartField: { store.selectChartField($0) },
                                      onSelectLapChoice: { store.selectLapChoice($0) },
                                      actions: actions)
                    .refreshable { await store.refresh() }
            } else {
                ContentUnavailableView(L10n.string("ui.detail.empty"), systemImage: "figure.run",
                                       description: Text(L10n.string("ui.detail.empty.detail")))
            }
        }
        .numberCard(numbers, actions: numberActions)
        .background(Theme.Color.background.ignoresSafeArea())
        .onChange(of: store.model?.activityId) { _, id in
            if let id {
                numbers?.move(to: .activity(id: id))
            } else {
                numbers?.close()
            }
        }
        // The track brings a graph and laps
        .onChange(of: store.model?.isLoadingTrack) { numbers?.rebuild() }
    }
}

/// The screen for fixed models, so snapshot tests need no store.
struct ActivityDetailContent: View {
    let model: ActivityDetailModel
    let map: ActivityMapModel?
    let chart: TrackChartModel?
    var photos: ActivityPhotosModel?
    var photoSource: ActivityPhotoSource?
    var onSelectChartField: (String) -> Void = { _ in }
    var onSelectLapChoice: (Int) -> Void = { _ in }
    var actions = ActivityDetailActions()

    private var sportColor: Color { Theme.Color.sport(model.header.sport) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                HeroHeader(header: model.header, onOpen: openNumber)
                if model.isLoadingTrack {
                    HStack(spacing: Theme.Spacing.s) {
                        ProgressView()
                        Text(L10n.string("ui.detail.loading"))
                            .font(Theme.Font.secondary)
                            .foregroundStyle(Theme.Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Theme.Spacing.s)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("trackLoading")
                }
                if model.isTrackUnavailable {
                    DetailCard { TrackUnavailableText() }
                }
                if model.hasMap, let map = map {
                    Button(action: actions.openMap) {
                        ActivityMaps.provider.view(for: map, options: ActivityMapOptions())
                            .frame(height: 200)
                            .allowsHitTesting(false)
                            // MapKit's view still took the touch with hit testing off, so the
                            // button never fired (found by the UI tests, #152): a clear layer on
                            // top takes it for the button.
                            .overlay(Color.clear.contentShape(Rectangle()))
                            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
                            .overlay(cardBorder)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.string("ui.detail.map.open"))
                    .accessibilityIdentifier("detailMap")
                }
                if let photos = photos, let photoSource = photoSource {
                    PhotosCard(model: photos, source: photoSource, map: map, onSelectMore: actions.selectMorePhotos,
                               onOpenSystemSettings: actions.openSystemSettings)
                        // What is unfolded or open is of this activity
                        .id(photos.activityId)
                }
                if let chart = chart {
                    ChartCard(chart: chart, sportColor: sportColor,
                              onSelectField: onSelectChartField,
                              onOpen: { actions.openTrackGraph(chart.fieldKey) })
                }
                if !model.groups.isEmpty {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: Theme.Spacing.m)],
                              alignment: .leading, spacing: Theme.Spacing.m) {
                        ForEach(model.groups) { group in
                            MetricGroupCard(group: group, onOpen: { openNumber(group.id) }, onOpenGraph: actions.openTrackGraph)
                        }
                    }
                }
                if !model.info.isEmpty {
                    InfoCard(rows: model.info, onShow: actions.showText)
                }
                if let weather = model.weather {
                    WeatherCard(weather: weather)
                }
                // Health section: the extension point for health data
                // (`ActivityDetailModel.HealthItem`, `HealthItemSource`).
                if !model.health.isEmpty {
                    HealthCard(items: model.health, onOpen: actions.openNumber)
                }
                if let muscles = model.muscles {
                    MuscleCard(model: muscles, color: sportColor)
                        // The choice and the open muscle are of this activity
                        .id(model.activityId)
                }
                if let strength = model.strength {
                    ExercisesCard(strength: strength, sportColor: sportColor, onOpenSet: actions.openSet)
                        // The order and the open exercises are of this activity
                        .id(model.activityId)
                }
                if let laps = model.laps {
                    LapsCard(laps: laps, sportColor: sportColor,
                             onSelectChoice: onSelectLapChoice, onOpenLap: actions.openLap)
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
        }
        .accessibilityIdentifier("activityDetail")
        .background(
            // Sport tint behind the top of the screen: decoration only, no text sits on it
            // directly (the hero card is opaque).
            LinearGradient(colors: [sportColor.opacity(0.18), Theme.Color.background],
                           startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
        )
    }

    private func openNumber(_ fieldKey: String) {
        actions.openNumber(model.number(fieldKey))
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
            .strokeBorder(Theme.Color.cardBorder, lineWidth: 1)
    }
}

// MARK: - Cards

/// Card background and border shared by the detail cards.
struct DetailCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            content
        }
        .padding(Theme.Spacing.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Color.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Color.cardBorder, lineWidth: 1)
        )
    }
}

/// The server had no track file (#176): why there is no map or chart, and what to do.
struct TrackUnavailableText: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            Label(L10n.string("ui.track.unavailable"), systemImage: "map")
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textPrimary)
            Text(L10n.string("ui.track.unavailable.detail"))
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("trackUnavailable")
    }
}

struct CardTitle: View {
    let text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol = symbol {
                Image(systemName: symbol)
            }
            Text(text)
        }
        .font(Theme.Font.metricCaption)
        .textCase(.uppercase)
        .foregroundStyle(Theme.Color.textSecondary)
    }
}

private struct HeroHeader: View {
    let header: ActivityDetailModel.Header
    let onOpen: (String) -> Void

    private var sportColor: Color { Theme.Color.sport(header.sport) }

    var body: some View {
        DetailCard {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: header.symbolName)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(sportColor)
                    .frame(width: 44, height: 44)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Radius.badge, style: .continuous)
                            .fill(sportColor.opacity(Theme.Opacity.pillTint))
                    )
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(header.title)
                        .font(.title3.weight(.bold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(2)
                    Text(header.dateText)
                        .font(Theme.Font.cardSubtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                    if let location = header.location {
                        Label(location, systemImage: "mappin.and.ellipse")
                            .font(Theme.Font.cardSubtitle)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Text(header.typeName)
                    .font(Theme.Font.pill)
                    .foregroundStyle(sportColor)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(sportColor.opacity(Theme.Opacity.pillTint)))
            }
            .accessibilityElement(children: .combine)
            if !header.kpis.isEmpty {
                Rectangle().fill(Theme.Color.cardBorder).frame(height: 1)
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading),
                                    GridItem(.flexible(), alignment: .leading)],
                          alignment: .leading, spacing: Theme.Spacing.m) {
                    ForEach(Array(header.kpis.enumerated()), id: \.offset) { _, kpi in
                        if let key = kpi.fieldKey {
                            Button { onOpen(key) } label: { KpiTile(metric: kpi) }
                                .buttonStyle(.plain)
                                .accessibilityHint(L10n.string("ui.number.hint"))
                                .accessibilityIdentifier("kpi-\(key)")
                        } else {
                            KpiTile(metric: kpi)
                        }
                    }
                }
            }
        }
    }
}

private struct KpiTile: View {
    let metric: ActivityRowModel.Metric

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: 4) {
                Text(metric.caption)
                    .font(Theme.Font.metricCaption)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.Color.textSecondary)
                if metric.fieldKey != nil {
                    NumberTapMark()
                }
            }
            ValueText(value: metric.value, font: Theme.Font.summaryHeadline)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Value and unit, styled apart. A missing value is a dash, never 0.
private struct ValueText: View {
    let value: FormattedMetric?
    var font: Font = Theme.Font.metricValue
    var color: Color = Theme.Color.textPrimary

    var body: some View {
        if let value = value {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value.value)
                    .font(font)
                    .foregroundStyle(color)
                if !value.unit.isEmpty {
                    Text(value.unit)
                        .font(Theme.Font.metricUnit)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        } else {
            Text("—")
                .font(font)
                .foregroundStyle(Theme.Color.textSecondary)
        }
    }
}

private struct ChartCard: View {
    let chart: TrackChartModel
    let sportColor: Color
    let onSelectField: (String) -> Void
    let onOpen: () -> Void

    var body: some View {
        DetailCard {
            HStack {
                Menu {
                    ForEach(chart.fields) { field in
                        Button {
                            onSelectField(field.key)
                        } label: {
                            if field.key == chart.fieldKey {
                                Label(field.name, systemImage: "checkmark")
                            } else {
                                Text(field.name)
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(chart.fieldName)
                        Image(systemName: "chevron.up.chevron.down")
                    }
                    .font(Theme.Font.chip)
                    .foregroundStyle(Theme.Color.accentInk)
                }
                Spacer()
                Button(action: onOpen) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .foregroundStyle(Theme.Color.accentInk)
                }
                .accessibilityLabel(L10n.string("ui.detail.graph.open"))
                .accessibilityIdentifier("detailChartOpen")
            }
            Chart {
                ForEach(chart.comparePoints) { point in
                    LineMark(x: .value("min", point.x), y: .value(chart.unit, point.y),
                             series: .value("series", "compare"))
                        .foregroundStyle(Theme.Color.textSecondary.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
                ForEach(chart.points) { point in
                    LineMark(x: .value("min", point.x), y: .value(chart.unit, point.y),
                             series: .value("series", "activity"))
                        .foregroundStyle(sportColor)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
            }
            .chartYScale(domain: .automatic(includesZero: false, reversed: chart.reversed))
            .chartXAxisLabel(L10n.string("ui.detail.graph.minutes"))
            .chartYAxisLabel(chart.unit)
            .frame(height: 160)
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
        }
    }
}

/// A tap opens the card of the number, the graph button its graph, in one tap as before.
private struct MetricGroupCard: View {
    let group: ActivityDetailModel.MetricGroup
    let onOpen: () -> Void
    let onOpenGraph: (String) -> Void

    /// Enough for a finger, in the corner of the card.
    private static let graphButton: CGFloat = 44

    var body: some View {
        Button(action: onOpen) { card }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.string("ui.number.hint"))
            .accessibilityIdentifier("metricGroup-\(group.id)")
            .overlay(alignment: .topTrailing) {
                if let key = group.graphFieldKey {
                    Button { onOpenGraph(key) } label: {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.subheadline)
                            .foregroundStyle(Theme.Color.accentInk)
                            .frame(width: Self.graphButton, height: Self.graphButton)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(L10n.string("ui.detail.graph.open")), \(group.title)")
                    .accessibilityIdentifier("metricGraph-\(group.id)")
                }
            }
    }

    private var card: some View {
        DetailCard {
            HStack(spacing: 4) {
                CardTitle(text: group.title)
                NumberTapMark()
                Spacer(minLength: group.graphFieldKey == nil ? 0 : Self.graphButton - Theme.Spacing.m)
            }
            ValueText(value: group.value)
            ForEach(group.rows) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.label)
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(row.value.text)
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct InfoCard: View {
    let rows: [ActivityDetailModel.InfoRow]
    let onShow: (String, String) -> Void

    var body: some View {
        DetailCard {
            CardTitle(text: L10n.string("ui.detail.info"), symbol: "info.circle")
            ForEach(rows) { row in
                Button {
                    onShow(row.label, row.text)
                } label: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(row.label)
                            .font(Theme.Font.metricCaption)
                            .foregroundStyle(Theme.Color.textSecondary)
                        Text(row.text)
                            .font(.subheadline)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct WeatherCard: View {
    let weather: ActivityDetailModel.Weather

    var body: some View {
        DetailCard {
            CardTitle(text: L10n.string("ui.detail.weather"), symbol: "cloud.sun")
            HStack(alignment: .center, spacing: Theme.Spacing.m) {
                if let icon = weather.icon {
                    Image(uiImage: icon)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    if let temperature = weather.temperature {
                        ValueText(value: temperature, font: Theme.Font.summaryHeadline)
                    }
                    if let summary = weather.summary {
                        Text(summary)
                            .font(.subheadline)
                            .foregroundStyle(Theme.Color.textPrimary)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                    if let wind = weather.wind {
                        Label(wind, systemImage: "wind")
                    }
                    if let humidity = weather.humidity {
                        Label(humidity.text, systemImage: "humidity")
                    }
                    if let feelsLike = weather.feelsLike {
                        Text(String(format: L10n.string("ui.detail.weather.feelslike"), feelsLike.text))
                    }
                }
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
            }
            .accessibilityElement(children: .combine)
            if let credit = weather.credit {
                WeatherCreditLink(credit: credit)
            }
        }
    }
}

/// Required by the weather sources, wherever their data is shown.
struct WeatherCreditLink: View {
    let credit: WeatherCredit

    var body: some View {
        Link(credit.text, destination: credit.url)
            .font(.caption)
            .foregroundStyle(Theme.Color.textSecondary)
    }
}

private struct HealthCard: View {
    let items: [ActivityDetailModel.HealthItem]
    let onOpen: (NumberRef) -> Void

    var body: some View {
        DetailCard {
            CardTitle(text: L10n.string("ui.detail.health"), symbol: "heart.text.square")
            ForEach(items) { item in
                if let number = item.number {
                    Button { onOpen(number) } label: { row(item) }
                        .buttonStyle(.plain)
                        .accessibilityHint(L10n.string("ui.number.hint"))
                        .accessibilityIdentifier("healthItem-\(item.id)")
                } else {
                    row(item)
                }
            }
        }
    }

    private func row(_ item: ActivityDetailModel.HealthItem) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(item.label)
                .font(.subheadline)
                .foregroundStyle(Theme.Color.textPrimary)
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 0) {
                ValueText(value: item.value)
                if let detail = item.detail {
                    Text(detail)
                        .font(Theme.Font.cardSubtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            if item.number != nil {
                NumberTapMark()
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct LapsCard: View {
    let laps: ActivityDetailModel.Laps
    let sportColor: Color
    let onSelectChoice: (Int) -> Void
    let onOpenLap: (Int) -> Void

    var body: some View {
        DetailCard {
            HStack {
                CardTitle(text: laps.title, symbol: "flag.checkered")
                Spacer()
                if laps.choices.isEmpty {
                    Text(laps.choiceName)
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                } else {
                    Menu {
                        ForEach(Array(laps.choices.enumerated()), id: \.offset) { index, name in
                            Button {
                                onSelectChoice(index)
                            } label: {
                                if index == laps.selectedChoice {
                                    Label(name, systemImage: "checkmark")
                                } else {
                                    Text(name)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(laps.choiceName)
                            Image(systemName: "chevron.up.chevron.down")
                        }
                        .font(Theme.Font.chip)
                        .foregroundStyle(Theme.Color.accentInk)
                    }
                    .accessibilityLabel(L10n.string("ui.detail.laps.choice"))
                }
            }
            ForEach(laps.rows) { lap in
                Button { onOpenLap(lap.id) } label: {
                    LapRow(lap: lap, sportColor: sportColor)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lapRow-\(lap.id)")
                if lap.id != laps.rows.last?.id {
                    Rectangle().fill(Theme.Color.cardBorder).frame(height: 1)
                }
            }
        }
    }
}

struct LapRow: View {
    let lap: LapRowModel
    let sportColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(lap.title)
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(lap.distance?.text ?? "—")
                Text(lap.duration?.text ?? "—")
                    .frame(minWidth: 56, alignment: .trailing)
            }
            .font(Theme.Font.secondary)
            .foregroundStyle(Theme.Color.textPrimary)
            HStack(spacing: Theme.Spacing.s) {
                if let stroke = lap.stroke {
                    Text(stroke)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                // Relative speed bar: decoration, the speed itself is the text next to it.
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Theme.Color.cardBorder)
                        if let relative = lap.relativeSpeed {
                            Capsule().fill(sportColor)
                                .frame(width: max(4, geo.size.width * relative))
                        }
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
                Text(lap.speed?.text ?? "")
                    .foregroundStyle(Theme.Color.textPrimary)
                if let secondary = lap.secondary {
                    Text(secondary.text)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                if let tertiary = lap.tertiary {
                    Text(tertiary.text)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            .font(Theme.Font.secondary)
            .lineLimit(1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
