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
    // Debug (debug mode on)
    case log, debugActions, language
    // Accounts
    case services, profiles, health
    // Preferences
    case units, firstDayOfWeek, filter, stride, nightRows
    // Help
    case help, blog, bugReport, licences
    // Advanced
    case modernUI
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

    /// Taps on the version row that turn debug mode on or off: the only way, in every build.
    static let debugTaps = 5

    /// - Parameters:
    ///   - fullVersion: `GCAppGlobal.connectStatsVersion()`; the reduced set otherwise.
    ///   - debugMode: shows the debug section.
    ///   - healthData: there are nights to show in the list, or to hide.
    static func sections(fullVersion: Bool, debugMode: Bool, healthData: Bool = false) -> [SettingsSection] {
        var rv: [SettingsSection] = []
        if debugMode {
            rv.append(SettingsSection(kind: .debug, rows: [.log, .debugActions, .language]))
        }
        rv.append(SettingsSection(kind: .accounts, rows: fullVersion
                                  ? [.services, .profiles, .health]
                                  : [.services, .profiles]))
        var preferences: [SettingsRow] = fullVersion
            ? [.units, .firstDayOfWeek, .filter, .stride]
            : [.units, .firstDayOfWeek, .stride]
        if healthData {
            preferences.append(.nightRows)
        }
        rv.append(SettingsSection(kind: .preferences, rows: preferences))
        rv.append(SettingsSection(kind: .other, rows: [.help, .blog, .bugReport, .licences]))
        if fullVersion {
            // The way back to the legacy UI, for everyone, until it is deleted (#197).
            rv.append(SettingsSection(kind: .advanced, rows: [.modernUI]))
        }
        return rv
    }

    /// The bridge setting behind a toggle row, nil for other rows.
    static func toggle(_ row: SettingsRow) -> gcModernSettingsToggle? {
        switch row {
        case .modernUI: return .modernUI
        case .nightRows: return .nightRows
        default: return nil
        }
    }

    /// The bridge setting behind a choice row, nil for other rows.
    static func choice(_ row: SettingsRow) -> gcModernSettingsChoice? {
        switch row {
        case .units: return .units
        case .firstDayOfWeek: return .firstDay
        case .stride: return .stride
        case .language: return .language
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
