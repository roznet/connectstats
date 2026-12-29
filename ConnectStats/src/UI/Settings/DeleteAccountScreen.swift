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

import SwiftUI
import RZUtilsSwift

/// *Delete account and data*: what goes, what stays, the phone's own copy, and what is left to do after.
struct DeleteAccountScreen: View {
    @Bindable var store: DeleteAccountStore

    var body: some View {
        Form {
            if let garmin = store.done {
                done(garmin)
            } else {
                ask
            }
        }
        .foregroundStyle(Theme.Color.textPrimary)
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .interactiveDismissDisabled(store.busy)
        .alert(L10n.string("ui.deleteaccount.confirm.title"), isPresented: $store.confirming) {
            Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
            Button(L10n.string("ui.deleteaccount.confirm.button"), role: .destructive) {
                Task { await store.delete() }
            }
        } message: {
            Text(L10n.string(store.removeFromPhone ? "ui.deleteaccount.confirm.phone" : "ui.deleteaccount.confirm.message"))
        }
    }

    @ViewBuilder private var ask: some View {
        Section(L10n.string("ui.deleteaccount.goes")) {
            paragraph("ui.deleteaccount.goes.data")
            paragraph("ui.deleteaccount.goes.access")
            paragraph("ui.deleteaccount.goes.undone")
        }
        Section(L10n.string("ui.deleteaccount.stays")) {
            paragraph("ui.deleteaccount.stays.garmin")
            paragraph("ui.deleteaccount.stays.logout")
        }
        Section {
            Toggle(L10n.string("ui.deleteaccount.phone"), isOn: $store.removeFromPhone)
                .disabled(store.busy)
                .accessibilityIdentifier("deleteAccountPhone")
        } footer: {
            Text(L10n.string("ui.deleteaccount.phone.footer"))
        }
        Section {
            if let message = store.message {
                Label(L10n.string(message.key), systemImage: "exclamationmark.triangle")
            }
            Button(role: .destructive) {
                Task { await store.askToDelete() }
            } label: {
                HStack {
                    Text(L10n.string("ui.deleteaccount.button"))
                    if store.busy { ProgressView() }
                }
            }
            .foregroundStyle(.red)
            .disabled(store.busy)
            .accessibilityIdentifier("deleteAccount")
        }
    }

    private func done(_ garmin: AccountDeletionGarmin) -> some View {
        Section {
            Label(L10n.string("ui.deleteaccount.done.title"), systemImage: "checkmark.circle")
                .font(.body.weight(.semibold))
            Text(Self.doneText(garmin))
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            paragraph(store.removedFromPhone ? "ui.deleteaccount.done.removed" : "ui.deleteaccount.done.kept")
        }
    }

    private func paragraph(_ key: String) -> some View {
        Text(L10n.string(key))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// What happens now, and what the user has to do at Garmin when the server can't
    static func doneText(_ garmin: AccountDeletionGarmin, bundle: Bundle = .main) -> String {
        let message = L10n.string("ui.deleteaccount.done.message", bundle: bundle)
        switch garmin {
        case .automatic: return message
        case .byUser: return message + "\n\n" + L10n.string("ui.deleteaccount.done.garmin", bundle: bundle)
        case .unknown: return message + "\n\n" + L10n.string("ui.deleteaccount.done.garmin.check", bundle: bundle)
        }
    }
}
