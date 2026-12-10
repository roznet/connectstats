//  MIT License
//
//  Created on 10/12/2026 for ConnectStats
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

/// A modern screen the iPad split view opens from the list's bar buttons.
@objc(GCSplitScreen)
enum SplitScreen: Int {
    case calendar, stats, settings
}

/// The two columns of `GCSplitViewController`: list (primary) and detail (secondary).
@objc(GCSplitColumn)
enum SplitColumn: Int {
    case primary, secondary
}

/// Where the modern calendar, stats and settings show on iPad, in the two-column split
/// (`designs/ui-modern-foundation.md`, "iPad").
@objc(GCSplitPlacement)
final class SplitPlacement: NSObject {

    /// Calendar and settings are phone-width screens (a month grid and a form): they go in
    /// the list column, so an activity tapped in the calendar opens beside it in the detail.
    /// The stats dashboard and its legacy drill-downs need the width: the detail column.
    /// Collapsed (slide over, narrow split screen) only the list column is on screen, so
    /// everything goes there.
    @objc static func column(for screen: SplitScreen, collapsed: Bool) -> SplitColumn {
        if collapsed {
            return .primary
        }
        switch screen {
        case .calendar, .settings: return .primary
        case .stats: return .secondary
        }
    }

    /// Show `controller` in `nav`: pop back to it if it is already there, else push it.
    /// If it sits in another navigation stack (the stats move column when the split
    /// collapses or expands), that stack is cut back to below it first: a view controller
    /// can only have one parent. A root is never moved.
    @objc static func show(_ controller: UIViewController, in nav: UINavigationController, animated: Bool) {
        if nav.viewControllers.contains(controller) {
            nav.popToViewController(controller, animated: animated)
            return
        }
        if let other = controller.navigationController, other !== nav,
           let index = other.viewControllers.firstIndex(of: controller) {
            guard index > 0 else { return }
            other.setViewControllers(Array(other.viewControllers.prefix(index)), animated: false)
        }
        nav.pushViewController(controller, animated: animated)
    }
}
