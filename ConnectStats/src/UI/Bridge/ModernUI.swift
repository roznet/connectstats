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

/// The "modern UI" switch for the whole app (`CONFIG_MODERN_UI`,
/// `designs/ui-modernization.md` §6): every screen that has a modern version uses it.
///
/// Only has an effect in tester builds (Debug, simulator, TestFlight): an App Store build
/// stays legacy, even if a tester build left the setting on.
@objc(GCModernUI)
final class ModernUI: NSObject {

    // MARK: - Pure logic (tested)

    /// `stored` used to be a bit mask of tabs (1 = list, 2 = detail): any of them is on.
    static func isEnabled(stored: Int, testerBuild: Bool) -> Bool {
        testerBuild && stored != 0
    }

    // MARK: - App

    /// Recorded in the app config. Whoever sets it saves settings; the tab bar swaps the screens.
    @objc static var isEnabled: Bool {
        get { isEnabled(stored: GCAppGlobal.configGetInt(CONFIG_MODERN_UI, defaultValue: 0), testerBuild: isTesterBuild) }
        set { GCAppGlobal.configSet(CONFIG_MODERN_UI, intVal: newValue ? 1 : 0) }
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
