//  MIT License
//
//  Created on 22/12/2026 for ConnectStats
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

/// State of the *Garmin health* screen: the user's switch, which is their consent
/// (`designs/service-integrations.md`, "Garmin health").
@MainActor
@Observable
final class HealthSwitchStore {

    enum Message: Equatable {
        case unavailable, notAllowed, deleted

        var key: String {
            switch self {
            case .unavailable: return "ui.healthswitch.error.unavailable"
            case .notAllowed: return "ui.healthswitch.error.notallowed"
            case .deleted: return "ui.healthswitch.deleted"
            }
        }

        var icon: String { self == .deleted ? "checkmark.circle" : "exclamationmark.triangle" }
    }

    private(set) var state: GarminHealthState?
    /// On, but the last month won't come: historical data isn't allowed at Garmin
    private(set) var historyMissing = false
    private(set) var busy = false
    private(set) var message: Message?
    /// The switch was refused to this login, an old one
    private(set) var needsNewLogin = false
    /// Turned on here, with assistants connected before: they don't get health by themselves
    private(set) var showsReconnect = false
    /// A new login also ends the assistants' access: say so before
    private(set) var assistantsMayBeConnected = false
    /// The first day there is, which may not come back after deleting. Not known when health is off
    private(set) var firstDay: String?

    @ObservationIgnored private let health: GarminHealth
    @ObservationIgnored private let mayHaveAssistants: () -> Bool

    init(health: GarminHealth? = nil, mayHaveAssistants: @escaping () -> Bool = { ClaudeAccessStatus.current.mayHaveConnections }) {
        self.health = health ?? GarminHealth.shared
        self.mayHaveAssistants = mayHaveAssistants
        reload()
    }

    var isOn: Bool { state != nil && state != .off }

    /// Why the user is offered a new Garmin login: the text that says it, `nil` when there's no need.
    /// The first two are needed for any data, the last one only for the last month.
    var loginReason: String? {
        if needsNewLogin { return "ui.healthswitch.login.old" }
        if state == .needsPermission { return "ui.healthswitch.login.permission" }
        return historyMissing ? "ui.healthswitch.login.history" : nil
    }

    /// Turned on, nothing here yet, and the last month was asked for
    var waitsForHistory: Bool { state == .on && firstDay == nil && !historyMissing }

    func reload() {
        let status = health.status
        state = status?.state
        historyMissing = status?.historyMissing ?? false
        // Newest first
        firstDay = health.days.last(where: { $0.hasData })?.date
        assistantsMayBeConnected = mayHaveAssistants()
        if !isOn { showsReconnect = false }
    }

    func turn(on: Bool) async {
        guard on != isOn else { return }
        await change { try await self.health.turn(on: on) }
        if on && isOn {
            showsReconnect = mayHaveAssistants()
        }
    }

    /// On the server and on the phone, also when health is off already
    func deleteData() async {
        await change {
            try await self.health.deleteData()
            self.message = .deleted
        }
    }

    private func change(_ block: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        needsNewLogin = false
        do {
            try await block()
        } catch GarminHealthError.loginNeeded {
            needsNewLogin = true
        } catch GarminHealthError.notAllowed {
            message = .notAllowed
        } catch {
            message = .unavailable
        }
        busy = false
        reload()
    }
}
