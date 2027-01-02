//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import SwiftUI
import RZUtils
import RZChartSpec
import RZCharts

/// The full screen of one summary analysis (`ui-modernization.md` §5.3, part 2 step 2):
/// an interactive chart (zoom, scroll, ruler on touch and hold), its legend, and every
/// option of the legacy screen in a sheet. Best rolling adds the values at fixed points
/// (tap one for the activity that set it) and "Rebuild analysis".
struct StatsAnalysisScreen: View {
    @Bindable var store: StatsAnalysisStore
    /// A day of Garmin health.
    var openDay: (String) -> Void = { _ in }
    @State private var showOptions = false
    @State private var confirmRebuild = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                chartCard
                if let health = store.model?.health {
                    HealthTrendCards(model: health, openDay: openDay)
                }
                if store.kind == .bestRolling, let model = store.model {
                    if !model.points.isEmpty {
                        StatsBestRollingPointsCard(model: model, store: store)
                    }
                    rebuildCard(model)
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .readableColumn()
        }
        .accessibilityIdentifier("statsAnalysisScreen")
        .background(Theme.Color.background.ignoresSafeArea())
        .navigationTitle(store.model?.title ?? L10n.string(StatsAnalysisScreen.titleKey(store.kind)))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showOptions = true } label: { Image(systemName: "slider.horizontal.3") }
                    .accessibilityLabel(L10n.string("ui.graph.options"))
            }
        }
        .sheet(isPresented: $showOptions) {
            StatsAnalysisOptionsSheet(store: store)
                .presentationDetents([.medium, .large])
        }
        .alert(L10n.string("ui.stats.point.notFound"), isPresented: $store.notFound) {
            Button(L10n.string("ui.stats.done"), role: .cancel) {}
        }
        .onAppear { store.start() }
    }

    static func titleKey(_ kind: StatsAnalysisKind) -> String {
        switch kind {
        case .cumulative: return "ui.stats.analysis.cumulative.distance"
        case .performance: return "ui.stats.analysis.performance"
        case .bestRolling: return "ui.stats.analysis.bestRolling"
        case .derivedHistory: return "ui.stats.analysis.derivedHistory"
        }
    }

    static func metricName(_ metric: StatsMetric) -> String {
        L10n.string(metric == .heartRate ? "ui.metric.heartrate" : "ui.metric.\(metric.rawValue)")
    }

    // MARK: Chart

    @ViewBuilder private var chartCard: some View {
        DetailCard {
            if let model = store.model {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let subtitle = model.subtitle {
                            Text(subtitle)
                                .font(Theme.Font.secondary)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        if let summary = optionsSummary(model) {
                            Text(summary)
                                .font(Theme.Font.secondary)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                    if store.isBuilding {
                        ProgressView().controlSize(.small)
                    }
                }
                if let spec = model.spec {
                    ChartView(spec: spec, style: StatsStyle.style, rulerTolerance: model.rulerTolerance,
                              minimumSpan: model.minimumSpan, calendar: GCAppGlobal.calculationCalendar())
                        // ChartView keeps its zoom in @State: new options start unzoomed. So does new
                        // data, which comes after the options that asked for it (#252).
                        .id("\(chartIdentity)|\(ChartLayout.xExtent(spec))")
                        .frame(height: 320)
                        .accessibilityLabel(model.title)
                    StatsLegendView(items: model.legend)
                    ForEach(model.notes, id: \.self) { StatsNote(text: $0) }
                    Text(L10n.string("ui.graph.help"))
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(model.empty)
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 320)
            }
        }
    }

    /// What makes a new chart.
    private var chartIdentity: String {
        switch store.kind {
        case .cumulative: return "\(store.cumulative)"
        case .performance: return "\(store.performance)"
        case .bestRolling:
            // A set prints in no fixed order: sorted, so the zoom only resets on a change.
            let config = store.bestRolling
            let shown = config.shown.map(\.rawValue).sorted().joined(separator: ",")
            return "\(config.fieldKey ?? "")|\(config.month?.timeIntervalSince1970 ?? 0)|\(shown)|\(String(describing: config.logX))"
        case .derivedHistory: return "\(store.derivedHistory)"
        }
    }

    /// The options in force, one line under the title.
    private func optionsSummary(_ model: StatsAnalysisScreenModel) -> String? {
        switch store.kind {
        case .cumulative:
            let config = store.cumulative
            return [L10n.string("ui.stats.cumulative.unit.\(config.unit.rawValue)"),
                    lineCountName(config.lines)].joined(separator: " · ")
        case .performance:
            let config = store.performance
            return [String(format: L10n.string("ui.stats.performance.terms"),
                           L10n.string(config.longTerm.key), L10n.string(config.shortTerm.key)),
                    L10n.string(config.lookback == .none ? "ui.stats.lag.all" : config.lookback.key)]
                .joined(separator: " · ")
        case .bestRolling:
            return model.months.first { $0.date == model.month }?.label
        case .derivedHistory:
            let config = store.derivedHistory
            return [L10n.string("ui.stats.history.method.\(config.method.rawValue)"),
                    L10n.string(config.lookback.key)].joined(separator: " · ")
        }
    }

    private func lineCountName(_ lines: Int) -> String {
        lines == 0 ? L10n.string("ui.stats.cumulative.lines.all")
            : String(format: L10n.string("ui.stats.cumulative.lines.n"), lines)
    }

    // MARK: Rebuild

    @ViewBuilder private func rebuildCard(_ model: StatsAnalysisScreenModel) -> some View {
        if let month = model.months.first(where: { $0.date == model.month }) {
            DetailCard {
                if store.isRebuilding {
                    HStack(spacing: Theme.Spacing.s) {
                        ProgressView()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(String(format: L10n.string("ui.stats.rebuild.running"), month.label))
                            Text(L10n.string(store.rebuildStage == .download ? "ui.stats.rebuild.download"
                                                                               : "ui.stats.rebuild.calculate"))
                                .font(Theme.Font.secondary)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                    }
                } else {
                    Button {
                        confirmRebuild = true
                    } label: {
                        Label(String(format: L10n.string("ui.stats.rebuild"), month.label),
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                    Text(L10n.string("ui.stats.rebuild.hint"))
                        .font(Theme.Font.secondary)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            .confirmationDialog(String(format: L10n.string("ui.stats.rebuild"), month.label),
                                isPresented: $confirmRebuild, titleVisibility: .visible) {
                Button(L10n.string("ui.stats.rebuild.confirm")) { store.rebuildMonth() }
                Button(L10n.string("ui.stats.cancel"), role: .cancel) {}
            } message: {
                Text(L10n.string("ui.stats.rebuild.hint"))
            }
        }
    }
}

// MARK: - Best rolling points

/// Each curve's best at fixed points (race distances, durations). Tap a value for the
/// activity that set it.
private struct StatsBestRollingPointsCard: View {
    let model: StatsAnalysisScreenModel
    let store: StatsAnalysisStore

    var body: some View {
        DetailCard {
            CardTitle(text: L10n.string("ui.stats.points"), symbol: "ruler")
            ForEach(Array(model.points.enumerated()), id: \.element.id) { index, row in
                if index > 0 { Divider() }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.s) {
                    Text(row.label)
                        .font(Theme.Font.secondary)
                        .frame(minWidth: 64, alignment: .leading)
                    Spacer(minLength: 0)
                    ForEach(row.cells) { cell in
                        cellView(cell, row: row)
                    }
                }
            }
            Text(L10n.string("ui.stats.point.hint"))
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
        }
    }

    @ViewBuilder private func cellView(_ cell: StatsBestRollingCell, row: StatsBestRollingPointRow) -> some View {
        if store.finding == "\(row.x)|\(cell.period.rawValue)" {
            ProgressView().controlSize(.small)
        } else if let text = cell.text {
            Button {
                store.openActivity(period: cell.period, x: row.x)
            } label: {
                Text(text)
                    .font(Theme.Font.secondary.monospacedDigit())
                    .foregroundStyle(color(cell))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .buttonStyle(.plain)
            .disabled(store.finding != nil)
        } else {
            Text("–")
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
        }
    }

    private func color(_ cell: StatsBestRollingCell) -> Color {
        let palette = StatsStyle.style.palette
        guard !cell.dimmed, !palette.isEmpty else { return Theme.Color.textSecondary }
        return palette[cell.colorIndex % palette.count]
    }
}

// MARK: - Options

/// Every option of the legacy screen of the analysis.
private struct StatsAnalysisOptionsSheet: View {
    @Bindable var store: StatsAnalysisStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                switch store.kind {
                case .cumulative: cumulative
                case .performance: performance
                case .bestRolling: bestRolling
                case .derivedHistory: derivedHistory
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

    private func lag(_ period: StatsLagPeriod, allWhenNone: Bool = false) -> String {
        L10n.string(allWhenNone && period == .none ? "ui.stats.lag.all" : period.key)
    }

    // MARK: Cumulative

    @ViewBuilder private var cumulative: some View {
        Section {
            Picker(L10n.string("ui.stats.analysis.field"), selection: Binding(
                get: { store.cumulative.metric },
                set: { value in store.update(cumulative: { $0.metric = value }) })) {
                    ForEach(StatsCumulativeChoice.metrics, id: \.self) { metric in
                        Text(L10n.string("ui.metric.\(metric.rawValue)")).tag(metric)
                    }
                }
            Picker(L10n.string("ui.stats.cumulative.unit"), selection: Binding(
                get: { store.cumulative.unit },
                set: { value in store.update(cumulative: { $0.unit = value }) })) {
                    ForEach(StatsCumulativeScreenConfig.Unit.allCases, id: \.self) { unit in
                        Text(L10n.string("ui.stats.cumulative.unit.\(unit.rawValue)")).tag(unit)
                    }
                }
            Picker(L10n.string("ui.stats.cumulative.lines"), selection: Binding(
                get: { store.cumulative.lines },
                set: { value in store.update(cumulative: { $0.lines = value }) })) {
                    ForEach(StatsCumulativeScreenConfig.lineChoices, id: \.self) { lines in
                        Text(lines == 0 ? L10n.string("ui.stats.cumulative.lines.all")
                                        : String(format: L10n.string("ui.stats.cumulative.lines.n"), lines)).tag(lines)
                    }
                }
        } footer: {
            Text(L10n.string("ui.stats.cumulative.footer"))
        }
    }

    // MARK: Performance

    @ViewBuilder private var performance: some View {
        Section {
            Picker(L10n.string("ui.stats.performance.summable"), selection: Binding(
                get: { store.performance.summable },
                set: { value in store.update(performance: { $0.summable = value }) })) {
                    ForEach(StatsPerformanceScreenConfig.summables, id: \.self) { metric in
                        Text(L10n.string("ui.metric.\(metric.rawValue)")).tag(metric)
                    }
                }
            Picker(L10n.string("ui.stats.performance.scaling"), selection: Binding(
                get: { store.performance.scaling },
                set: { value in store.update(performance: { $0.scaling = value }) })) {
                    Text(L10n.string("ui.stats.performance.scaling.none")).tag(StatsMetric?.none)
                    ForEach(StatsPerformanceScreenConfig.scalings, id: \.self) { metric in
                        Text(StatsAnalysisScreen.metricName(metric)).tag(StatsMetric?.some(metric))
                    }
                }
        } footer: {
            Text(L10n.string("ui.stats.performance.footer"))
        }
        Section {
            lagPicker("ui.stats.lookback", StatsPerformanceScreenConfig.lookbacks, allWhenNone: true,
                      get: { $0.performance.lookback }, set: { value in store.update(performance: { $0.lookback = value }) })
            averagePicker("ui.stats.longTerm", \.longTerm)
            averagePicker("ui.stats.shortTerm", \.shortTerm)
        }
    }

    private func averagePicker(_ title: String,
                               _ term: WritableKeyPath<StatsPerformanceScreenConfig, StatsAverageDays>) -> some View {
        Picker(L10n.string(title), selection: Binding(
            get: { store.performance[keyPath: term] },
            set: { value in store.update(performance: { $0[keyPath: term] = value }) })) {
                ForEach(StatsPerformanceScreenConfig.terms, id: \.self) { days in
                    Text(L10n.string(days.key)).tag(days)
                }
            }
    }

    // MARK: Best rolling

    @ViewBuilder private var bestRolling: some View {
        let model = store.model
        Section {
            if let fields = model?.fields, fields.count > 1 {
                Picker(L10n.string("ui.stats.analysis.field"), selection: Binding(
                    get: { model?.fieldKey ?? "" },
                    set: { value in store.update(bestRolling: { $0.fieldKey = value }) })) {
                        ForEach(fields) { field in
                            Text(field.name).tag(field.key)
                        }
                    }
            }
            if let months = model?.months, !months.isEmpty {
                Picker(L10n.string("ui.stats.period.month"), selection: Binding(
                    get: { model?.month ?? months[0].date },
                    set: { value in store.update(bestRolling: { $0.month = value }) })) {
                        // The month shown may have no curve of its own (only its year).
                        if let month = model?.month, !months.contains(where: { $0.date == month }) {
                            Text(StatsAnalysesBuilder(locale: .autoupdatingCurrent, calendar: GCAppGlobal.calculationCalendar())
                                .bucketLabel(month, .month)).tag(month)
                        }
                        ForEach(months) { month in
                            Text(month.label).tag(month.date)
                        }
                    }
            }
            if model?.isPower ?? false {
                Toggle(L10n.string("ui.stats.bestRolling.logX"), isOn: Binding(
                    get: { store.bestRolling.logX ?? true },
                    set: { value in store.update(bestRolling: { $0.logX = value }) }))
            }
        }
        Section(L10n.string("ui.stats.bestRolling.curves")) {
            ForEach(StatsAnalysisScreenBuilder.periodOrder, id: \.self) { period in
                Toggle(L10n.string("ui.stats.bestRolling.curve.\(period.rawValue)"), isOn: Binding(
                    get: { store.bestRolling.shown.contains(period) },
                    set: { on in
                        store.update(bestRolling: { config in
                            if on {
                                config.shown.insert(period)
                            } else if config.shown.count > 1 {
                                config.shown.remove(period)
                            }
                        })
                    }))
            }
        }
    }

    // MARK: Derived history

    @ViewBuilder private var derivedHistory: some View {
        let model = store.model
        Section {
            if let fields = model?.fields, fields.count > 1 {
                Picker(L10n.string("ui.stats.analysis.field"), selection: Binding(
                    get: { model?.fieldKey ?? "" },
                    set: { value in store.update(derivedHistory: { $0.fieldKey = value }) })) {
                        ForEach(fields) { field in
                            Text(field.name).tag(field.key)
                        }
                    }
            }
            Picker(L10n.string("ui.stats.history.method"), selection: Binding(
                get: { store.derivedHistory.method },
                set: { value in store.update(derivedHistory: { $0.method = value }) })) {
                    ForEach(StatsDerivedHistoryScreenConfig.Method.allCases, id: \.self) { method in
                        Text(L10n.string("ui.stats.history.method.\(method.rawValue)")).tag(method)
                    }
                }
            Toggle(L10n.string("ui.stats.history.drop"), isOn: Binding(
                get: { store.derivedHistory.drop },
                set: { value in store.update(derivedHistory: { $0.drop = value }) }))
        } footer: {
            Text(L10n.string("ui.stats.history.footer"))
        }
        if let model, !model.xs.isEmpty {
            Section {
                xPicker("ui.stats.history.shortX", model.xs, current: model.shortX,
                        set: { value in store.update(derivedHistory: { $0.shortX = value }) })
                xPicker("ui.stats.history.longX", model.xs, current: model.longX,
                        set: { value in store.update(derivedHistory: { $0.longX = value }) })
            }
        }
        Section {
            lagPicker("ui.stats.lookback", StatsDerivedHistoryScreenConfig.lookbacks,
                      get: { $0.derivedHistory.lookback }, set: { value in store.update(derivedHistory: { $0.lookback = value }) })
            lagPicker("ui.stats.longTerm", StatsLagPeriod.allCases,
                      get: { $0.derivedHistory.longTerm }, set: { value in store.update(derivedHistory: { $0.longTerm = value }) })
            lagPicker("ui.stats.shortTerm", StatsLagPeriod.allCases,
                      get: { $0.derivedHistory.shortTerm }, set: { value in store.update(derivedHistory: { $0.shortTerm = value }) })
        }
    }

    private func xPicker(_ title: String, _ xs: [StatsXChoice], current: StatsXChoice?,
                         set: @escaping (Double) -> Void) -> some View {
        Picker(L10n.string(title), selection: Binding(
            get: { current?.value ?? xs[0].value },
            set: { value in set(value) })) {
                if let current, !xs.contains(where: { $0.value == current.value }) {
                    Text(current.label).tag(current.value)
                }
                ForEach(xs) { x in
                    Text(x.label).tag(x.value)
                }
            }
    }

    private func lagPicker(_ title: String, _ values: [StatsLagPeriod], allWhenNone: Bool = false,
                           get: @escaping (StatsAnalysisStore) -> StatsLagPeriod,
                           set: @escaping (StatsLagPeriod) -> Void) -> some View {
        Picker(L10n.string(title), selection: Binding(
            get: { get(store) },
            set: { value in set(value) })) {
                ForEach(values, id: \.self) { period in
                    Text(lag(period, allWhenNone: allWhenNone)).tag(period)
                }
            }
    }
}
