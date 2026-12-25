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

import Foundation
import Observation
import RZUtils

/// State of the Day screen: one date, its curves when they can be had, and its activities.
@MainActor
@Observable
final class HealthDayStore {

    enum Curves: Equatable {
        case loading
        case loaded
        /// Offline, or the server has a problem: the daily numbers are shown without them
        case unavailable
    }

    private(set) var date: String
    private(set) var model: HealthDayModel?
    private(set) var activities: [ActivityRowModel] = []
    private(set) var curves: Curves = .loading

    /// The profile or the user changed: this day isn't theirs
    @ObservationIgnored var onClose: (() -> Void)?

    @ObservationIgnored private let health: GarminHealth
    @ObservationIgnored private let organizer: GCActivitiesOrganizer
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let login: GarminHealth.Login
    @ObservationIgnored private var detail: GarminHealthDetail?
    @ObservationIgnored private var observer: ModelObserver?
    @ObservationIgnored private var changesTask: Task<Void, Never>?
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(date: String, organizer: GCActivitiesOrganizer, health: GarminHealth? = nil, now: @escaping () -> Date = { Date() }) {
        let health = health ?? GarminHealth.shared
        self.date = date
        self.organizer = organizer
        self.health = health
        self.now = now
        self.login = health.currentLogin
    }

    deinit {
        changesTask?.cancel()
        loadTask?.cancel()
    }

    /// Observe and build. Idempotent.
    func start() {
        guard observer == nil else { return }
        let observer = ModelObserver(organizer: organizer)
        self.observer = observer
        let changes = observer.changes
        changesTask = Task { [weak self] in
            for await change in changes {
                guard let self else { return }
                switch change {
                case .healthChanged: self.load()
                case .activitiesChanged, .activityUpdated, .settingsChanged: self.rebuild()
                default: break
                }
            }
        }
        load()
    }

    // MARK: - Days

    private var calendar: Calendar { GCAppGlobal.calculationCalendar() }

    var hasNext: Bool { date < GarminHealthDate.string(now(), in: calendar.timeZone) }
    /// Back to the first day there is
    var hasPrevious: Bool { health.days.last.map { $0.date < date } ?? false }

    func show(_ days: Int) {
        guard days < 0 ? hasPrevious : hasNext, let other = GarminHealthDate.adding(days, to: date) else { return }
        date = other
        detail = nil
        load()
    }

    // MARK: - Build

    /// What is kept first, then the server unless the day can't change any more.
    private func load() {
        loadTask?.cancel()
        curves = detail == nil ? .loading : curves
        rebuild()
        let date = self.date
        loadTask = Task { [weak self, health] in
            let kept = await health.keptDetail(date)
            guard !Task.isCancelled else { return }
            if let kept {
                self?.publish(kept, for: date)
                // An answer that was on its way during a sync may be older than the day synced
                if kept.day.isComplete, kept.day == health.days.first(where: { $0.date == date }) { return }
            }
            let fetched = await health.fetchDetail(date)
            guard !Task.isCancelled else { return }
            if let fetched {
                self?.publish(fetched, for: date)
            } else if kept == nil {
                self?.failed(date)
            }
        }
    }

    private func publish(_ detail: GarminHealthDetail, for date: String) {
        guard date == self.date else { return }
        self.detail = detail
        curves = .loaded
        rebuild()
    }

    /// Nothing kept, nothing from the server: curves still on screen are of the day before a sync changed it
    private func failed(_ date: String) {
        guard date == self.date else { return }
        curves = .unavailable
        if detail != nil {
            detail = nil
            rebuild()
        }
    }

    private func rebuild() {
        guard login.hasSameData(as: health.currentLogin) else {
            detail = nil
            model = nil
            activities = []
            onClose?()
            return
        }
        let calendar = self.calendar
        let system = GCUnit.getGlobalSystem()
        let builder = HealthDayBuilder(locale: .autoupdatingCurrent, calendar: calendar, now: now(), fahrenheit: system == .imperial)
        var ofDay: [GCActivity] = []
        if let interval = builder.interval(of: date, detail: detail) {
            ofDay = organizer.activities.filter { $0.activityType != GC_TYPE_DAY && interval.containsHalfOpen($0.date) }
                .sorted { $0.date < $1.date }
        }
        let inputs = ActivityRowInput.inputs(for: ofDay)
        activities = ActivityRowBuilder(system: system, locale: .autoupdatingCurrent, calendar: calendar, now: now())
            .rows(for: inputs)
        let marks = zip(inputs, activities).map { input, row in
            HealthDayActivity(id: row.id, name: row.title, sport: row.sport, start: input.date.timeIntervalSince1970,
                              duration: input.duration?.convert(to: GCUnit.second()).value ?? 0)
        }
        model = builder.model(date: date, days: health.days, detail: detail, activities: marks)
    }
}
