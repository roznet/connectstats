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

import Foundation
import Observation
import RZUtils

/// The number card of one screen: which number is open, and its card. One per screen that has
/// numbers to tap, shown by `numberCard(_:actions:)`.
///
/// The number itself is read on main, like the screen that shows it; the history on
/// `GCAppGlobal.worker()`, and added when it arrives.
@MainActor
@Observable
final class NumberCardStore {

    /// `nil` when no card is open.
    private(set) var model: NumberCardModel?

    var ref: NumberRef? { model?.ref }

    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    @ObservationIgnored private let health: GCHealthOrganizer?
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    /// Number of the last history queued: only that one is published.
    @ObservationIgnored private(set) var generation = 0
    /// Kept while the same number is read again, so that the card doesn't blink.
    @ObservationIgnored private var history: (ref: NumberRef, input: NumberHistoryInput)?

    /// The period whose activities the screen already lists: its numbers don't offer them again.
    @ObservationIgnored private let listedPeriod: StatsPeriod?

    init(organizer: GCActivitiesOrganizer, health: GCHealthOrganizer?, listedPeriod: StatsPeriod? = nil) {
        self.organizer = organizer
        self.health = health
        self.listedPeriod = listedPeriod
    }

    deinit {
        changesTask?.cancel()
    }

    func open(_ ref: NumberRef) {
        observe()
        build(ref)
    }

    func close() {
        generation += 1
        model = nil
        history = nil
    }

    /// The screen shows something else (another activity, the next lap): the card follows with the
    /// same field, and closes when it isn't there.
    func move(to place: NumberRef.Place) {
        guard let ref, ref.place != place else { return }
        if case .measure = ref.place {
            close()
        } else {
            build(ref.at(place))
        }
    }

    /// Read the open number again: its activity, its track or the units changed.
    func rebuild() {
        guard let ref else { return }
        build(ref)
    }

    /// One field for every lap of the number's activity.
    func laps(_ ref: NumberRef) -> NumberLapsModel? {
        NumberCardSource.laps(ref, organizer: organizer).map { NumberCardStore.builder().laps($0) }
    }

    private func observe() {
        guard observer == nil else { return }
        let observer = ModelObserver(organizer: organizer, web: nil)
        self.observer = observer
        let changes = observer.changes
        changesTask = Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                switch change {
                case .activitiesChanged, .settingsChanged:
                    self.rebuild()
                case .activityUpdated(let id) where id == self.ref?.activityId:
                    self.rebuild()
                default:
                    break
                }
            }
        }
    }

    private func build(_ ref: NumberRef) {
        guard var input = NumberCardSource.input(ref, organizer: organizer, health: health),
              let request = NumberCardSource.HistoryRequest(ref, unit: input.value.unit, organizer: organizer, health: health) else {
            close()
            return
        }
        if let listedPeriod, ref.period == listedPeriod {
            input.periodActivities = 0
        }
        generation += 1
        let gen = generation
        let known = history.flatMap { $0.ref == ref ? $0.input : nil }
        model = NumberCardStore.builder().model(input, history: known)
        GCAppGlobal.worker().async { [weak self, input] in
            let history = NumberCardSource.history(request)
            Task { @MainActor [weak self] in
                self?.publish(history, for: input, generation: gen)
            }
        }
    }

    /// Not private for tests, which replay a build that finishes late.
    func publish(_ history: NumberHistoryInput, for input: NumberCardInput, generation gen: Int) {
        guard gen == generation else { return }
        self.history = (input.ref, history)
        model = NumberCardStore.builder().model(input, history: history)
    }

    private static func builder() -> NumberCardBuilder {
        NumberCardBuilder(system: GCUnit.getGlobalSystem(), locale: .autoupdatingCurrent,
                          calendar: GCAppGlobal.calculationCalendar())
    }
}
