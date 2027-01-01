//  MIT License
//
//  Created on 01/01/2027 for ConnectStats
//
//  Copyright (c) 2027 Brice Rosenzweig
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

/// The Activities tab on iPad: the list beside the activity, or one over the other in a narrow
/// window (`designs/ui-modern-foundation.md`, "iPad").
///
/// The system adds its own button to hide and show the list: don't add `displayModeButtonItem`,
/// it came out as a second one that does nothing (#229).
@objc(GCActivitiesSplitController)
final class ActivitiesSplitController: UISplitViewController, UISplitViewControllerDelegate, UINavigationControllerDelegate {

    private let listNavigation: UINavigationController
    private let detailNavigation: UINavigationController

    /// The user opened an activity and didn't go back to the list: what a window made narrow
    /// should show.
    private(set) var isActivityOpen = false
    /// Between narrow and wide: the activity leaves the list's stack, which isn't the user going back.
    private var isExpanding = false
    private var isListBeside: Bool?

    @objc(initWithList:detail:)
    init(list: UIViewController, detail: UIViewController) {
        listNavigation = UINavigationController(rootViewController: list)
        detailNavigation = UINavigationController(rootViewController: detail)
        super.init(style: .doubleColumn)
        delegate = self
        listNavigation.delegate = self
        setViewController(listNavigation, for: .primary)
        setViewController(detailNavigation, for: .secondary)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // MARK: - Showing a column

    /// The activity, back from the screens pushed over it. In a narrow window, over the list.
    @objc func showActivity() {
        isActivityOpen = true
        detailNavigation.popToRootViewController(animated: true)
        show(.secondary)
        if !isCollapsed, displayMode == .oneOverSecondary {
            // The list floats over the activity just chosen in it
            hide(.primary)
        }
    }

    @objc func showList() {
        isActivityOpen = false
        listNavigation.popToRootViewController(animated: true)
        if !isCollapsed {
            // Hidden by the user, or by a narrow window
            show(.primary)
        }
    }

    /// Where requests present (Strava's sign in) or push.
    @objc var currentNavigationController: UINavigationController {
        isCollapsed ? listNavigation : detailNavigation
    }

    // MARK: - Width

    /// From here the activity keeps the width of a large phone beside the list: every full screen
    /// iPad but the mini in portrait. Narrower, the list floats over it.
    /// Equal to `ReadableWidth.maximum` by chance: change one without the other.
    static let minimumWidthBeside: CGFloat = 800

    static func showsListBeside(width: CGFloat) -> Bool {
        width >= minimumWidthBeside
    }

    /// Below the limit the list floats, out of the way of an activity already open. Not left to the
    /// system (`.automatic`): on a mini in portrait it puts both side by side, too narrow for the cards.
    static func displayMode(beside: Bool, isActivityOpen: Bool) -> UISplitViewController.DisplayMode {
        if beside { return .oneBesideSecondary }
        return isActivityOpen ? .secondaryOnly : .oneOverSecondary
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let width = view.bounds.width
        guard width > 0 else { return }
        let beside = Self.showsListBeside(width: width)
        // Only when it changes: a list the user has hidden stays hidden
        if beside != isListBeside {
            isListBeside = beside
            preferredSplitBehavior = beside ? .tile : .overlay
            preferredDisplayMode = Self.displayMode(beside: beside, isActivityOpen: isActivityOpen)
        }
    }

    // MARK: - Narrow window

    /// An activity opened, or a screen pushed over it, stays in view when the window gets narrow.
    static func topColumn(isActivityOpen: Bool, pushedScreens: Int) -> UISplitViewController.Column {
        isActivityOpen || pushedScreens > 0 ? .secondary : .primary
    }

    func splitViewController(_ svc: UISplitViewController,
                             topColumnForCollapsingToProposedTopColumn proposedTopColumn: UISplitViewController.Column)
        -> UISplitViewController.Column {
        Self.topColumn(isActivityOpen: isActivityOpen, pushedScreens: detailNavigation.viewControllers.count - 1)
    }

    func splitViewController(_ svc: UISplitViewController,
                             displayModeForExpandingToProposedDisplayMode proposedDisplayMode: UISplitViewController.DisplayMode)
        -> UISplitViewController.DisplayMode {
        isExpanding = true
        return proposedDisplayMode
    }

    func splitViewControllerDidExpand(_ svc: UISplitViewController) {
        isExpanding = false
    }

    /// A widening interrupted half way never says it expanded.
    func splitViewControllerDidCollapse(_ svc: UISplitViewController) {
        isExpanding = false
    }

    /// Back from the activity in a narrow window, to the list or to a day pushed over it.
    func navigationController(_ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool) {
        if isCollapsed, !isExpanding, navigationController === listNavigation,
           !listNavigation.viewControllers.contains(detailNavigation) {
            isActivityOpen = false
        }
    }
}
