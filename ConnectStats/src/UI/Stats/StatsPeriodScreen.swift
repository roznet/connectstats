//  MIT License
//
//  Created on 02/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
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
import Observation
import RZUtils
import SwiftUI
import UIKit

/// State of the screen of one week, month or year. Read on the worker, as the stats.
@MainActor
@Observable
final class StatsPeriodStore {

    private(set) var model: StatsPeriodModel?
    let period: StatsPeriod
    let fieldKey: String?

    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    init(period: StatsPeriod, fieldKey: String?, organizer: GCActivitiesOrganizer) {
        self.period = period
        self.fieldKey = fieldKey
        self.organizer = organizer
    }

    deinit {
        changesTask?.cancel()
    }

    /// Observe the organizer and the settings, and build. Idempotent.
    func start() {
        guard observer == nil else { return }
        let observer = ModelObserver(organizer: organizer)
        self.observer = observer
        let changes = observer.changes
        changesTask = Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                switch change {
                case .activitiesChanged, .settingsChanged: self.rebuild()
                default: break
                }
            }
        }
        rebuild()
    }

    private func rebuild() {
        generation += 1
        let gen = generation
        let period = self.period
        let fieldKey = self.fieldKey
        let activities: [GCActivity] = period.slicing.useFilter ? organizer.filteredActivities() : organizer.activities
        let calendar = GCAppGlobal.calculationCalendar()
        let builder = StatsPeriodBuilder(system: GCUnit.getGlobalSystem(), locale: .autoupdatingCurrent, calendar: calendar)
        GCAppGlobal.worker().async { [weak self] in
            let model = builder.model(StatsSource.period(period, fieldKey: fieldKey, activities: activities, calendar: calendar))
            Task { @MainActor [weak self] in
                guard let self, self.generation == gen else { return }
                self.model = model
            }
        }
    }

    /// The search of the activity list with the same activities. Only for calendar periods: the list
    /// can't search the others.
    var listFilter: String? {
        guard period.slicing.periodType == .calendar else { return nil }
        return GCModernStatsBridge.listFilter(config: period.slicing.controls.config(from: nil), date: period.start)
    }
}

/// Hosts the period's screen, pushed over the one it was opened from.
final class StatsPeriodViewController: UIViewController {

    private let store: StatsPeriodStore
    private let numbers: NumberCardStore
    private let navigator: NumberNavigator

    init(period: StatsPeriod, fieldKey: String?, organizer: GCActivitiesOrganizer) {
        store = StatsPeriodStore(period: period, fieldKey: fieldKey, organizer: organizer)
        numbers = NumberCardStore(organizer: organizer, health: nil, listedPeriod: period)
        navigator = NumberNavigator(organizer: organizer)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)
        navigator.host = self
        let screen = StatsPeriodScreen(store: store, numbers: numbers, actions: navigator.actions(numbers)) { filter in
            GCAppGlobal.focusOnList(withFilter: filter)
        }
        let host = UIHostingController(rootView: screen)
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
        if let bar = navigationController?.navigationBar {
            Theme.applyNavigationBarAppearance(to: bar)
        }
    }
}

/// A week, a month or a year: its numbers, which open their card, then its activities.
struct StatsPeriodScreen: View {
    let store: StatsPeriodStore
    let numbers: NumberCardStore
    let actions: NumberCardActions
    let showInList: (String) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                if let model = store.model {
                    header(model)
                    if !model.rows.isEmpty {
                        activities(model)
                    }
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
        .accessibilityIdentifier("statsPeriod")
        .background(Theme.Color.background)
        .numberCard(numbers, actions: actions)
    }

    private func header(_ model: StatsPeriodModel) -> some View {
        DetailCard {
            Text(model.title)
                .font(Theme.Font.summaryHeadline)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("statsPeriodTitle")
            Text(model.subtitle)
                .font(Theme.Font.cardSubtitle)
                .foregroundStyle(Theme.Color.textSecondary)
            StatsValuesGrid(values: model.values, expanded: true) { metric in
                if let ref = store.period.number(metric) { numbers.open(ref) }
            }
            if let filter = store.listFilter, !model.rows.isEmpty {
                Button { showInList(filter) } label: {
                    Label(L10n.string("ui.stats.period.list"), systemImage: "list.bullet")
                        .font(Theme.Font.chip)
                        .frame(minHeight: 32)
                }
                .tint(Theme.Color.accentInk)
                .accessibilityIdentifier("statsPeriodList")
            }
        }
    }

    private func activities(_ model: StatsPeriodModel) -> some View {
        DetailCard {
            CardTitle(text: model.fieldName, symbol: "list.bullet")
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { Divider() }
                    Button { actions.openActivity(row.id) } label: {
                        HStack(spacing: Theme.Spacing.m) {
                            Image(systemName: row.symbol)
                                .foregroundStyle(Theme.Color.sport(row.sport))
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text(row.title)
                                    .font(Theme.Font.cardTitle)
                                    .foregroundStyle(Theme.Color.textPrimary)
                                    .lineLimit(1)
                                Text(row.detail)
                                    .font(Theme.Font.cardSubtitle)
                                    .foregroundStyle(Theme.Color.textSecondary)
                            }
                            Spacer(minLength: 4)
                            Text(row.value)
                                .font(Theme.Font.metricValue)
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(1)
                                .layoutPriority(1)
                            NumberTapMark()
                        }
                        .frame(minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(row.accessibilityLabel)
                    .accessibilityIdentifier("statsPeriodActivity-\(index)")
                }
            }
        }
    }
}

/// The values of a period, in the Periods view and on the period's own screen. Each opens its card.
struct StatsValuesGrid: View {
    let values: [StatsCalendarValue]
    /// With the highest and the lowest.
    let expanded: Bool
    let open: (StatsMetric) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), alignment: .topLeading)],
                  alignment: .leading, spacing: Theme.Spacing.s) {
            ForEach(values) { value in
                if let metric = StatsMetric(rawValue: value.metric) {
                    Button { open(metric) } label: { cell(value) }
                        .buttonStyle(.plain)
                        .accessibilityHint(L10n.string("ui.number.hint"))
                        .accessibilityIdentifier("statsValue-\(value.metric)")
                }
            }
        }
    }

    private func cell(_ value: StatsCalendarValue) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 3) {
                Text(value.caption)
                    .font(Theme.Font.metricCaption)
                    .textCase(.uppercase)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                NumberTapMark()
            }
            Text(value.value)
                .font(Theme.Font.metricValue)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let comparison = value.comparison {
                Text(comparison)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(value.comparisonIsBetter == true ? Theme.Color.accentInk : Theme.Color.textSecondary)
            }
            if expanded, let range = value.range {
                Text(range)
                    .font(Theme.Font.secondary)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
