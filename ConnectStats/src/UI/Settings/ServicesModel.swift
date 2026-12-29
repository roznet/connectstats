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

/// One row of the modern services screen.
enum ServicesRow: Hashable {
    case garminDownload, connectStatsConfig, debugKey, garminLogin
    case notifications, connectStatsAccount, claudeLogoutPending, historyPermission, garminHealth, connectClaude, garminHelp
    case deleteAccount, accountDeleted
    case stravaDownload, stravaAccount
    case healthKitEnable, healthKitDaily, healthKitWorkout, healthKitSource, healthKitUnsupported
    case photos
    case downloadDetails
}

/// One section of the services screen.
struct ServicesSection: Identifiable, Hashable {
    enum Kind: Hashable { case garmin, strava, healthKit, photos, options }
    let kind: Kind
    let rows: [ServicesRow]
    var id: Kind { kind }
}

/// What decides which rows show, read from `GCModernServicesBridge`.
struct ServicesFlags: Hashable {
    var debugMode = false
    var hasDebugKeys = false
    var garminCredentials = false
    var connectStatsAccount = false
    var historyPermission = false
    /// The server offers Garmin health to the user
    var garminHealth = false
    /// Claude can be connected, or has connections to look at
    var connectClaude = false
    /// The server hasn't confirmed a logout: Claude may still have access
    var claudeLogoutPending = false
    /// The server lets the user delete their account
    var deleteAccount = false
    /// The account is being deleted, and the user hasn't put the message away
    var accountDeleted = false
    var healthKit = false
    var healthKitSupported = false
    var photos = false
}

/// The rows of the services screen, all expanded. Garmin has no source to choose (only
/// ConnectStats works) and duplicates are always checked, so neither has a row.
enum ServicesModel {

    static func sections(_ flags: ServicesFlags) -> [ServicesSection] {
        var garmin: [ServicesRow] = [.garminDownload]
        if flags.debugMode {
            garmin.append(.connectStatsConfig)
            if flags.hasDebugKeys {
                garmin.append(.debugKey)
            }
        }
        if flags.garminCredentials {
            garmin.append(.garminLogin)
        }
        if flags.connectStatsAccount {
            garmin.append(contentsOf: [.notifications, .connectStatsAccount])
            if flags.historyPermission {
                garmin.append(.historyPermission)
            }
            if flags.garminHealth {
                garmin.append(.garminHealth)
            }
            if flags.connectClaude {
                garmin.append(.connectClaude)
            }
        }
        // Also when signed out, or with Garmin turned off since
        if flags.claudeLogoutPending {
            garmin.append(.claudeLogoutPending)
        }
        // In place of the account, so before anything else to sign in with
        if flags.accountDeleted {
            garmin.append(.accountDeleted)
        }
        garmin.append(.garminHelp)
        // Last: far from the row that logs out, which deletes nothing
        if flags.connectStatsAccount && flags.deleteAccount {
            garmin.append(.deleteAccount)
        }

        var sections = [ServicesSection(kind: .garmin, rows: garmin),
                        ServicesSection(kind: .strava, rows: [.stravaDownload, .stravaAccount])]
        if flags.healthKit {
            let rows: [ServicesRow] = flags.healthKitSupported
                ? [.healthKitEnable, .healthKitDaily, .healthKitWorkout, .healthKitSource]
                : [.healthKitUnsupported]
            sections.append(ServicesSection(kind: .healthKit, rows: rows))
        }
        if flags.photos {
            sections.append(ServicesSection(kind: .photos, rows: [.photos]))
        }
        sections.append(ServicesSection(kind: .options, rows: [.downloadDetails]))
        return sections
    }

    static func toggle(_ row: ServicesRow) -> gcModernServicesToggle? {
        switch row {
        case .garminDownload: return .garminDownload
        case .stravaDownload: return .stravaDownload
        case .healthKitEnable: return .healthKitEnable
        case .healthKitDaily: return .healthKitDaily
        case .healthKitWorkout: return .healthKitWorkout
        case .downloadDetails: return .downloadDetails
        default: return nil
        }
    }

    static func choice(_ row: ServicesRow) -> gcModernServicesChoice? {
        switch row {
        case .notifications: return .notifications
        case .connectStatsConfig: return .connectStatsConfig
        case .debugKey: return .debugKey
        default: return nil
        }
    }

    static func account(_ row: ServicesRow) -> gcModernServicesAccount? {
        switch row {
        case .connectStatsAccount: return .connectStats
        case .stravaAccount: return .strava
        default: return nil
        }
    }

    static func titleKey(_ kind: ServicesSection.Kind) -> String {
        switch kind {
        case .garmin: return "ui.services.garmin"
        case .strava: return "ui.services.strava"
        case .healthKit: return "ui.services.healthkit"
        case .photos: return "ui.services.photos"
        case .options: return "ui.services.options"
        }
    }

    /// The label of a toggle, choice or link row; accounts and the login form have none.
    static func titleKey(_ row: ServicesRow) -> String? {
        switch row {
        case .garminDownload, .stravaDownload: return "ui.services.download"
        case .connectStatsConfig: return "ui.services.config"
        case .debugKey: return "ui.services.debugKey"
        case .notifications: return "ui.services.notifications"
        case .historyPermission: return "ui.services.history.title"
        case .garminHealth: return "ui.healthswitch.title"
        case .connectClaude: return "ui.claude.title"
        case .claudeLogoutPending: return "ui.claude.logout.title"
        case .garminHelp: return "ui.services.help"
        case .deleteAccount: return "ui.deleteaccount.title"
        case .accountDeleted: return "ui.deleteaccount.done.title"
        case .healthKitEnable: return "ui.services.healthkit.enable"
        case .healthKitDaily: return "ui.services.healthkit.daily"
        case .healthKitWorkout: return "ui.services.healthkit.workout"
        case .healthKitSource: return "ui.services.source"
        case .healthKitUnsupported: return "ui.services.healthkit.unsupported"
        case .photos: return "ui.services.photos.enable"
        case .downloadDetails: return "ui.services.downloadDetails"
        case .garminLogin, .connectStatsAccount, .stravaAccount: return nil
        }
    }
}
