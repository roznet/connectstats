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

/// The "modern UI" switch for the whole app (`designs/ui-modernization.md` §6): every
/// screen that has a modern version uses it.
///
/// The modern UI is the default for everyone. Settings > Advanced has a switch back to the
/// legacy UI for this first release; the switch and the legacy code go in a later one.
/// Stored as an opt-out (`CONFIG_LEGACY_UI`, absent means modern) rather than in the old
/// `CONFIG_MODERN_UI`, where testers who had turned the beta off stored 0.
@objc(GCModernUI)
final class ModernUI: NSObject {

    // MARK: - Pure logic (tested)

    /// `legacyStored` is `CONFIG_LEGACY_UI`: 0 (or absent) is modern.
    static func isEnabled(legacyStored: Int) -> Bool {
        legacyStored == 0
    }

    // MARK: - App

    /// Recorded in the app config. Whoever sets it saves settings; the tab bar and the
    /// iPad split view swap the screens.
    @objc static var isEnabled: Bool {
        get { isEnabled(legacyStored: GCAppGlobal.configGetInt(CONFIG_LEGACY_UI, defaultValue: 0)) }
        set { GCAppGlobal.configSet(CONFIG_LEGACY_UI, intVal: newValue ? 0 : 1) }
    }

    /// Debug build, simulator, or TestFlight. Shows the debug mode switch in Settings >
    /// Advanced (App Store users turn debug mode on with the version taps).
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
