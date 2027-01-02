//  MIT License
//
//  Created on 25/12/2026 for ConnectStats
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

/// The Day screen, pushed over the list (a night row) or the calendar (the night of a day).
final class HealthDayViewController: UIViewController {

    private let store: HealthDayStore
    private let openActivity: (String) -> Void

    /// - Parameter openActivity: the Activities tab by default.
    init(date: String, openActivity: @escaping (String) -> Void = { GCAppGlobal.focus(onActivityId: $0) }) {
        self.openActivity = openActivity
        store = HealthDayStore(date: date, organizer: GCAppGlobal.organizer())
        super.init(nibName: nil, bundle: nil)
        title = L10n.string("ui.day.title")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)
        let host = UIHostingController(rootView: HealthDayScreen(store: store, onOpenActivity: openActivity))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
        store.onClose = { [weak self] in
            guard let self, let navigation = self.navigationController,
                  let index = navigation.viewControllers.firstIndex(of: self), index > 0 else { return }
            navigation.popToViewController(navigation.viewControllers[index - 1], animated: false)
        }
        store.start()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let bar = navigationController?.navigationBar {
            Theme.applyNavigationBarAppearance(to: bar)
        }
    }
}
