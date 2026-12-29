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

/// Root of the settings tab when the modern UI is on (`GCTabBarController`); on iPad, pushed
/// in the list column (`GCSplitViewController`).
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

    /// First run or incomplete profile (`showSettingsServices`): the services screen.
    @objc func showServices() {
        loadViewIfNeeded()
        open(.services)
    }

    /// Edits a manual copy of the zones; saving pops back to the list.
    private func editZones(_ calculator: GCHealthZoneCalculator) {
        let manual = GCModernSettingsBridge.manualZoneCalculator(from: calculator)
        let screen = ZoneEditorScreen(calculator: manual, onSaved: { [weak self] in
            self?.navigationController?.popViewController(animated: true)
        })
        pushHosted(screen, title: "ui.settings.zones.title")
    }

    /// Same page as the legacy help screen.
    static let helpURL = URL(string: "https://ro-z.net/blog/connectstats/documentation/")!

    private func pushHosted<Content: View>(_ view: Content, title key: String) {
        let controller = UIHostingController(rootView: view)
        controller.title = L10n.string(key)
        push(controller)
    }

    private func push(_ controller: UIViewController) {
        navigationController?.pushViewController(controller, animated: true)
    }

    private func open(_ row: SettingsRow) {
        switch row {
        case .services:
            var actions = ServicesActions()
            actions.openHelp = { [weak self] in
                self?.present(SFSafariViewController(url: GCModernServicesBridge.helpURL()), animated: true)
            }
            actions.openHealthKitSource = { [weak self] in
                self?.pushHosted(HealthKitSourceScreen(), title: "ui.services.source")
            }
            actions.openConnectClaude = { [weak self] in
                guard let self else { return }
                self.push(ConnectClaudePresenter.shared.controller(onSignIn: { [weak self] in
                    self?.navigationController?.popViewController(animated: true)
                }))
            }
            actions.openGarminHealth = { [weak self] in
                self?.pushHosted(HealthSwitchScreen(store: HealthSwitchStore(), onSignIn: { [weak self] in
                    self?.navigationController?.popViewController(animated: true)
                }), title: "ui.healthswitch.title")
            }
            actions.openDeleteAccount = { [weak self] in
                self?.pushHosted(DeleteAccountScreen(store: DeleteAccountStore()), title: "ui.deleteaccount.title")
            }
            pushHosted(ServicesScreen(store: ServicesStore(), actions: actions), title: "ui.settings.row.services")
        case .profiles:
            let screen = ProfilesScreen(openCache: { [weak self] in
                self?.pushHosted(CacheScreen(), title: "ui.settings.profiles.cache")
            })
            pushHosted(screen, title: "ui.settings.row.profiles")
        case .health:
            let screen = HealthZonesScreen(editZones: { [weak self] calculator in self?.editZones(calculator) })
            pushHosted(screen, title: "ui.settings.row.health")
        case .help:
            present(SFSafariViewController(url: Self.helpURL), animated: true)
        case .licences: pushHosted(LicencesScreen(), title: "ui.settings.row.licences")
        case .log: pushHosted(LogScreen(), title: "ui.settings.row.log")
        case .debugActions: pushHosted(DebugActionsScreen(), title: "ui.settings.row.debugActions")
        case .filter:
            pushHosted(FilterSettingsScreen(), title: "ui.settings.row.filter")
        case .blog:
            present(SFSafariViewController(url: store.openBlog()), animated: true)
        case .bugReport:
            startBugReport()
        default:
            break
        }
    }

    // MARK: - Bug report

    /// Asked for every report, never remembered: the message says what is sent either way.

    private func startBugReport() {
        guard GCModernSettingsBridge.hasDiagnostics() else {
            presentAlert(title: L10n.string("ui.settings.bug.title"), message: L10n.string("ui.settings.bug.nothing"),
                         actions: [UIAlertAction(title: L10n.string("ui.stats.done"), style: .cancel)])
            return
        }
        presentAlert(title: L10n.string("ui.settings.bug.title"), message: L10n.string("ui.settings.bug.message"), actions: [
            UIAlertAction(title: L10n.string("ui.settings.bug.with"), style: .default) { [weak self] _ in
                self?.showBugReport(activities: true, errorFiles: true)
            },
            UIAlertAction(title: L10n.string("ui.settings.bug.without"), style: .default) { [weak self] _ in
                if GCModernSettingsBridge.hasErrorFiles() {
                    self?.confirmErrorFiles()
                } else {
                    self?.showBugReport(activities: false, errorFiles: false)
                }
            },
            UIAlertAction(title: L10n.string("ui.settings.bug.cancel"), style: .cancel),
        ])
    }

    private func confirmErrorFiles() {
        presentAlert(title: L10n.string("ui.settings.bug.errors.title"), message: L10n.string("ui.settings.bug.errors.message"),
                     actions: [
                        UIAlertAction(title: L10n.string("ui.settings.bug.exclude"), style: .default) { [weak self] _ in
                            self?.showBugReport(activities: false, errorFiles: false)
                        },
                        UIAlertAction(title: L10n.string("ui.settings.bug.include"), style: .default) { [weak self] _ in
                            self?.showBugReport(activities: false, errorFiles: true)
                        },
                     ])
    }

    private func showBugReport(activities: Bool, errorFiles: Bool) {
        push(GCModernSettingsBridge.bugReportController(includingActivities: activities, errorFiles: errorFiles))
    }

    private func presentAlert(title: String, message: String, actions: [UIAlertAction]) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        actions.forEach(alert.addAction)
        present(alert, animated: true)
    }
}
