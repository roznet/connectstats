//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import UIKit
import SwiftUI
import RZUtils
import RZChartSpec
import RZCharts

/// The modern one-field screen (replaces `GCStatsOneFieldViewController`), pushed from the
/// Fields view of the modern stats screen.
@objc(GCModernOneFieldViewController)
final class ModernOneFieldViewController: UIViewController {

    private let store: OneFieldStore
    private let navigator = NumberNavigator(organizer: GCAppGlobal.organizer())

    init(store: OneFieldStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        self.title = store.field.displayName()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)
        navigator.host = self
        let host = UIHostingController(rootView: OneFieldScreen(store: store, openActivity: { [navigator] in navigator.openActivity($0) },
                                                                openPeriod: { [navigator] in navigator.openPeriod($0, fieldKey: $1) }))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
        store.start()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            Theme.applyNavigationBarAppearance(to: nav.navigationBar)
        }
    }
}

/// One field over history: the field against another (x picker) with the regression line,
/// a second chart (history per period, fitness and fatigue, or distribution), and the
/// statistics of each period compared with the one before. Every option of the legacy
/// screen is on screen or in the options sheet.
struct OneFieldScreen: View {
    @Bindable var store: OneFieldStore
    var openActivity: (String) -> Void = { _ in }
    /// With the field to show for its activities.
    var openPeriod: (StatsPeriod, String) -> Void = { _, _ in }
    @State private var showOptions = false
    /// The dot chosen in the scatter, an activity id.
    @State private var dot: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                if let model = store.model {
                    header(model)
                    scatterCard(model)
                    secondCard(model)
                    periodsCard(model)
                } else {
                    DetailCard {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.l)
            .padding(.vertical, Theme.Spacing.m)
            .readableColumn()
        }
        .accessibilityIdentifier("oneFieldScreen")
        .background(Theme.Color.background)
        .safeAreaInset(edge: .top, spacing: 0) {
            controlBar
        }
        .overlay(alignment: .top) {
            if store.isBuilding && store.model != nil {
                ProgressView().padding(.top, 80)
            }
        }
        .sheet(isPresented: $showOptions) {
            OneFieldOptionsSheet(store: store)
                .presentationDetents([.medium, .large])
        }
    }

    // MARK: Controls

    /// The calendar unit and the lookback, always visible; the rest in the options sheet.
    private var controlBar: some View {
        HStack(spacing: Theme.Spacing.s) {
            Picker(L10n.string("ui.stats.period"), selection: Binding(
                get: { store.config.controls.period },
                set: { period in store.update { $0.controls.period = period } })) {
                    ForEach(StatsControls.periods(for: .calendar), id: \.self) { period in
                        Text(L10n.string("ui.stats.period.\(period.rawValue)")).tag(period)
                    }
                }
                .pickerStyle(.segmented)
            Menu {
                Picker(L10n.string("ui.stats.lookback"), selection: Binding(
                    get: { store.config.controls.lookback },
                    set: { value in store.update { $0.controls.lookback = value } })) {
                        ForEach(StatsControls.lookbacks(for: store.config.controls.period), id: \.self) { value in
                            Text(L10n.string("ui.stats.lookback.\(value.rawValue)")).tag(value)
                        }
                    }
            } label: {
                Text(L10n.string("ui.stats.lookback.\(store.config.controls.lookback.rawValue)"))
                    .font(Theme.Font.chip)
                    .lineLimit(1)
            }
            .accessibilityLabel(L10n.string("ui.stats.lookback"))
            Button { showOptions = true } label: {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 32, height: 28)
            }
            .accessibilityLabel(L10n.string("ui.stats.options"))
        }
        .padding(.horizontal, Theme.Spacing.l)
        .padding(.vertical, Theme.Spacing.s)
        .background(.bar)
    }

    // MARK: Cards

    private func header(_ model: OneFieldModel) -> some View {
        DetailCard {
            Text(model.title)
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textPrimary)
            Text(model.subtitle)
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
        }
    }

    private func scatterCard(_ model: OneFieldModel) -> some View {
        DetailCard {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(text: model.scatterTitle, symbol: "chart.dots.scatter")
                Spacer()
                if !model.xChoices.isEmpty {
                    Menu {
                        Picker(L10n.string("ui.stats.onefield.x"), selection: Binding(
                            get: { store.config.xFieldKey ?? "" },
                            set: { key in store.update { $0.xFieldKey = key } })) {
                                ForEach(model.xChoices) { choice in
                                    Text(choice.name).tag(choice.key)
                                }
                            }
                    } label: {
                        Image(systemName: "arrow.left.and.right.circle")
                    }
                    .accessibilityLabel(L10n.string("ui.stats.onefield.x"))
                }
            }
            chart(model.scatter, empty: model.empty, id: "scatter-\(store.config.xFieldKey ?? "")-\(store.config.controls.lookback)")
            if let points = model.scatter?.points, !points.isEmpty {
                ChartPointRow(points: points, selected: $dot, open: openActivity)
                    .accessibilityIdentifier("oneFieldDot")
            }
        }
    }

    private func secondCard(_ model: OneFieldModel) -> some View {
        DetailCard {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(text: model.secondTitle, symbol: "chart.bar.xaxis")
                Spacer()
                if store.config.secondGraph == .history {
                    Menu {
                        Picker(L10n.string("ui.stats.onefield.graph"), selection: Binding(
                            get: { store.config.controls.graph },
                            set: { value in store.update { $0.controls.graph = value } })) {
                                ForEach(StatsControls.Graph.allCases, id: \.self) { graph in
                                    Text(L10n.string("ui.stats.onefield.graph.\(graph.rawValue)")).tag(graph)
                                }
                            }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel(L10n.string("ui.stats.onefield.graph"))
                }
            }
            Picker(L10n.string("ui.stats.onefield.second"), selection: Binding(
                get: { store.config.secondGraph },
                set: { value in store.update { $0.secondGraph = value } })) {
                    ForEach(OneFieldSecondGraph.allCases, id: \.self) { graph in
                        Text(L10n.string("ui.stats.onefield.second.\(graph.rawValue)")).tag(graph)
                    }
                }
                .pickerStyle(.segmented)
            chart(model.second, empty: model.empty,
                  id: "second-\(store.config.secondGraph)-\(store.config.controls.graph)-\(store.config.controls.period)")
        }
    }

    @ViewBuilder
    private func chart(_ chart: OneFieldChart?, empty: String, id: String) -> some View {
        if let chart {
            ChartView(spec: chart.spec, style: StatsStyle.style, calendar: GCAppGlobal.calculationCalendar())
                .choosesChartPoint(chart.points, selected: $dot, byX: false)
                // ChartView keeps its zoom in @State: a new configuration starts afresh. So does new
                // data, which comes after the configuration that asked for it (#252).
                .id("\(id)|\(ChartLayout.xExtent(chart.spec))")
                .frame(height: 260)
            if !chart.legend.isEmpty {
                OneFieldLegend(items: chart.legend)
            }
            if let note = chart.note {
                StatsNote(text: note)
            }
        } else {
            Text(store.isBuilding ? L10n.string("Pending...") : empty)
                .font(Theme.Font.secondary)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 80)
        }
    }

    @ViewBuilder
    private func periodsCard(_ model: OneFieldModel) -> some View {
        if !model.periods.isEmpty {
            DetailCard {
                CardTitle(text: L10n.string("ui.stats.onefield.periods"), symbol: "calendar")
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.s) {
                    ForEach(Array(model.periods.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider() }
                        Button {
                            if let period = store.period(row) { openPeriod(period, store.field.key) }
                        } label: {
                            OneFieldPeriodView(row: row)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("oneFieldPeriod-\(index)")
                    }
                }
            }
        }
    }
}

private struct OneFieldPeriodView: View {
    let row: OneFieldPeriodRow

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text(row.title)
                    .font(Theme.Font.cardTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer(minLength: 4)
                NumberTapMark()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .topLeading)],
                      alignment: .leading, spacing: Theme.Spacing.s) {
                ForEach(row.values) { value in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(value.caption)
                            .font(Theme.Font.metricCaption)
                            .textCase(.uppercase)
                            .foregroundStyle(Theme.Color.textSecondary)
                        Text(value.value)
                            .font(Theme.Font.metricValue)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        if let comparison = value.comparison {
                            Text(comparison)
                                .font(Theme.Font.secondary)
                                .foregroundStyle(value.comparisonIsBetter == true
                                                 ? Theme.Color.accentInk : Theme.Color.textSecondary)
                        }
                    }
                }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct OneFieldLegend: View {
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

/// Period type and comparison (the legacy long-press popover's other segments).
private struct OneFieldOptionsSheet: View {
    @Bindable var store: OneFieldStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    picker("ui.stats.periodtype", StatsControls.PeriodType.allCases, value: \.periodType,
                           label: { "ui.stats.periodtype.\($0.rawValue)" })
                    picker("ui.stats.comparison", StatsControls.Comparison.allCases, value: \.comparison,
                           label: { "ui.stats.comparison.\($0.rawValue)" })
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

    private func picker<Value: Hashable>(_ title: String, _ values: [Value],
                                         value path: WritableKeyPath<StatsControls, Value>,
                                         label: @escaping (Value) -> String) -> some View {
        Picker(L10n.string(title), selection: Binding(
            get: { store.config.controls[keyPath: path] },
            set: { value in store.update { $0.controls[keyPath: path] = value } })) {
                ForEach(values, id: \.self) { value in
                    Text(L10n.string(label(value))).tag(value)
                }
            }
    }
}
