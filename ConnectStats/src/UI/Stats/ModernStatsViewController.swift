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
/// The analysis cards push the legacy screens for now (summary page, cumulative graph)
/// with the screen's `GCStatsMultiFieldConfig`; the Fields view pushes the modern one-field
/// screen (`OneFieldScreen`).
@objc(GCModernStatsViewController)
final class ModernStatsViewController: UIViewController {

    private let store: StatsStore

    @objc convenience init() {
        self.init(store: StatsStore(organizer: GCAppGlobal.organizer()))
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
        actions.openAnalyses = { [weak self] in self?.openAnalyses() }
        actions.openCumulative = { [weak self] in self?.openCumulative() }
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

    // MARK: - Pushed screens (legacy)

    private func openAnalyses() {
        let controller = GCModernStatsBridge.analysesController(config: store.config)
        navigationController?.pushViewController(controller, animated: true)
    }

    /// The legacy cumulative graph of the cumulative card's field. Loading the history
    /// reads every activity of the type: on the worker, as the legacy screen.
    private func openCumulative() {
        let metric = store.cumulativeMetric
        let config = store.config
        let typeKey = StatsSource.fieldTypeKey(store.controls)
        guard let field = GCField(for: metric.flag, andActivityType: typeKey) else { return }
        GCAppGlobal.worker().async { [weak self] in
            let serie = GCModernStatsBridge.historyFieldDataSerie(config: config, field: field)
            DispatchQueue.main.async {
                guard let self else { return }
                let controller = GCModernStatsBridge.historyGraphController(serie: serie, config: config,
                                                                            graphChoice: .cumulative)
                self.navigationController?.pushViewController(controller, animated: true)
            }
        }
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
