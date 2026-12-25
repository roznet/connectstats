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

import Foundation
import Observation
import RZUtils

/// State of the modern settings screen: the rows to show and their current values, read
/// through `GCModernSettingsBridge`. Reloads on `kNotifySettingsChange` and profile changes.
@MainActor
@Observable
final class SettingsStore {

    private(set) var sections: [SettingsSection] = []
    private(set) var toggles: [SettingsRow: Bool] = [:]
    private(set) var choiceLabels: [SettingsRow: [String]] = [:]
    private(set) var choiceIndex: [SettingsRow: Int] = [:]
    private(set) var servicesStatus = ""
    private(set) var profileName = ""
    private(set) var profileCount = 0
    private(set) var blogCount = 0
    private(set) var blogMessage: String?
    private(set) var filterOn = true
    private(set) var versionText = ""
    private(set) var buildText = ""
    /// Shown once after the version taps turned debug mode on or off.
    var debugModeMessage: String?

    @ObservationIgnored private var tokens: [NSObjectProtocol] = []
    @ObservationIgnored private var debugTaps = DebugTapCounter()

    init() {
        reload()
    }

    deinit {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }

    func start() {
        guard tokens.isEmpty else { return }
        for name in [Notification.Name(kNotifySettingsChange), GarminHealth.didChange] {
            tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            })
        }
    }

    func reload() {
        let debugMode = GCModernSettingsBridge.isOn(.debugMode)
        sections = SettingsModel.sections(fullVersion: GCModernSettingsBridge.isFullVersion(),
                                          testerBuild: ModernUI.isTesterBuild, debugMode: debugMode,
                                          healthData: UIDevice.current.userInterfaceIdiom == .phone
                                              && !GarminHealth.shared.days.isEmpty)
        var toggles: [SettingsRow: Bool] = [:]
        var labels: [SettingsRow: [String]] = [:]
        var index: [SettingsRow: Int] = [:]
        for row in sections.flatMap(\.rows) {
            if let toggle = SettingsModel.toggle(row) {
                toggles[row] = GCModernSettingsBridge.isOn(toggle)
            }
            if let choice = SettingsModel.choice(row) {
                labels[row] = GCModernSettingsBridge.choices(for: choice)
                index[row] = GCModernSettingsBridge.selectedIndex(for: choice)
            }
        }
        self.toggles = toggles
        self.choiceLabels = labels
        self.choiceIndex = index
        servicesStatus = GCModernSettingsBridge.servicesStatus()
        profileName = GCModernSettingsBridge.currentProfileName()
        profileCount = GCModernSettingsBridge.countOfProfiles()
        blogCount = GCModernSettingsBridge.countOfBlogMessages()
        blogMessage = GCModernSettingsBridge.latestBlogMessage()
        filterOn = GCModernSettingsBridge.isOn(.filterBadValues)
        versionText = GCModernSettingsBridge.versionText()
        buildText = GCModernSettingsBridge.buildText()
    }

    // MARK: - Writes

    func set(_ row: SettingsRow, on: Bool) {
        guard let toggle = SettingsModel.toggle(row) else { return }
        GCModernSettingsBridge.set(toggle, on: on)
        reload()
    }

    func select(_ row: SettingsRow, index: Int) {
        guard let choice = SettingsModel.choice(row) else { return }
        GCModernSettingsBridge.select(index, for: choice)
        reload()
    }

    /// A tap on the version: the `SettingsModel.debugTaps`th toggles debug mode.
    func tapVersion() {
        guard debugTaps.tap() else { return }
        let on = !GCModernSettingsBridge.isOn(.debugMode)
        GCModernSettingsBridge.set(.debugMode, on: on)
        debugModeMessage = L10n.string(on ? "ui.settings.debug.on" : "ui.settings.debug.off")
        reload()
    }

    /// The blog link to open; marks the messages read.
    func openBlog() -> URL {
        let url = GCModernSettingsBridge.openBlogMessages()
        reload()
        return url
    }
}
