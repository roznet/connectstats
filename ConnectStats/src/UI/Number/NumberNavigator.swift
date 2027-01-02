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
import SwiftUI
import RZUtils

/// Pushes the screens a number leads to, over the screen it was tapped on: back always returns
/// there, with the activity and the scroll position it had. Shared by every screen with numbers.
@MainActor
final class NumberNavigator {

    /// The screen with the numbers.
    weak var host: UIViewController?
    private let organizer: GCActivitiesOrganizer

    init(organizer: GCActivitiesOrganizer) {
        self.organizer = organizer
    }

    func actions(_ store: NumberCardStore) -> NumberCardActions {
        // Strong on purpose: the screen's actions are what keeps the navigator
        NumberCardActions(
            openWay: { way, ref in self.open(way, of: ref, laps: { [weak store] in store?.laps(ref) }) },
            openActivity: { self.openActivity($0) },
            openPeriod: { self.openPeriod($0, fieldKey: $1) })
    }

    private func open(_ way: NumberWay, of ref: NumberRef, laps: @escaping () -> NumberLapsModel?) {
        switch way {
        case .graph(let fieldKey):
            guard let activity = activity(ref) else { return }
            var config = TrackGraphConfig()
            config.fieldKey = fieldKey
            if case .lap(_, let index) = ref.place {
                config.lapIndex = index
            }
            pushGraph(activity: activity, config: config)
        case .laps:
            guard let activity = activity(ref) else { return }
            let graphKey = ref.field.flatMap { NumberCardSource.graphField(for: $0, in: activity)?.key }
            let screen = NumberLapsScreen(load: laps, sport: Theme.Sport(typeKey: activity.activityTypeDetail.key,
                                                                         primaryTypeKey: activity.activityType)) { index in
                var config = TrackGraphConfig()
                config.fieldKey = graphKey
                config.lapIndex = index
                self.pushGraph(activity: activity, config: config)
            }
            push(UIHostingController(rootView: screen))
        case .activities:
            guard let period = ref.period else { return }
            openPeriod(period, fieldKey: ref.fieldKey)
        case .overTime:
            guard let field = ref.field else { return }
            if let period = ref.period {
                openStats(field, controls: period.slicing.controls)
            } else {
                push(ModernOneFieldViewController(store: OneFieldStore(field: field, organizer: organizer)))
            }
        }
    }

    /// Another activity over this one, and not in its place: back is where the number was tapped.
    func openActivity(_ id: String) {
        guard organizer.activity(forId: id) != nil else { return }
        push(ModernActivityDetailViewController(activityId: id))
    }

    /// A week, a month or a year and its activities.
    /// - Parameter fieldKey: the field shown for each of them.
    func openPeriod(_ period: StatsPeriod, fieldKey: String?) {
        push(StatsPeriodViewController(period: period, fieldKey: fieldKey, organizer: organizer))
    }

    /// A field over time, cut as `controls`.
    func openStats(_ field: GCField, controls: StatsControls) {
        push(ModernOneFieldViewController(store: OneFieldStore(field: field, controls: controls, organizer: organizer)))
    }

    /// A day of Garmin health. Its activities open over it too.
    func openDay(_ date: String) {
        push(HealthDayViewController(date: date) { [weak self] in self?.openActivity($0) })
    }

    /// The track graph, lap and set screens, whose numbers have a card too.
    func pushGraph(activity: GCActivity, config: TrackGraphConfig) {
        let graph = TrackGraphStore(activity: activity, compare: organizer.validCompareActivity(for: activity), config: config)
        let numbers = NumberCardStore(organizer: organizer, health: nil)
        let navigator = NumberNavigator(organizer: organizer)
        let screen = UIHostingController(rootView: TrackGraphScreen(store: graph, numbers: numbers,
                                                                    numberActions: navigator.actions(numbers)))
        navigator.host = screen
        push(screen)
    }

    private func activity(_ ref: NumberRef) -> GCActivity? {
        ref.activityId.flatMap { organizer.activity(forId: $0) }
    }

    private func push(_ controller: UIViewController) {
        host?.navigationController?.pushViewController(controller, animated: true)
    }
}
