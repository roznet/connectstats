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

import SwiftUI
import UIKit
import RZUtils

/// Root of the calendar tab when the modern UI is on (`GCTabBarController`); on iPad, pushed
/// in the list column (`GCSplitViewController`).
/// Hosts `CalendarScreen`; a tap on an activity goes through `GCAppGlobal` like the list.
@objc(GCModernCalendarViewController)
final class ModernCalendarViewController: UIViewController {

    private let store: CalendarStore

    @objc convenience init() {
        self.init(store: CalendarStore(organizer: GCAppGlobal.organizer(), health: {
            // iPhone only for now
            UIDevice.current.userInterfaceIdiom == .phone ? GarminHealth.shared.days : []
        }))
    }

    init(store: CalendarStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        self.title = L10n.string("Calendar")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)

        var actions = CalendarActions()
        actions.openActivity = { id in GCAppGlobal.focus(onActivityId: id) }
        actions.openDay = { [weak self] date in
            self?.navigationController?.pushViewController(HealthDayViewController(date: date), animated: true)
        }
        actions.filterList = { [weak self] kind, date in self?.filterList(kind, date: date) }

        let host = UIHostingController(rootView: CalendarScreen(store: store, actions: actions))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)

        navigationItem.rightBarButtonItem = UIBarButtonItem(title: L10n.string("ui.calendar.today"), style: .plain,
                                                            target: self, action: #selector(showToday))
        store.start()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            Theme.applyNavigationBarAppearance(to: nav.navigationBar)
            nav.setNavigationBarHidden(false, animated: animated)
        }
    }

    /// Selecting the tab jumps to the current activity's day, as the legacy calendar did.
    @objc func showCurrentActivity() {
        if let date = GCAppGlobal.organizer().currentActivity()?.date {
            store.select(day: date)
        }
    }

    @objc private func showToday() {
        store.select(day: Date())
    }

    private func filterList(_ kind: CalendarStatsRow.Kind, date: Date) {
        let unit: NSCalendar.Unit = kind == .month ? .month : .weekOfYear
        GCAppGlobal.focusOnList(withFilter: GCModernStatsBridge.listFilter(calendarUnit: unit, date: date,
                                                                            activityType: store.typeKey))
    }
}
