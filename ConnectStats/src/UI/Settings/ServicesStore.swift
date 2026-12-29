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
import RZUtilsSwift
import UIKit

/// One account row: what it says and what a tap does.
struct ServicesAccountState: Hashable {
    var title = ""
    var subtitle = ""
    var signedIn = false
    /// ConnectStats with Garmin direct credentials missing: a tap does nothing.
    var blocked = false
}

/// State of the modern services screen, read through `GCModernServicesBridge`. Reloads on
/// settings changes and on the web connection's progress, so an account row follows a sign in.
@MainActor
@Observable
final class ServicesStore {

    private(set) var sections: [ServicesSection] = []
    private(set) var toggles: [ServicesRow: Bool] = [:]
    private(set) var details: [ServicesRow: String] = [:]
    private(set) var choiceLabels: [ServicesRow: [String]] = [:]
    private(set) var choiceIndex: [ServicesRow: Int] = [:]
    private(set) var choiceText: [ServicesRow: String] = [:]
    private(set) var accounts: [ServicesRow: ServicesAccountState] = [:]
    private(set) var statuses: [ServicesSection.Kind: String] = [:]
    private(set) var healthKitSource = ""
    private(set) var garminLoginName = ""
    private(set) var garminPasswordSet = false
    /// The user's Garmin health switch, for the row
    private(set) var healthState: GarminHealthState?
    /// Connections known, for the row. nil: none or not known
    private(set) var claudeConnections: Int?
    /// Logging out also ends Claude's access: say so before
    private(set) var claudeMayBeConnected = false
    /// The account is being deleted: what is left to do at Garmin
    private(set) var accountDeleted: AccountDeletionGarmin?
    /// Photos in activities: on only if iOS allows it too
    private(set) var photosOn = false
    /// iOS is asking for photo access: a reload meanwhile must not show the toggle off
    @ObservationIgnored private var askingForPhotos = false
    /// The user shares only selected photos with the app
    private(set) var photosLimited = false
    /// iOS doesn't allow photos: only its Settings can change that
    var photosDenied = false
    /// Set when a logout made here couldn't be told to the server
    var claudeLogoutFailed = false

    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var logoutTask: Task<Void, Never>?
    @ObservationIgnored private var deletionTask: Task<Void, Never>?

    init() {
        reload()
    }

    deinit {
        changesTask?.cancel()
        logoutTask?.cancel()
        deletionTask?.cancel()
    }

    func start() {
        guard observer == nil else { return }
        let observer = ModelObserver(organizer: GCAppGlobal.organizer(), web: GCAppGlobal.web())
        self.observer = observer
        let changes = observer.changes
        changesTask = Task { [weak self] in
            for await _ in changes {
                guard let self = self else { return }
                self.reload()
            }
        }
        logoutTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: GCClaudeLogout.changed).map({ _ in () }) {
                guard let self = self else { return }
                self.reload()
            }
        }
        deletionTask = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: GCAccountDeletion.changed).map({ _ in () }) {
                guard let self = self else { return }
                self.reload()
            }
        }
    }

    func reload() {
        var flags = ServicesFlags()
        flags.debugMode = GCModernServicesBridge.showsDebugRows()
        flags.hasDebugKeys = GCModernServicesBridge.hasDebugKeys()
        flags.garminCredentials = GCModernServicesBridge.showsGarminCredentials()
        flags.connectStatsAccount = GCModernServicesBridge.showsConnectStatsAccount()
        flags.historyPermission = GCModernServicesBridge.needsHistoryPermission()
        healthState = GarminHealth.shared.state
        // Health shows on iPhone only for now, but what is on can be turned off anywhere
        flags.garminHealth = healthState.map { $0 != .off || UIDevice.current.userInterfaceIdiom == .phone } ?? false
        let claude = ClaudeAccessStatus.current
        // Signing in again helps only when the server gives the new login a token
        flags.connectClaude = !claude.offeredScopes.isEmpty || (claude.connections ?? 0) > 0
            || (claude.kind == .loginNeeded && GCGarminLoginSetting.isOAuth2)
        flags.claudeLogoutPending = GCClaudeLogout.shared.accessMayBeOpen
        accountDeleted = GCAccountDeletion.notice
        flags.accountDeleted = accountDeleted != nil
        flags.deleteAccount = GCAccountDeletion.isOffered
        claudeConnections = claude.connections.flatMap { $0 > 0 ? $0 : nil }
        claudeMayBeConnected = claude.mayHaveConnections
        flags.healthKit = GCModernServicesBridge.showsHealthKit()
        flags.healthKitSupported = GCModernServicesBridge.healthKitSupported()
        flags.photos = true
        let photoAccess = ActivityPhotoLibrary.shared.readableAccess
        photosOn = askingForPhotos || photoAccess != nil
        photosLimited = photoAccess == .limited
        sections = ServicesModel.sections(flags)

        var toggles: [ServicesRow: Bool] = [:]
        var details: [ServicesRow: String] = [:]
        var labels: [ServicesRow: [String]] = [:]
        var index: [ServicesRow: Int] = [:]
        var text: [ServicesRow: String] = [:]
        var accounts: [ServicesRow: ServicesAccountState] = [:]
        for row in sections.flatMap(\.rows) {
            if let toggle = ServicesModel.toggle(row) {
                toggles[row] = GCModernServicesBridge.isOn(toggle)
                details[row] = GCModernServicesBridge.detail(for: toggle)
            }
            if let choice = ServicesModel.choice(row) {
                labels[row] = GCModernServicesBridge.choices(for: choice)
                index[row] = GCModernServicesBridge.selectedIndex(for: choice)
                text[row] = GCModernServicesBridge.selectedText(for: choice)
            }
            if let account = ServicesModel.account(row) {
                accounts[row] = ServicesAccountState(
                    title: GCModernServicesBridge.accountTitle(account),
                    subtitle: GCModernServicesBridge.accountSubtitle(account),
                    signedIn: GCModernServicesBridge.isSignedIn(account),
                    blocked: account == .connectStats && GCModernServicesBridge.needsGarminCredentials())
            }
        }
        self.toggles = toggles
        self.details = details
        self.choiceLabels = labels
        self.choiceIndex = index
        self.choiceText = text
        self.accounts = accounts
        statuses = [.garmin: GCModernServicesBridge.garminStatus(),
                    .strava: GCModernServicesBridge.stravaStatus(),
                    .healthKit: GCModernServicesBridge.healthKitStatus()]
        healthKitSource = GCModernServicesBridge.healthKitSourceText()
        garminLoginName = GCModernServicesBridge.garminLoginName()
        garminPasswordSet = !GCModernServicesBridge.garminPassword().isEmpty
    }

    // MARK: - Writes

    func set(_ row: ServicesRow, on: Bool) {
        guard let toggle = ServicesModel.toggle(row) else { return }
        GCModernServicesBridge.set(toggle, on: on)
        reload()
    }

    /// Opt-in: iOS asks for access the first time the user turns this on, never before.
    func setPhotos(on: Bool) {
        guard on else {
            ActivityPhotoLibrary.shared.setEnabled(false)
            reload()
            return
        }
        // Shown on while iOS asks
        askingForPhotos = true
        photosOn = true
        Task { [weak self] in
            let access = await ActivityPhotoLibrary.shared.requestAccess()
            ActivityPhotoLibrary.shared.setEnabled(access.canRead)
            self?.askingForPhotos = false
            self?.photosDenied = !access.canRead
            self?.reload()
        }
    }

    func select(_ row: ServicesRow, index: Int) {
        guard let choice = ServicesModel.choice(row) else { return }
        GCModernServicesBridge.select(index, for: choice)
        reload()
    }

    func signIn(_ row: ServicesRow) {
        guard let account = ServicesModel.account(row) else { return }
        GCModernServicesBridge.signIn(account)
        reload()
    }

    func signOut(_ row: ServicesRow) {
        guard let account = ServicesModel.account(row) else { return }
        if account == .connectStats {
            RZSLog.info("Log out of \(accountName(row))")
            GCConnectStatsRequest.logout { [weak self] accessMayBeOpen in
                self?.claudeLogoutFailed = accessMayBeOpen
                self?.reload()
            }
        } else {
            GCModernServicesBridge.signOut(account)
        }
        reload()
    }

    func retryClaudeLogout() {
        GCClaudeLogout.shared.retryNow()
    }

    func dismissAccountDeleted() {
        GCAccountDeletion.setNotice(nil)
        reload()
    }

    func allowHistoricalData() {
        GCModernServicesBridge.allowHistoricalData()
        reload()
    }

    func accountName(_ row: ServicesRow) -> String {
        guard let account = ServicesModel.account(row) else { return "" }
        return GCModernServicesBridge.accountDisplayName(account)
    }

    /// An empty password keeps the saved one.
    func saveGarminLogin(name: String, password: String) {
        let password = password.isEmpty ? GCModernServicesBridge.garminPassword() : password
        GCModernServicesBridge.setGarminLogin(name: name, password: password)
        reload()
    }
}
