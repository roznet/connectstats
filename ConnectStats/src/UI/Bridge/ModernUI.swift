//  MIT License
//
//  Created on 30/11/2026 for ConnectStats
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

import UIKit

/// The per-tab "modern UI" switch (`CONFIG_MODERN_UI`, `designs/ui-modernization.md` §6).
///
/// Stored as a bit mask of `Tab`s in the app config. The switch only has an effect in
/// tester builds (Debug, simulator, TestFlight): in an App Store build every tab stays
/// legacy, even if a tester build left the setting on.
@objc(GCModernUI)
final class ModernUI: NSObject {

    @objc(GCModernUITab)
    enum Tab: Int, CaseIterable {
        case list = 1
        case detail = 2
        // Next tabs get the next bits: stats = 4, calendar = 8, settings = 16.

        var mask: Int { rawValue }
    }

    // MARK: - Pure logic (tested)

    static func isEnabled(_ tab: Tab, in mask: Int, testerBuild: Bool) -> Bool {
        testerBuild && (mask & tab.mask) != 0
    }

    static func mask(_ mask: Int, setting tab: Tab, enabled: Bool) -> Int {
        enabled ? (mask | tab.mask) : (mask & ~tab.mask)
    }

    // MARK: - App

    @objc static var storedMask: Int {
        get { GCAppGlobal.configGetInt(CONFIG_MODERN_UI, defaultValue: 0) }
        set { GCAppGlobal.configSet(CONFIG_MODERN_UI, intVal: newValue) }
    }

    @objc(isEnabledForTab:)
    static func isEnabled(for tab: Tab) -> Bool {
        isEnabled(tab, in: storedMask, testerBuild: isTesterBuild)
    }

    /// Records the choice. The caller saves settings; the tab bar swaps the screen.
    @objc(setEnabled:forTab:)
    static func setEnabled(_ enabled: Bool, for tab: Tab) {
        storedMask = mask(storedMask, setting: tab, enabled: enabled)
    }

    /// Debug build, simulator, or TestFlight. Decides whether the switch is shown in
    /// Settings > Advanced and whether it has any effect.
    @objc static let isTesterBuild: Bool = {
        #if targetEnvironment(simulator)
        return true
        #else
        if _isDebugAssertConfiguration() {
            return true
        }
        // TestFlight installs carry a sandbox receipt; App Store installs do not.
        return Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
}
