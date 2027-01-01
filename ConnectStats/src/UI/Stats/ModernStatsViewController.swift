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
/// iPhone stats tab; on iPad, pushed in the detail column (`GCSplitViewController`).
///
/// The analysis cards push their modern full screen (`StatsAnalysisScreen`); the Fields
/// view pushes the modern one-field screen (`OneFieldScreen`).
@objc(GCModernStatsViewController)
final class ModernStatsViewController: UIViewController {

    private let store: StatsStore

    @objc convenience init() {
        self.init(store: StatsStore(organizer: GCAppGlobal.organizer(), health: HealthStatsStore.current(),
                                    // iPhone only for now, as health
                                    muscles: UIDevice.current.userInterfaceIdiom == .phone
                                        ? MuscleStatsStore.current(organizer: GCAppGlobal.organizer()) : nil))
    }

    init(store: StatsStore) {
        self.store = store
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
        actions.filterList = { [weak self] date in self?.filterList(date) }

        let host = UIHostingController(rootView: StatsScreen(store: store, actions: actions))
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
        let host = UIHostingController(rootView: StatsAnalysisScreen(store: analysis))
        navigationController?.pushViewController(host, animated: true)
    }

    /// The modern one-field screen, with the Fields view's slicing.
    private func openField(_ key: String) {
        guard let field = store.field(forKey: key) else { return }
        let oneField = OneFieldStore(field: field, allFields: store.allFields, controls: store.controls,
                                     base: store.config, organizer: GCAppGlobal.organizer())
        navigationController?.pushViewController(ModernOneFieldViewController(store: oneField), animated: true)
    }

    /// The activity list on one period, as a legacy calendar row does.
    private func filterList(_ date: Date) {
        GCAppGlobal.focusOnList(withFilter: GCModernStatsBridge.listFilter(config: store.config, date: date))
    }
}
