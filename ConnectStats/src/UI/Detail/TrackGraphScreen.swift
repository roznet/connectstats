//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import SwiftUI
import RZUtils
import RZChartSpec
import RZCharts

/// Colours of the track graph: the theme, in `TrackChartSpecBuilder.Palette` order.
enum TrackGraphStyle {
    static var style: ChartStyle {
        var palette: [Color] = [Theme.color(.chart1), Theme.color(.chart3), Theme.Color.accentInk,
                                Theme.Color.textSecondary, .clear]
        palette += strokeColors
        return ChartStyle(palette: palette,
                          // Blue (low, slow) to red (high, fast), as the legacy rainbow.
                          gradient: (0..<8).map { Color(hue: 0.66 * (1 - Double($0) / 7), saturation: 0.85, brightness: 0.9) },
                          secondary: Theme.Color.textSecondary, card: Theme.Color.card, border: Theme.Color.cardBorder)
    }

    /// By `gcSwimStrokeType`: free, back, breast, fly, other, mixed.
    static let strokeColors: [Color] = [Theme.color(.chart1), Theme.color(.chart2), Theme.color(.chart3),
                                        Theme.color(.sportFitness), Theme.color(.sportOther), Theme.color(.sportHiking)]

    static var gradient: [Color] { style.gradient }
}

/// The track graph screen, and the lap and swim lap screens (`lapIndex` set): one chart
/// built by `TrackGraphBuilder`, drawn by the rzutils `ChartView` (horizontal scroll, x
/// zoom, y fitted to what is visible, ruler on touch and hold, double tap to reset).
struct TrackGraphScreen: View {
    @Bindable var store: TrackGraphStore
    /// The card of the lap's numbers.
    let numbers: NumberCardStore
    let numberActions: NumberCardActions

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                if let lap = store.lap, let row = lap.row {
                    DetailCard {
                        LapRow(lap: row, sportColor: Theme.color(.chart1))
                    }
                }
                if let set = store.set {
                    Text(set.subtitle)
                        .font(Theme.Font.cardSubtitle)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .accessibilityIdentifier("setPosition")
                }
                chartCard
                if let lap = store.lap {
                    LapValues(lap: lap) { key in
                        numbers.open(NumberRef(fieldKey: key, typeKey: store.activity.activityType,
                                               place: .lap(activityId: store.activity.activityId, index: lap.lapIndex)))
                    }
                }
                if let set = store.set {
                    StrengthSetValues(set: set)
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
        }
        .accessibilityIdentifier("trackGraph")
        .numberCard(numbers, actions: numberActions)
        .onChange(of: store.lap?.lapIndex) { _, index in
            if let index {
                numbers.move(to: .lap(activityId: store.activity.activityId, index: index))
            }
        }
        .background(Theme.Color.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .onAppear { store.start() }
    }

    private var title: String {
        if let lap = store.lap, let row = lap.row {
            return row.title
        }
        if let set = store.set {
            return set.title
        }
        return store.model?.title ?? L10n.string("ui.graph.title")
    }

    // MARK: Chart

    @ViewBuilder
    private var chartCard: some View {
        DetailCard {
            if let model = store.model {
                controls(model)
                if let spec = model.spec {
                    ChartView(spec: spec, style: TrackGraphStyle.style)
                        // ChartView keeps its zoom in @State: a new configuration starts afresh.
                        .id(ChartIdentity(activityId: model.activityId, config: model.config))
                        .frame(height: 320)
                        .accessibilityLabel(model.title)
                    if let legend = model.legend {
                        LegendView(legend: legend)
                    }
                    Text(L10n.string("ui.graph.help"))
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(L10n.string("ui.graph.empty"))
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            } else if store.isTrackUnavailable {
                TrackUnavailableText()
            } else if store.isEmpty {
                Text(L10n.string("ui.graph.empty"))
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 320)
            }
        }
    }

    /// What makes a new chart, which starts unzoomed (`ChartView` keeps its zoom in
    /// `@State`). Smoothing and lap bands keep the zoom.
    struct ChartIdentity: Hashable {
        let activityId: String
        let fieldKey: String?
        let secondKey: String?
        let secondRole: TrackGraphConfig.SecondRole
        let view: TrackGraphConfig.View
        let distanceAxis: Bool
        let lapIndex: Int?
        let setIndex: Int?

        init(activityId: String, config: TrackGraphConfig) {
            self.activityId = activityId
            fieldKey = config.fieldKey
            secondKey = config.secondKey
            secondRole = config.secondRole
            view = config.view
            distanceAxis = config.distanceAxis
            lapIndex = config.lapIndex
            setIndex = config.setIndex
        }
    }

    @ViewBuilder
    private func controls(_ model: TrackGraphModel) -> some View {
        HStack(spacing: Theme.Spacing.m) {
            fieldMenu(model, selected: model.config.fieldKey, color: Theme.color(.chart1), allowsNone: false) { key in
                store.update { $0.fieldKey = key }
            }
            if model.config.view == .line {
                fieldMenu(model, selected: model.config.secondKey, color: Theme.color(.chart3), allowsNone: true) { key in
                    store.update { $0.secondKey = key }
                }
            }
            Spacer(minLength: 0)
            if store.isBuilding {
                ProgressView().controlSize(.small)
            }
        }
        if model.config.view == .line, model.config.secondKey != nil {
            Picker(L10n.string("ui.graph.second.role"), selection: Binding(
                get: { model.config.secondRole },
                set: { role in store.update { $0.secondRole = role } })) {
                    ForEach(TrackGraphConfig.SecondRole.allCases, id: \.self) { role in
                        Text(L10n.string("ui.graph.second.\(role.rawValue)")).tag(role)
                    }
                }
                .pickerStyle(.segmented)
        }
    }

    private func fieldMenu(_ model: TrackGraphModel, selected: String?, color: Color, allowsNone: Bool,
                           pick: @escaping (String?) -> Void) -> some View {
        Menu {
            if allowsNone {
                Button { pick(nil) } label: {
                    check(L10n.string("ui.graph.second.none"), selected == nil)
                }
            }
            ForEach(model.fields) { field in
                if !(allowsNone && field.key == model.config.fieldKey) {
                    Button { pick(field.key) } label: { check(field.name, field.key == selected) }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(model.fields.first { $0.key == selected }?.name
                     ?? L10n.string(allowsNone ? "ui.graph.second.add" : "ui.graph.title"))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
            }
            .font(Theme.Font.chip)
            .foregroundStyle(color)
        }
    }

    @ViewBuilder
    private func check(_ text: String, _ on: Bool) -> some View {
        if on {
            Label(text, systemImage: "checkmark")
        } else {
            Text(text)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if store.config.lapIndex != nil || store.config.setIndex != nil {
            let isSet = store.config.setIndex != nil
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { store.previousLap() } label: { Image(systemName: "chevron.left") }
                    .disabled(!store.canGoToPreviousLap)
                    .accessibilityLabel(L10n.string(isSet ? "ui.strength.previous" : "ui.lap.previous"))
                Button { store.nextLap() } label: { Image(systemName: "chevron.right") }
                    .disabled(!store.canGoToNextLap)
                    .accessibilityLabel(L10n.string(isSet ? "ui.strength.next" : "ui.lap.next"))
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                viewMenu
                Divider()
                Picker(L10n.string("ui.graph.x"), selection: Binding(
                    get: { store.config.distanceAxis },
                    set: { value in store.update { $0.distanceAxis = value } })) {
                        Text(L10n.string("ui.graph.x.time")).tag(false)
                        Text(L10n.string("ui.graph.x.distance")).tag(true)
                    }
                Menu(L10n.string("ui.graph.smoothing")) {
                    ForEach(TrackGraphConfig.smoothingChoices, id: \.self) { choice in
                        Button { store.update { $0.smoothing = choice } } label: {
                            check(smoothingName(choice), store.config.smoothing == choice)
                        }
                    }
                }
                Toggle(L10n.string("ui.graph.laps"), isOn: Binding(
                    get: { store.config.showLaps },
                    set: { value in store.update { $0.showLaps = value } }))
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .accessibilityLabel(L10n.string("ui.graph.options"))
        }
    }

    @ViewBuilder
    private var viewMenu: some View {
        let views = store.model?.views ?? [.line]
        Picker(L10n.string("ui.graph.view"), selection: Binding(
            get: { store.config.view },
            set: { view in store.update { $0.view = view } })) {
                ForEach(views, id: \.self) { view in
                    Text(L10n.string("ui.graph.view.\(view.rawValue)")).tag(view)
                }
            }
    }

    private func smoothingName(_ choice: TrackGraphConfig.Smoothing) -> String {
        switch choice {
        case .auto:
            let window = store.model?.autoWindow ?? 0
            return window > 0 ? String(format: L10n.string("ui.graph.smoothing.auto.n"), window)
                              : L10n.string("ui.graph.smoothing.auto")
        case .off:
            return L10n.string("ui.graph.smoothing.off")
        case .samples(let n):
            return String(format: L10n.string("ui.graph.smoothing.samples"), n)
        }
    }
}

// MARK: - Legend

private struct LegendView: View {
    let legend: TrackGraphModel.Legend

    var body: some View {
        switch legend {
        case let .scale(name, low, high):
            HStack(spacing: Theme.Spacing.s) {
                Text(name)
                Text(low)
                LinearGradient(colors: TrackGraphStyle.gradient, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 6)
                    .clipShape(Capsule())
                    .accessibilityHidden(true)
                Text(high)
            }
            .font(Theme.Font.secondary)
            .foregroundStyle(Theme.Color.textSecondary)
        case let .strokes(strokes):
            HStack(spacing: Theme.Spacing.m) {
                ForEach(strokes, id: \.colorIndex) { stroke in
                    HStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(TrackGraphStyle.style.palette[stroke.colorIndex])
                            .frame(width: 10, height: 10)
                        Text(stroke.name)
                    }
                }
            }
            .font(Theme.Font.secondary)
            .foregroundStyle(Theme.Color.textSecondary)
        }
    }
}

// MARK: - Lap values

private struct LapValues: View {
    let lap: LapDetailModel
    let onOpen: (String) -> Void
    @State private var showLengths = true

    var body: some View {
        if !lap.lengths.isEmpty {
            Picker(L10n.string("ui.lap.show"), selection: $showLengths) {
                Text(L10n.string("ui.lap.lengths")).tag(true)
                Text(L10n.string("ui.lap.values")).tag(false)
            }
            .pickerStyle(.segmented)
        }
        if !lap.lengths.isEmpty && showLengths {
            DetailCard {
                CardTitle(text: L10n.string("ui.lap.lengths"), symbol: "figure.pool.swim")
                ForEach(lap.lengths) { length in
                    LengthRow(length: length)
                    if length.id != lap.lengths.last?.id {
                        Rectangle().fill(Theme.Color.cardBorder).frame(height: 1)
                    }
                }
            }
        } else {
            ForEach(lap.groups) { group in
                DetailCard {
                    CardTitle(text: GCFieldsCategory.displayName(forCategory: group.title))
                    ForEach(group.rows) { row in
                        if let key = row.fieldKey {
                            Button { onOpen(key) } label: { value(row) }
                                .buttonStyle(.plain)
                                .accessibilityHint(L10n.string("ui.number.hint"))
                                .accessibilityIdentifier("lapValue-\(key)")
                        } else {
                            value(row)
                        }
                    }
                }
            }
        }
    }

    private func value(_ row: ActivityDetailModel.MetricRow) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(row.label)
                .foregroundStyle(Theme.Color.textSecondary)
            Spacer()
            Text(row.value.text)
                .foregroundStyle(Theme.Color.textPrimary)
            if row.fieldKey != nil {
                NumberTapMark()
            }
        }
        .font(Theme.Font.secondary)
        .frame(minHeight: row.fieldKey == nil ? nil : 32)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct LengthRow: View {
    let length: LapDetailModel.Length

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(length.title)
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer(minLength: 4)
                Text(length.isRest ? L10n.string("ui.detail.lap.rest") : (length.distance?.text ?? "—"))
                Text(length.duration?.text ?? "—")
                    .frame(minWidth: 56, alignment: .trailing)
            }
            .font(Theme.Font.secondary)
            .foregroundStyle(Theme.Color.textPrimary)
            if !length.isRest {
                HStack(spacing: Theme.Spacing.s) {
                    Text(length.stroke ?? "")
                    Spacer(minLength: 4)
                    if let strokes = length.strokes {
                        Text(strokes.text)
                    }
                    Text(length.pace?.text ?? "")
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
