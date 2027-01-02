//  MIT License
//
//  Created on 03/12/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//

import UIKit
import SwiftUI
import RZUtils

/// The modern stats tab (`designs/ui-modernization.md` §5.3): hosts `StatsScreen`.
/// Root of the stats tab (`GCTabBarController`).
///
/// The analysis cards push their modern full screen (`StatsAnalysisScreen`); the Fields
/// view pushes the modern one-field screen (`OneFieldScreen`). A number opens its card, a bar its
/// period (`StatsPeriodScreen`), both by `NumberNavigator`.
@objc(GCModernStatsViewController)
final class ModernStatsViewController: UIViewController {

    private let store: StatsStore
    private let numbers: NumberCardStore
    private let navigator: NumberNavigator

    @objc convenience init() {
        self.init(store: StatsStore(organizer: GCAppGlobal.organizer(), health: HealthStatsStore.current(),
                                    muscles: MuscleStatsStore.current(organizer: GCAppGlobal.organizer())))
    }

    init(store: StatsStore) {
        self.store = store
        numbers = NumberCardStore(organizer: GCAppGlobal.organizer(), health: GCAppGlobal.health())
        navigator = NumberNavigator(organizer: GCAppGlobal.organizer())
        super.init(nibName: nil, bundle: nil)
        self.title = L10n.string("Stats")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)

        var actions = StatsActions()
        actions.openAnalysis = { [weak self] kind in self?.openAnalysis(kind) }
        actions.openField = { [weak self] key in self?.openField(key) }
        actions.openPeriod = { [weak self] start in
            guard let self, let period = self.store.period(starting: start) else { return }
            self.navigator.openPeriod(period, fieldKey: nil)
        }
        actions.openTrend = { [weak self] in
            guard let self, let trend = self.store.trendStats() else { return }
            self.navigator.openStats(trend.field, controls: trend.controls)
        }
        actions.openDay = { [weak self] date in self?.navigator.openDay(date) }
        actions.openNumber = { [weak self] number in self?.numbers.open(number) }

        navigator.host = self
        let host = UIHostingController(rootView: StatsScreen(store: store, actions: actions, numbers: numbers,
                                                             numberActions: navigator.actions(numbers)))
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
            nav.setNavigationBarHidden(false, animated: animated)
        }
        store.refreshIfDayChanged()
    }

    // MARK: - Links (GCAppActions)

    @objc var config: GCStatsMultiFieldConfig {
        store.config
    }

    /// The stats on these choices, back from a pushed screen.
    @objc(showConfig:)
    func show(config: GCStatsMultiFieldConfig) {
        navigationController?.popToViewController(self, animated: true)
        store.update { $0 = StatsControls(config: config) }
    }

    // MARK: - Pushed screens

    /// The modern full screen of an analysis card, on the card's sport and field.
    private func openAnalysis(_ kind: StatsAnalysisKind) {
        let analysis = StatsAnalysisStore(kind: kind, controls: store.controls, config: store.config,
                                          organizer: GCAppGlobal.organizer(),
                                          cumulativeMetric: store.cumulativeMetric,
                                          bestRollingKey: store.analyses?.bestRollingKey ?? store.bestRollingKey,
                                          healthDays: HealthStatsStore.currentDays)
        let host = UIHostingController(rootView: StatsAnalysisScreen(store: analysis) { [weak self] in self?.navigator.openDay($0) })
        navigationController?.pushViewController(host, animated: true)
    }

    /// The modern one-field screen, with the Fields view's slicing.
    private func openField(_ key: String) {
        guard let field = store.field(forKey: key) else { return }
        let oneField = OneFieldStore(field: field, allFields: store.allFields, controls: store.controls,
                                     base: store.config, organizer: GCAppGlobal.organizer())
        navigationController?.pushViewController(ModernOneFieldViewController(store: oneField), animated: true)
    }
}
