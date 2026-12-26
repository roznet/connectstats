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

/// The rows of the modern settings screen (`designs/ui-modernization.md` §5.5). Declarative:
/// the full (ConnectStats) and reduced sets are two lists, not an index remap.
enum SettingsRow: String, Hashable, Sendable {
    // Accounts
    case services, profiles, health, blog
    // Preferences
    case refreshOnStartup, units, firstDayOfWeek, period, toDateLastActivity, filter, laps, stride, nightRows
    // Other
    case help, bugReport, includeData, licences
    // Advanced
    case language, inlineGraphs, lapOverlay, fastMap, continueOnError, derived, modernUI, debugMode
    // Debug (debug mode on)
    case log, debugActions
}

struct SettingsSection: Hashable, Identifiable, Sendable {
    enum Kind: String, Sendable {
        case debug, accounts, preferences, other, advanced
    }
    var id: Kind { kind }
    let kind: Kind
    let rows: [SettingsRow]
}

enum SettingsModel {

    /// Taps on the version row that turn debug mode on (the list search token is gone).
    static let debugTaps = 5

    /// - Parameters:
    ///   - fullVersion: `GCAppGlobal.connectStatsVersion()`; the reduced set otherwise.
    ///   - testerBuild: shows the debug mode switch.
    ///   - debugMode: shows the debug section and keeps the switch to turn it off.
    ///   - healthData: there are nights to show in the list, or to hide.
    ///
    /// Not carried over from the legacy screen (presentation of legacy screens only, or
    /// no effect in the modern UI): skin, font style, extended display, show download
    /// icon, map provider, map gradient in tables. They stay in the legacy settings.
    static func sections(fullVersion: Bool, testerBuild: Bool, debugMode: Bool, healthData: Bool = false) -> [SettingsSection] {
        var rv: [SettingsSection] = []
        if debugMode {
            rv.append(SettingsSection(kind: .debug, rows: [.log, .debugActions]))
        }
        rv.append(SettingsSection(kind: .accounts, rows: fullVersion
                                  ? [.services, .profiles, .blog, .health]
                                  : [.services, .profiles, .blog]))
        var preferences: [SettingsRow] = fullVersion
            ? [.refreshOnStartup, .units, .firstDayOfWeek, .period, .toDateLastActivity, .filter, .laps, .stride]
            : [.refreshOnStartup, .units, .firstDayOfWeek, .stride]
        if healthData {
            preferences.append(.nightRows)
        }
        rv.append(SettingsSection(kind: .preferences, rows: preferences))
        rv.append(SettingsSection(kind: .other, rows: [.help, .bugReport, .includeData, .licences]))
        if fullVersion {
            var advanced: [SettingsRow] = [.language, .inlineGraphs, .lapOverlay, .fastMap, .continueOnError, .derived]
            // The way back to the legacy UI, for everyone, in this first release.
            advanced.append(.modernUI)
            if testerBuild || debugMode {
                advanced.append(.debugMode)
            }
            rv.append(SettingsSection(kind: .advanced, rows: advanced))
        }
        return rv
    }

    /// The bridge setting behind a toggle row, nil for other rows.
    static func toggle(_ row: SettingsRow) -> gcModernSettingsToggle? {
        switch row {
        case .refreshOnStartup: return .refreshOnStartup
        case .toDateLastActivity: return .toDateLastActivity
        case .includeData: return .includeData
        case .inlineGraphs: return .inlineGraphs
        case .lapOverlay: return .lapOverlay
        case .fastMap: return .fastMap
        case .continueOnError: return .continueOnError
        case .derived: return .derived
        case .modernUI: return .modernUI
        case .debugMode: return .debugMode
        case .nightRows: return .nightRows
        default: return nil
        }
    }

    /// The bridge setting behind a choice row, nil for other rows.
    static func choice(_ row: SettingsRow) -> gcModernSettingsChoice? {
        switch row {
        case .units: return .units
        case .firstDayOfWeek: return .firstDay
        case .period: return .period
        case .stride: return .stride
        case .language: return .language
        case .laps: return .laps
        default: return nil
        }
    }

    /// Localized title key of a row or section.
    static func titleKey(_ row: SettingsRow) -> String { "ui.settings.row.\(row.rawValue)" }
    static func titleKey(_ section: SettingsSection.Kind) -> String { "ui.settings.section.\(section.rawValue)" }
}

/// Counts taps on the version row; the `SettingsModel.debugTaps`th one toggles debug mode.
struct DebugTapCounter {
    private(set) var count = 0

    /// True when this tap completes the sequence (the count starts again).
    mutating func tap() -> Bool {
        count += 1
        if count >= SettingsModel.debugTaps {
            count = 0
            return true
        }
        return false
    }
}
