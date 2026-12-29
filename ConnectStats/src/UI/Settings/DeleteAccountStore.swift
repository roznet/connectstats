//  MIT License
//
//  Created on 29/12/2026 for ConnectStats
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
import RZUtilsSwift

/// State of *Delete account and data*: Face ID or the passcode, a last confirmation, then the server.
/// Unlike a logout, nothing changes on the phone until the server has accepted
/// (`designs/service-integrations.md`, "Deleting the account").
@MainActor
@Observable
final class DeleteAccountStore {

    enum Message: Equatable {
        /// Nothing changed: try again
        case notAccepted
        /// No answer, and it can't be told now whether it was accepted
        case unknown
        case signedOut, notAllowed

        var key: String {
            switch self {
            case .notAccepted: return "ui.deleteaccount.error.notaccepted"
            case .unknown: return "ui.deleteaccount.error.unknown"
            case .signedOut: return "ui.deleteaccount.error.signedout"
            case .notAllowed: return "ui.deleteaccount.error.notallowed"
            }
        }
    }

    private(set) var busy = false
    private(set) var message: Message?
    /// Set once the account is being deleted
    private(set) var done: AccountDeletionGarmin?
    /// Whether the phone's activities were removed too
    private(set) var removedFromPhone = false
    /// The last confirmation shows
    var confirming = false
    /// Off: the activities on the phone stay, unless the user says otherwise
    var removeFromPhone = false

    @ObservationIgnored private let client: () -> AccountDeletionClient?
    @ObservationIgnored private let authenticate: (String) async -> ClaudeAuthentication.Result
    @ObservationIgnored private let organizer: () -> GCActivitiesOrganizer

    init(client: @escaping () -> AccountDeletionClient? = { AccountDeletionClient.forCurrentLogin() },
         authenticate: @escaping (String) async -> ClaudeAuthentication.Result = ClaudeAuthentication.ask,
         organizer: @escaping () -> GCActivitiesOrganizer = { GCAppGlobal.organizer() }) {
        self.client = client
        self.authenticate = authenticate
        self.organizer = organizer
    }

    func askToDelete() async {
        guard !busy, done == nil else { return }
        busy = true
        message = nil
        switch await authenticate(L10n.string("ui.deleteaccount.auth")) {
        // Without a passcode there is nothing to check, and deleting must stay possible
        case .ok, .notAvailable: confirming = true
        case .cancelled: break
        }
        busy = false
    }

    func delete() async {
        guard !busy, done == nil else { return }
        guard let client = client() else {
            message = .signedOut
            return
        }
        busy = true
        message = nil
        // A 401 answers an earlier request whose answer was lost, never this one
        let askedBefore = GCAccountDeletion.mayHaveBeenAccepted(tokenId: client.tokenId)
        GCAccountDeletion.sending = true
        defer {
            GCAccountDeletion.sending = false
            busy = false
        }
        GCAccountDeletion.setAsked(tokenId: client.tokenId)
        do {
            let garmin = try await client.deleteAccount()
            await finish(garmin)
        } catch {
            switch error as? AccountDeletionError ?? .unknown {
            case .signedOut where askedBefore:
                await finish(.unknown)
            case .signedOut:
                GCAccountDeletion.setAsked(tokenId: nil)
                message = .signedOut
            case .notAllowed:
                GCAccountDeletion.setAsked(tokenId: nil)
                message = .notAllowed
            case .notAccepted:
                // Says nothing about an earlier one
                if !askedBefore { GCAccountDeletion.setAsked(tokenId: nil) }
                message = .notAccepted
            case .unknown:
                await findOut(client)
            }
        }
    }

    /// The answer was lost: a login that has ended says it was accepted. Asked stays saved otherwise, as the
    /// request may still be on its way: the next refresh tells
    private func findOut(_ client: AccountDeletionClient) async {
        switch await client.isLoginValid() {
        case false?: await finish(.unknown)
        case true?: message = .notAccepted
        case nil: message = .unknown
        }
    }

    private func finish(_ garmin: AccountDeletionGarmin) async {
        GCAccountDeletion.finish(garmin)
        if removeFromPhone {
            // The worker owns the database: also after a sync that was still importing
            let organizer = organizer()
            await withCheckedContinuation { continuation in
                GCAppGlobal.worker().async {
                    GCAccountDeletion.removeActivities(from: organizer)
                    continuation.resume()
                }
            }
            removedFromPhone = true
        }
        done = garmin
    }
}
