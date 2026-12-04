//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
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
import UIKit
import SafariServices
import RZUtils

/// Root of the settings tab when the modern UI is on (`GCTabBarController`), iPhone only.
/// Hosts `SettingsScreen` and pushes the sub-screens.
@objc(GCModernSettingsViewController)
final class ModernSettingsViewController: UIViewController {

    private let store: SettingsStore

    @objc convenience init() {
        self.init(store: SettingsStore())
    }

    init(store: SettingsStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        self.title = L10n.string("ui.settings.title")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)

        var actions = SettingsActions()
        actions.open = { [weak self] row in self?.open(row) }

        let host = UIHostingController(rootView: SettingsScreen(store: store, actions: actions))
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
        // Back from a sub-screen (services, profiles): their changes do not all notify.
        store.reload()
    }

    /// First run or incomplete profile (`GCTabBarController`): the services screen.
    @objc func showServices() {
        loadViewIfNeeded()
        open(.services)
    }

    private func push(_ controller: UIViewController) {
        navigationController?.pushViewController(controller, animated: true)
    }

    private func open(_ row: SettingsRow) {
        switch row {
        case .services: push(GCModernSettingsBridge.servicesController())
        case .profiles: push(GCModernSettingsBridge.profilesController())
        case .health: push(GCModernSettingsBridge.healthController())
        case .help: push(GCModernSettingsBridge.helpController())
        case .log: push(GCModernSettingsBridge.logController())
        case .debugActions: push(GCModernSettingsBridge.debugActionsController())
        case .filter:
            let controller = UIHostingController(rootView: FilterSettingsScreen())
            controller.title = L10n.string("ui.settings.row.filter")
            push(controller)
        case .blog:
            present(SFSafariViewController(url: store.openBlog()), animated: true)
        case .bugReport:
            startBugReport()
        default:
            break
        }
    }

    // MARK: - Bug report (same flow as the legacy settings)

    private func startBugReport() {
        guard GCModernSettingsBridge.hasDiagnostics() else {
            presentAlert(title: L10n.string("ui.settings.bug.title"), message: L10n.string("ui.settings.bug.nothing"),
                         actions: [UIAlertAction(title: L10n.string("ui.stats.done"), style: .cancel)])
            return
        }
        let includeData = GCModernSettingsBridge.isOn(.includeData)
        let message = L10n.string(includeData ? "ui.settings.bug.message.data" : "ui.settings.bug.message")
        presentAlert(title: L10n.string("ui.settings.bug.title"), message: message, actions: [
            UIAlertAction(title: L10n.string("ui.settings.bug.cancel"), style: .cancel),
            UIAlertAction(title: L10n.string("ui.settings.bug.submit"), style: .default) { [weak self] _ in
                if GCModernSettingsBridge.hasErrorFiles() && !includeData {
                    self?.confirmErrorFiles()
                } else {
                    self?.showBugReport(includingErrorFiles: false)
                }
            },
        ])
    }

    private func confirmErrorFiles() {
        presentAlert(title: L10n.string("ui.settings.bug.errors.title"), message: L10n.string("ui.settings.bug.errors.message"),
                     actions: [
                        UIAlertAction(title: L10n.string("ui.settings.bug.exclude"), style: .default) { [weak self] _ in
                            self?.showBugReport(includingErrorFiles: false)
                        },
                        UIAlertAction(title: L10n.string("ui.settings.bug.include"), style: .default) { [weak self] _ in
                            self?.showBugReport(includingErrorFiles: true)
                        },
                     ])
    }

    private func showBugReport(includingErrorFiles: Bool) {
        push(GCModernSettingsBridge.bugReportController(includingErrorFiles: includingErrorFiles))
    }

    private func presentAlert(title: String, message: String, actions: [UIAlertAction]) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        actions.forEach(alert.addAction)
        present(alert, animated: true)
    }
}
