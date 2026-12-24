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
import LocalAuthentication
import Observation
import RZUtilsSwift

/// Face ID, Touch ID or the passcode. A phone without a passcode can't connect an assistant.
enum ClaudeAuthentication {
    enum Result { case ok, cancelled, notAvailable }

    static func ask(_ reason: String) async -> Result {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
            return .notAvailable
        }
        let ok = (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
        return ok ? .ok : .cancelled
    }
}

/// State of the *AI Assistants* screen: pairing step by step, and the connections
/// (`designs/service-integrations.md`, "Connect Claude"). What is waiting always comes from the
/// server: a push only opens the screen, and Allow needs a code that was typed in the browser.
@MainActor
@Observable
final class ConnectClaudeStore {

    /// What is asking, once the code was typed
    struct Request: Equatable {
        let pairingId: Int
        let client: String?
        let browser: String?
        let returnsTo: String?
        let scopes: [String]
        var expires: Date

        /// Never allow what can't be described: no name, or a permission this version doesn't know
        var canAllow: Bool {
            client != nil && !scopes.isEmpty && scopes.allSatisfy { ClaudeScope(rawValue: $0) != nil }
        }
    }

    enum Outcome: Equatable {
        /// The client's name, when the server gave one
        case connected(client: String?)
        case refused, expired
    }

    enum Phase: Equatable {
        case idle
        case code(ClaudePairingCode, expires: Date)
        case asking(Request)
        /// Allowed here, the browser hasn't come back yet
        case finishing(pairingId: Int, client: String?, expires: Date)
        case ended(Outcome)

        var pairingId: Int? {
            switch self {
            case .idle, .ended: return nil
            case .code(let code, _): return code.pairingId
            case .asking(let request): return request.pairingId
            case .finishing(let pairingId, _, _): return pairingId
            }
        }

        var expires: Date? {
            switch self {
            case .idle, .ended: return nil
            case .code(_, let expires), .finishing(_, _, let expires): return expires
            case .asking(let request): return request.expires
            }
        }

        /// What is connecting, as the server named it. nil until a code was typed
        var client: String? {
            switch self {
            case .asking(let request): return request.client
            case .finishing(_, let client, _), .ended(.connected(let client)): return client
            case .idle, .code, .ended: return nil
            }
        }
    }

    enum Message: Equatable {
        case unavailable, answerNotSent, disconnectFailed
        case signedOut, notAllowed, badScopes, noPasscode, nothingWaiting

        var key: String {
            switch self {
            case .unavailable: return "ui.claude.error.unavailable"
            case .answerNotSent: return "ui.claude.error.answer"
            case .disconnectFailed: return "ui.claude.error.disconnect"
            case .signedOut: return "ui.claude.error.signedout"
            case .notAllowed: return "ui.claude.error.notallowed"
            case .badScopes: return "ui.claude.error.scopes"
            case .noPasscode: return "ui.claude.error.passcode"
            case .nothingWaiting: return "ui.claude.error.nothing"
            }
        }
    }

    private(set) var status: ClaudeAccessStatus
    private(set) var phase: Phase = .idle
    /// nil until the server answered
    private(set) var connections: [ClaudeConnection]?
    private(set) var busy = false
    /// The last poll got no answer: the screen may be behind
    private(set) var offline = false
    var message: Message?
    /// Everything offered starts on, health included, also what is offered later. So what is kept
    /// is what the user turned off: a refresh of `status` can't turn it back on
    private(set) var turnedOff: Set<ClaudeScope> = []

    @ObservationIgnored private let client: () -> ClaudeAccessClient?
    @ObservationIgnored private let authenticate: (String) async -> ClaudeAuthentication.Result
    @ObservationIgnored private let now: () -> Date
    /// Changes with each step taken here, so that an older answer on its way is dropped
    @ObservationIgnored private var generation = 0

    init(client: @escaping () -> ClaudeAccessClient? = { ClaudeAccessClient.forCurrentLogin() },
         authenticate: @escaping (String) async -> ClaudeAuthentication.Result = ClaudeAuthentication.ask,
         now: @escaping () -> Date = { Date() }) {
        self.client = client
        self.authenticate = authenticate
        self.now = now
        self.status = .current
    }

    var scopesToAsk: [ClaudeScope] {
        status.offeredScopes.filter(isOn)
    }

    func isOn(_ scope: ClaudeScope) -> Bool {
        !turnedOff.contains(scope)
    }

    func set(_ scope: ClaudeScope, on: Bool) {
        if on { turnedOff.remove(scope) } else { turnedOff.insert(scope) }
    }

    // MARK: - Reading

    /// `fromPush`: the user expects to see something waiting, so say it when nothing is
    func load(fromPush: Bool = false) async {
        guard let client = client() else {
            status = .current
            phase = .idle
            connections = nil
            // A push can still arrive after a logout: say why there is nothing
            if status.kind != .loginNeeded { message = .signedOut }
            return
        }
        if let status = try? await client.status() {
            // An answer without the field may be a server problem: keep what is known
            let status = status.keepingConnections(of: self.status)
            status.save()
            self.status = status
        }
        if phase.pairingId != nil {
            await poll()
        } else {
            await resume(client, fromPush: fromPush)
        }
        await loadConnections()
    }

    /// A pairing this login started, when the app was closed since
    private func resume(_ client: ClaudeAccessClient, fromPush: Bool) async {
        let generation = generation
        guard let state = try? await client.state(pairingId: nil) else {
            if fromPush { message = .unavailable }
            return
        }
        guard generation == self.generation, phase.pairingId == nil else { return }
        // A code still to be typed can't be shown again: only a new one can
        if let pairingId = state.pairingId, state.state == .typed || state.state == .allowed {
            apply(state, pairingId: pairingId)
        } else if fromPush {
            message = .nothingWaiting
        }
    }

    func loadConnections() async {
        guard let client = client() else { return }
        do {
            let list = try await client.connections()
            connections = list
            var status = status
            status.connections = list.count
            status.tokenId = client.tokenId
            status.save()
            self.status = status
        } catch {
            handle(error, otherwise: connections == nil ? .unavailable : nil)
        }
    }

    /// Until the view goes away
    func pollWhileVisible() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled && phase.pairingId != nil {
                await poll()
            }
        }
    }

    func poll() async {
        guard !busy, let pairingId = phase.pairingId, let client = client() else { return }
        let generation = generation
        do {
            let state = try await client.state(pairingId: pairingId)
            guard generation == self.generation else { return }
            offline = false
            apply(state, pairingId: pairingId)
        } catch {
            guard generation == self.generation else { return }
            switch error as? ClaudeAccessError {
            case .notFound?:
                phase = .ended(.expired)
            case .signedOut?, .loginNeeded?, .notAllowed?:
                handle(error)
            default:
                offline = true
                expireIfLate()
            }
        }
        if case .ended(.connected) = phase {
            await loadConnections()
        }
    }

    private func apply(_ state: ClaudePairingState, pairingId: Int) {
        let client = state.client ?? phase.client
        let expires = state.expiresIn.map { now().addingTimeInterval($0) } ?? phase.expires ?? now().addingTimeInterval(120)
        switch state.state {
        case .waiting:
            if case .code(let code, _) = phase {
                phase = .code(code, expires: expires)
            }
        case .typed:
            phase = .asking(Request(pairingId: pairingId, client: state.client, browser: state.browser,
                                    returnsTo: state.returnsTo, scopes: state.scopes, expires: expires))
        case .allowed:
            phase = .finishing(pairingId: pairingId, client: client, expires: expires)
        case .used:
            phase = .ended(.connected(client: client))
        case .refused:
            phase = .ended(.refused)
        case .expired:
            phase = .ended(.expired)
        case .none, .unknown:
            expireIfLate()
        }
    }

    private func expireIfLate() {
        if let expires = phase.expires, expires <= now() {
            phase = .ended(.expired)
        }
    }

    // MARK: - Steps

    func start() async {
        let scopes = scopesToAsk
        guard !busy, !scopes.isEmpty, let client = client() else { return }
        await step {
            guard await self.confirmed(L10n.string("ui.claude.auth.start")) else { return }
            do {
                let code = try await client.start(scopes: scopes)
                self.phase = .code(code, expires: self.now().addingTimeInterval(code.expiresIn))
                // A known 0 becomes "not known", on purpose: from here a connection may exist that
                // no answer has told us about, and a logout must warn about it
                self.status.connections = self.status.connections.flatMap { $0 > 0 ? $0 : nil }
                self.status.save()
            } catch {
                self.handle(error, otherwise: .unavailable)
                if error as? ClaudeAccessError == .badScopes || error as? ClaudeAccessError == .notAllowed,
                   let status = try? await client.status() {
                    self.status = status.keepingConnections(of: self.status)
                    self.status.save()
                }
            }
        }
    }

    /// Refusing needs no Face ID: it must be as easy as allowing
    func answer(allow: Bool) async {
        guard !busy, case .asking(let request) = phase, !allow || request.canAllow, let client = client() else { return }
        await step {
            if allow {
                guard await self.confirmed(ConnectClaudeText.authenticateToAllow(request.client)) else { return }
            }
            do {
                let state = try await client.answer(pairingId: request.pairingId, allow: allow)
                switch state {
                case .allowed: self.phase = .finishing(pairingId: request.pairingId, client: request.client, expires: request.expires)
                case .refused: self.phase = .ended(.refused)
                default: break // the next poll tells
                }
            } catch {
                if error as? ClaudeAccessError == .tooLate {
                    self.phase = .ended(.expired)
                } else {
                    self.handle(error, otherwise: .answerNotSent)
                }
            }
        }
    }

    /// The code isn't wanted any more. Should the server not hear it, it dies within minutes and
    /// can't connect anything without Allow
    func cancelCode() async {
        guard !busy, case .code(let code, _) = phase, let client = client() else { return }
        await step {
            self.phase = .idle
            _ = try? await client.answer(pairingId: code.pairingId, allow: false)
        }
    }

    /// Back to the start, after an outcome
    func startOver() {
        generation += 1
        phase = .idle
        message = nil
    }

    func disconnect(_ connection: ClaudeConnection) async {
        guard !busy, let client = client() else { return }
        await step {
            do {
                try await client.disconnect(connectionId: connection.id)
            } catch ClaudeAccessError.notFound {
                // ended from elsewhere
            } catch {
                self.handle(error, otherwise: .disconnectFailed)
                return
            }
            self.connections?.removeAll { $0.id == connection.id }
            await self.loadConnections()
        }
    }

    /// An OAuth 1.0 login can't pair: a new one can
    func signInAgain() {
        GCModernServicesBridge.signIn(.connectStats)
    }

    private func step(_ work: @escaping () async -> Void) async {
        busy = true
        generation += 1
        message = nil
        await work()
        generation += 1
        busy = false
    }

    private func confirmed(_ reason: String) async -> Bool {
        switch await authenticate(reason) {
        case .ok: return true
        case .cancelled: return false
        case .notAvailable:
            message = .noPasscode
            return false
        }
    }

    private func handle(_ error: Error, otherwise: Message? = nil) {
        switch error as? ClaudeAccessError {
        case .signedOut?:
            // The next sync gets the same 401 and signs the app out, as for any request
            phase = .idle
            message = .signedOut
        case .loginNeeded?:
            phase = .idle
            status.kind = .loginNeeded
        case .notAllowed?:
            phase = .idle
            message = .notAllowed
        case .badScopes?:
            message = .badScopes
        default:
            if let otherwise { message = otherwise }
        }
    }
}
