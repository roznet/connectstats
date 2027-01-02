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

/// What the stats screen asks its host to show.
struct StatsActions {
    /// The full screen of an analysis card (`StatsAnalysisScreen`).
    var openAnalysis: (StatsAnalysisKind) -> Void = { _ in }
    /// The legacy one-field screen.
    var openField: (String) -> Void = { _ in }
    /// A week, a month or a year, by its start.
    var openPeriod: (Date) -> Void = { _ in }
    /// The field of the trend card, over time.
    var openTrend: () -> Void = {}
    /// A day of Garmin health.
    var openDay: (String) -> Void = { _ in }
    var openNumber: (NumberRef) -> Void = { _ in }
}

/// Colours of the stats charts, in `StatsDashboardBuilder.Palette` order (same tokens as
/// the track graph).
enum StatsStyle {
    static var style: ChartStyle { TrackGraphStyle.style }
}

/// The modern stats screen (`ui-modernization.md` §5.3): a control bar that stays on top,
/// and the Dashboard, Fields or Calendar view below it.
struct StatsScreen: View {
    @Bindable var store: StatsStore
    let actions: StatsActions
    var numbers: NumberCardStore?
    var numberActions = NumberCardActions()
    @State private var showOptions = false

    var body: some View {
        content
            .numberCard(numbers, actions: numberActions)
            // Another sport or period: the number isn't on screen any more
            .onChange(of: store.controls) { numbers?.close() }
            .onChange(of: store.health?.isShown) { numbers?.close() }
            .sheet(isPresented: $showOptions) {
                StatsOptionsSheet(store: store)
                    .presentationDetents([.medium, .large])
            }
    }

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                if let health = store.health, health.isShown {
                    HealthStatsView(store: health, openDay: actions.openDay, openNumber: actions.openNumber)
                } else {
                    if let filter = store.filterText, !filter.isEmpty {
                        filterBanner(filter)
                    }
                    switch store.controls.view {
                    case .dashboard: dashboard
                    case .fields: fields
                    case .calendar: calendar
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .readableColumn()
        }
        .accessibilityIdentifier("statsScreen")
        .background(Theme.Color.background)
        .safeAreaInset(edge: .top, spacing: 0) {
            StatsControlBar(store: store, showOptions: $showOptions)
        }
        .overlay(alignment: .top) {
            if store.isBuilding, store.health?.isShown != true {
                ProgressView().padding(.top, 120)
            }
        }
    }

    private func filterBanner(_ filter: String) -> some View {
        HStack {
            Image(systemName: "line.3.horizontal.decrease.circle")
            Text(String(format: L10n.string("ui.stats.filtered"), filter))
                .lineLimit(1)
            Spacer()
            Button(L10n.string("ui.stats.filter.clear")) {
                store.update { $0.useFilter = false }
            }
        }
        .font(Theme.Font.secondary)
        .foregroundStyle(Theme.Color.textSecondary)
    }

    // MARK: - Dashboard

    @ViewBuilder private var dashboard: some View {
        if let model = store.dashboard {
            StatsHeaderCard(model: model) { tile in
                if let number = store.tileNumber(tile) { actions.openNumber(number) }
            }
            if let muscles = store.muscles, muscles.reading.total > 0 {
                MuscleStatsCard(store: muscles)
            }
            if model.isEmpty {
                DetailCard {
                    Text(L10n.string("ui.stats.empty"))
                        .font(Theme.Font.summaryEmpty)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            } else {
                if let bars = model.bars {
                    DetailCard {
                        Button { store.update { $0.view = .calendar } } label: {
                            HStack {
                                CardTitle(text: model.barsTitle, symbol: "chart.bar")
                                Spacer(minLength: 4)
                                NumberTapMark()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(L10n.string("ui.stats.bars.hint"))
                        .accessibilityIdentifier("statsBars")
                        ChartView(spec: bars, style: StatsStyle.style, interactive: false,
                                  calendar: GCAppGlobal.calculationCalendar())
                            // ChartView keeps what it shows in @State: other data starts afresh (#252).
                            .id(ChartLayout.xExtent(bars))
                            .accessibilityHidden(true)
                            .chartColumns(model.columns) { actions.openPeriod($0.start) }
                            .frame(height: 180)
                        if let peak = model.peak {
                            Text(peak)
                                .font(Theme.Font.secondary)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                    }
                    .contentShape(Rectangle())
                    // Beside the bars, as before they could be tapped
                    .onTapGesture { store.update { $0.view = .calendar } }
                }
                if let trend = model.trend {
                    Button(action: actions.openTrend) {
                        DetailCard {
                            HStack {
                                CardTitle(text: model.trendTitle, symbol: "chart.line.uptrend.xyaxis")
                                Spacer(minLength: 4)
                                NumberTapMark()
                            }
                            ChartView(spec: trend, style: StatsStyle.style, interactive: false)
                                .id(ChartLayout.xExtent(trend))
                                .frame(height: 160)
                                .allowsHitTesting(false)
                            StatsTrendLegend(period: store.controls.period)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(model.trendTitle)
                    .accessibilityIdentifier("statsTrend")
                }
                if !model.records.isEmpty {
                    StatsRecordsCard(records: model.records, finding: store.findingRecord) { record in
                        store.openRecord(record)
                    }
                }
                analysesCards
            }
        } else {
            placeholder
        }
    }

    /// The legacy summary's analyses, in its order. Tap opens the full screen.
    @ViewBuilder private var analysesCards: some View {
        if let model = store.analyses {
            ForEach(model.cards) { card in
                StatsAnalysisCardView(card: card) {
                    analysisMenu(card.kind, model: model)
                }
                .contentShape(Rectangle())
                .onTapGesture { open(card.kind) }
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("statsAnalysis-\(card.kind)")
            }
        } else {
            DetailCard {
                CardTitle(text: L10n.string("ui.stats.analyses"), symbol: "chart.xyaxis.line")
                Text(L10n.string("Pending..."))
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
    }

    private func open(_ kind: StatsAnalysisKind) {
        actions.openAnalysis(kind)
    }

    /// The field cycle of the legacy cards (tap and swipe there), as a menu.
    @ViewBuilder private func analysisMenu(_ kind: StatsAnalysisKind, model: StatsAnalysesModel) -> some View {
        switch kind {
        case .cumulative:
            Menu {
                ForEach(StatsCumulativeChoice.metrics, id: \.self) { metric in
                    Button {
                        store.selectCumulative(metric)
                    } label: {
                        if metric == store.cumulativeMetric {
                            Label(L10n.string("ui.metric.\(metric.rawValue)"), systemImage: "checkmark")
                        } else {
                            Text(L10n.string("ui.metric.\(metric.rawValue)"))
                        }
                    }
                }
            } label: {
                menuLabel
            }
        case .bestRolling where model.bestRollingFields.count > 1:
            Menu {
                ForEach(model.bestRollingFields) { field in
                    Button {
                        store.selectBestRolling(field.key)
                    } label: {
                        if field.key == model.bestRollingKey {
                            Label(field.name, systemImage: "checkmark")
                        } else {
                            Text(field.name)
                        }
                    }
                }
            } label: {
                menuLabel
            }
        default:
            EmptyView()
        }
    }

    private var menuLabel: some View {
        Image(systemName: "line.3.horizontal.decrease.circle")
            .font(.body)
            .foregroundStyle(Theme.Color.accentInk)
            .accessibilityLabel(L10n.string("ui.stats.analysis.field"))
    }

    private var placeholder: some View {
        DetailCard {
            HStack { Spacer(); ProgressView(); Spacer() }
                .frame(minHeight: 120)
        }
    }

    // MARK: - Fields

    @ViewBuilder private var fields: some View {
        if store.fieldSections.isEmpty {
            if store.isBuilding {
                placeholder
            } else {
                DetailCard {
                    Text(L10n.string("ui.stats.empty"))
                        .font(Theme.Font.summaryEmpty)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
        }
        ForEach(store.fieldSections) { section in
            DetailCard {
                CardTitle(text: GCFieldsCategory.displayName(forCategory: section.title))
                ForEach(Array(section.rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { Divider() }
                    Button { actions.openField(row.fieldKey) } label: {
                        StatsFieldRowView(row: row)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Calendar

    @ViewBuilder private var calendar: some View {
        if let chart = store.calendarChart {
            DetailCard {
                ChartView(spec: chart, style: StatsStyle.style, interactive: false,
                          calendar: GCAppGlobal.calculationCalendar())
                    .id(ChartLayout.xExtent(chart))
                    .frame(height: 180)
            }
        }
        if store.calendarRows.isEmpty {
            if store.isBuilding {
                placeholder
            } else {
                DetailCard {
                    Text(L10n.string("ui.stats.empty"))
                        .font(Theme.Font.summaryEmpty)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
        } else {
            StatsCalendarList(rows: store.calendarRows, openPeriod: actions.openPeriod) { start, metric in
                if let number = store.period(starting: start)?.number(metric) { actions.openNumber(number) }
            }
        }
    }
}

// MARK: - Control bar

/// Type, view and period, always visible; the rest is in the options sheet.
private struct StatsControlBar: View {
    @Bindable var store: StatsStore
    @Binding var showOptions: Bool

    var body: some View {
        Group {
            if let health = store.health, health.isShown {
                HStack(spacing: Theme.Spacing.s) {
                    typeMenu
                    healthRange(health)
                }
            } else {
                sportControls
            }
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .background(.bar)
    }

    private func healthRange(_ health: HealthStatsStore) -> some View {
        Picker(L10n.string("ui.stats.period"), selection: Binding(get: { health.range }, set: { health.range = $0 })) {
            ForEach(HealthStatsModel.Range.allCases, id: \.self) { range in
                Text(L10n.string("ui.healthstats.range.\(range.rawValue)")).tag(range)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("healthStatsRange")
    }

    private var sportControls: some View {
        VStack(spacing: Theme.Spacing.s) {
            HStack(spacing: Theme.Spacing.s) {
                typeMenu
                Picker(L10n.string("ui.stats.view"), selection: Binding(
                    get: { store.controls.view },
                    set: { view in store.update { $0.view = view } })) {
                        ForEach(StatsControls.View.allCases, id: \.self) { view in
                            Text(L10n.string("ui.stats.view.\(view.rawValue)")).tag(view)
                        }
                    }
                    .pickerStyle(.segmented)
            }
            HStack(spacing: Theme.Spacing.s) {
                Picker(L10n.string("ui.stats.period"), selection: Binding(
                    get: { store.controls.period },
                    set: { period in store.update { $0.period = period } })) {
                        ForEach(StatsControls.periods(for: store.controls.view), id: \.self) { period in
                            Text(L10n.string("ui.stats.period.\(period.rawValue)")).tag(period)
                        }
                    }
                    .pickerStyle(.segmented)
                Button { showOptions = true } label: {
                    Image(systemName: "slider.horizontal.3")
                        .frame(width: 32, height: 28)
                }
                .accessibilityLabel(L10n.string("ui.stats.options"))
            }
        }
    }

    private var typeMenu: some View {
        Menu {
            ForEach(store.typeChoices) { choice in
                Button {
                    store.health?.show(false)
                    store.update { $0.typeKey = choice.key }
                } label: {
                    if choice.key == store.controls.typeKey, store.health?.isShown != true {
                        Label(choice.name, systemImage: "checkmark")
                    } else {
                        Text(choice.name)
                    }
                }
                .accessibilityIdentifier("statsType-\(choice.key)")
            }
            if let health = store.health, health.isAvailable {
                Divider()
                Button { health.show(true) } label: {
                    if health.isShown {
                        Label(L10n.string("ui.healthstats.title"), systemImage: "checkmark")
                    } else {
                        Text(L10n.string("ui.healthstats.title"))
                    }
                }
                .accessibilityIdentifier("statsHealth")
            }
        } label: {
            HStack(spacing: 4) {
                Text(typeName)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .font(Theme.Font.chip)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(Theme.Color.card))
            .overlay(Capsule().strokeBorder(Theme.Color.cardBorder, lineWidth: 1))
        }
        .accessibilityLabel(L10n.string("ui.stats.type"))
        .accessibilityValue(typeName)
        .accessibilityIdentifier("statsType")
    }

    private var typeName: String {
        if store.health?.isShown == true {
            return L10n.string("ui.healthstats.title")
        }
        return store.typeChoices.first { $0.key == store.controls.typeKey }?.name
            ?? GCActivityType(forKey: store.controls.typeKey).displayName()
    }
}

// MARK: - Options sheet

/// Every control of the legacy screen, in one place.
private struct StatsOptionsSheet: View {
    @Bindable var store: StatsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(L10n.string("ui.stats.option.primary"), isOn: Binding(
                        get: { store.controls.matchPrimaryType },
                        set: { value in store.update { $0.matchPrimaryType = value } }))
                    Toggle(L10n.string("ui.stats.option.filter"), isOn: Binding(
                        get: { store.controls.useFilter },
                        set: { value in store.update { $0.useFilter = value } }))
                } footer: {
                    Text(L10n.string("ui.stats.option.filter.footer"))
                }
                Section {
                    picker("ui.stats.lookback", StatsControls.lookbacks(for: store.controls.period),
                           value: \.lookback, label: { "ui.stats.lookback.\($0.rawValue)" })
                    picker("ui.stats.periodtype", periodTypes, value: \.periodType,
                           label: { "ui.stats.periodtype.\($0.rawValue)" })
                    if store.controls.view == .calendar {
                        picker("ui.stats.comparison", StatsControls.Comparison.allCases, value: \.comparison,
                               label: { "ui.stats.comparison.\($0.rawValue)" })
                    }
                }
            }
            .navigationTitle(L10n.string("ui.stats.options"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.string("ui.stats.done")) { dismiss() }
                }
            }
        }
    }

    private var periodTypes: [StatsControls.PeriodType] {
        store.controls.view == .fields ? [.calendar, .rolling] : StatsControls.PeriodType.allCases
    }

    private func picker<Value: Hashable>(_ title: String, _ values: [Value],
                                         value path: WritableKeyPath<StatsControls, Value>,
                                         label: @escaping (Value) -> String) -> some View {
        Picker(L10n.string(title), selection: Binding(
            get: { store.controls[keyPath: path] },
            set: { value in store.update { $0[keyPath: path] = value } })) {
                ForEach(values, id: \.self) { value in
                    Text(L10n.string(label(value))).tag(value)
                }
            }
            .disabled(values.count < 2)
    }
}

// MARK: - Cards

private struct StatsHeaderCard: View {
    let model: StatsDashboardModel
    let open: (StatsTile) -> Void

    var body: some View {
        DetailCard {
            Text(model.title)
                .font(Theme.Font.summaryHeadline)
                .foregroundStyle(Theme.Color.textPrimary)
            Text(model.subtitle)
                .font(Theme.Font.cardSubtitle)
                .foregroundStyle(Theme.Color.textSecondary)
            if !model.tiles.isEmpty {
                HStack(alignment: .top, spacing: Theme.Spacing.m) {
                    ForEach(model.tiles) { tile in
                        Button { open(tile) } label: {
                            StatsTileView(tile: tile)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(L10n.string("ui.number.hint"))
                        .accessibilityIdentifier("statsTile-\(tile.id)")
                    }
                }
                .padding(.top, Theme.Spacing.s)
            }
        }
    }
}

private struct StatsTileView: View {
    let tile: StatsTile

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: 3) {
                Text(tile.caption)
                    .font(Theme.Font.metricCaption)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.Color.textSecondary)
                NumberTapMark()
            }
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(tile.value.value)
                    .font(Theme.Font.metricValue)
                    .foregroundStyle(Theme.Color.textPrimary)
                if !tile.value.unit.isEmpty {
                    Text(tile.value.unit)
                        .font(Theme.Font.metricUnit)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            if let delta = tile.delta {
                Text(delta)
                    .font(Theme.Font.secondary)
                    // A change is not good or bad in itself (a rest week is planned):
                    // the accent only marks an increase.
                    .foregroundStyle(tile.deltaIsUp == true ? Theme.Color.accentInk : Theme.Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct StatsTrendLegend: View {
    let period: StatsControls.Period

    var body: some View {
        let key = period == .all ? StatsControls.Period.year.rawValue : period.rawValue
        HStack(spacing: Theme.Spacing.m) {
            swatch(Theme.color(.chart1), L10n.string("ui.stats.this.\(key)"))
            swatch(Theme.Color.textSecondary, L10n.string("ui.stats.previous.\(key)"))
        }
        .font(Theme.Font.secondary)
        .foregroundStyle(Theme.Color.textSecondary)
    }

    private func swatch(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(color).frame(width: 14, height: 3)
            Text(text)
        }
    }
}

private struct StatsRecordsCard: View {
    let records: [StatsRecord]
    let finding: String?
    let open: (StatsRecord) -> Void

    var body: some View {
        DetailCard {
            CardTitle(text: L10n.string("ui.stats.records"), symbol: "trophy")
            ForEach(Array(records.enumerated()), id: \.element.id) { index, record in
                if index > 0 { Divider() }
                Button { open(record) } label: {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(record.title)
                                .font(Theme.Font.cardTitle)
                                .foregroundStyle(Theme.Color.textPrimary)
                            Text(record.detail)
                                .font(Theme.Font.secondary)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        Spacer()
                        if finding == record.id {
                            ProgressView()
                        } else {
                            Text(record.value)
                                .font(Theme.Font.metricValue)
                                .foregroundStyle(Theme.Color.textPrimary)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(finding != nil)
            }
        }
    }
}

/// One analysis of the summary: a still chart with its legend, or the legacy empty text.
private struct StatsAnalysisCardView<Accessory: View>: View {
    let card: StatsAnalysisCard
    @ViewBuilder let menu: Accessory

    var body: some View {
        DetailCard {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(text: card.title, symbol: symbol)
                Spacer()
                menu
            }
            if let spec = card.spec {
                ChartView(spec: spec, style: StatsStyle.style, interactive: false,
                          calendar: GCAppGlobal.calculationCalendar())
                    .id(ChartLayout.xExtent(spec))
                    .frame(height: 180)
                    .accessibilityLabel(card.title)
                StatsLegendView(items: card.legend)
                if let note = card.note {
                    StatsNote(text: note)
                }
            } else {
                Text(card.empty)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            }
        }
    }

    private var symbol: String {
        switch card.kind {
        case .cumulative: return "chart.line.uptrend.xyaxis"
        case .performance: return "speedometer"
        case .bestRolling: return "bolt.heart"
        case .derivedHistory: return "clock.arrow.circlepath"
        }
    }
}

/// A line of text under an analysis chart.
struct StatsNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Font.secondary)
            .foregroundStyle(Theme.Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The legend of an analysis chart, on its card and its full screen.
struct StatsLegendView: View {
    let items: [StatsLegendItem]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .leading)], alignment: .leading,
                  spacing: Theme.Spacing.xs) {
            ForEach(items) { item in
                HStack(spacing: 4) {
                    Capsule().fill(color(item)).frame(width: 14, height: 3)
                    Text(item.name).lineLimit(1)
                }
            }
        }
        .font(Theme.Font.secondary)
        .foregroundStyle(Theme.Color.textSecondary)
    }

    private func color(_ item: StatsLegendItem) -> Color {
        let palette = StatsStyle.style.palette
        guard !item.dimmed, !palette.isEmpty else { return Theme.Color.textSecondary }
        return palette[item.colorIndex % palette.count]
    }
}

private struct StatsFieldRowView: View {
    let row: StatsFieldRow

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text(row.name)
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                Text(row.count)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: Theme.Spacing.xs) {
                if let main = row.main {
                    Text(main)
                        .font(Theme.Font.metricValue)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                if let extra = row.extra {
                    Text(extra)
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Newest period first. A tap on its name shows every value with max and min, and the way to its activities; a
/// value opens its card.
private struct StatsCalendarList: View {
    let rows: [StatsCalendarRow]
    let openPeriod: (Date) -> Void
    let openNumber: (Date, StatsMetric) -> Void
    @State private var expanded: Set<Date> = []

    var body: some View {
        DetailCard {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider() }
                VStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    Button {
                        if expanded.contains(row.start) {
                            expanded.remove(row.start)
                        } else {
                            expanded.insert(row.start)
                        }
                    } label: {
                        header(row)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("statsPeriodRow-\(index)")
                    StatsValuesGrid(values: expanded.contains(row.start) ? row.values : Array(row.values.prefix(3)),
                                    expanded: expanded.contains(row.start)) { openNumber(row.start, $0) }
                    if expanded.contains(row.start) {
                        Button { openPeriod(row.start) } label: {
                            Label(L10n.string("ui.stats.calendar.activities"), systemImage: "list.bullet")
                                .font(Theme.Font.chip)
                        }
                        .tint(Theme.Color.accentInk)
                        .accessibilityIdentifier("statsPeriodOpen-\(index)")
                    }
                }
            }
        }
    }

    private func header(_ row: StatsCalendarRow) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(row.title)
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textPrimary)
            Spacer()
            Text(row.countText)
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
            Image(systemName: expanded.contains(row.start) ? "chevron.up" : "chevron.down")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .contentShape(Rectangle())
    }
}
