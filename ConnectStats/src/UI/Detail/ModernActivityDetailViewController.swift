//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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
import SwiftUI
import Photos
import PhotosUI
import RZUtils

/// The modern activity detail tab (`designs/ui-modernization.md` §5.2): hosts
/// `ActivityDetailScreen` for the organizer's current activity.
///
/// Pushed screens: the full map (`ActivityFullMapView`), and the track graph, lap and swim
/// lap screens, which are one screen (`TrackGraphScreen`).
@objc(GCModernActivityDetailViewController)
final class ModernActivityDetailViewController: UIViewController {

    private let store: ActivityDetailStore
    private var userActivityId: String?

    @objc convenience init() {
        self.init(store: ActivityDetailStore(organizer: GCAppGlobal.organizer(), web: GCAppGlobal.web(),
                                             weatherFallback: UITestFixture.isActive ? nil : WeatherFallback.shared,
                                             photoSource: UITestFixture.isActive ? UITestPhotos.source : ActivityPhotoLibrary.shared))
    }

    init(store: ActivityDetailStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        self.title = L10n.string("Details")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)

        var actions = ActivityDetailActions()
        actions.openMap = { [weak self] in self?.openMap() }
        actions.openTrackGraph = { [weak self] key in self?.openTrackGraph(fieldKey: key) }
        actions.openLap = { [weak self] index in self?.openLap(index) }
        actions.openSet = { [weak self] index in self?.openSet(index) }
        actions.showText = { [weak self] title, text in self?.showText(title: title, text: text) }
        actions.selectMorePhotos = { [weak self] in
            guard let self else { return }
            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: self) { [weak self] _ in
                Task { @MainActor [weak self] in self?.store.loadPhotos() }
            }
        }
        actions.openSystemSettings = {
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        }

        let host = UIHostingController(rootView: ActivityDetailScreen(store: store, actions: actions))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)

        store.start()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let nav = navigationController {
            Theme.applyNavigationBarAppearance(to: nav.navigationBar)
            nav.setNavigationBarHidden(false, animated: animated)
        }
        store.showCurrentActivity()
        updateUserActivity()
    }

    // MARK: - Entry points (GCTabBarController)

    /// The organizer's current activity changed (`focusOnActivityId`, ...).
    @objc func showCurrentActivity() {
        loadViewIfNeeded()
        store.showCurrentActivity()
        updateUserActivity()
    }

    /// Spotlight / Handoff, as the legacy detail.
    private func updateUserActivity() {
        guard let activity = store.activity else { return }
        if userActivityId != activity.activityId {
            userActivityId = activity.activityId
            userActivity = activity.spotLightUserActivity()
            userActivity?.becomeCurrent()
        }
    }

    // MARK: - Pushed screens

    private func openMap() {
        guard let activity = store.activity else { return }
        var wind: (degrees: Double, text: String, credit: WeatherCredit?)?
        if activity.hasWeather(), let weather = activity.weather, let direction = weather.windDirection,
           let text = store.model?.weather?.wind {
            wind = (direction.doubleValue, text, store.model?.weather?.credit)
        }
        let screen = ActivityFullMapView(activity: activity, compare: store.compareActivity(), wind: wind, store: store)
        let host = UIHostingController(rootView: screen)
        host.navigationItem.title = L10n.string("ui.detail.map")
        navigationController?.pushViewController(host, animated: true)
    }

    private func openTrackGraph(fieldKey: String) {
        guard let activity = store.activity else { return }
        var config = TrackGraphConfig()
        config.fieldKey = fieldKey
        push(TrackGraphStore(activity: activity, compare: store.compareActivity(), config: config))
    }

    /// The lap screen, also for swims (`garminSwimAlgorithm`): the track graph with the
    /// lap highlighted and its values (`ui-modernization.md` §5.2).
    private func openLap(_ index: Int) {
        guard let activity = store.activity, index >= 0, index < Int(activity.lapCount()) else { return }
        var config = TrackGraphConfig()
        config.fieldKey = store.chart?.fieldKey
        config.lapIndex = index
        push(TrackGraphStore(activity: activity, compare: store.compareActivity(), config: config))
    }

    /// The set screen of a strength activity: heart rate with the set highlighted.
    private func openSet(_ index: Int) {
        guard let activity = store.activity else { return }
        var config = TrackGraphConfig()
        config.fieldKey = GCField(for: .weightedMeanHeartRate, andActivityType: activity.activityType)?.key
        config.setIndex = index
        push(TrackGraphStore(activity: activity, compare: store.compareActivity(), config: config))
    }

    private func push(_ graph: TrackGraphStore) {
        let host = UIHostingController(rootView: TrackGraphScreen(store: graph))
        navigationController?.pushViewController(host, animated: true)
    }

    private func showText(title: String, text: String) {
        let alert = UIAlertController(title: title, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: L10n.string("OK"), style: .default))
        present(alert, animated: true)
    }
}
