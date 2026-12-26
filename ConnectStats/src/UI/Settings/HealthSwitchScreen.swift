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

import SwiftUI

/// *Garmin health*: what is stored, the switch, and the way back to Garmin when it isn't shared.
struct HealthSwitchScreen: View {
    let store: HealthSwitchStore
    /// Leaves the screen before a new login starts
    var onSignIn: () -> Void = {}

    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                paragraph("ui.healthswitch.stores")
                paragraph("ui.healthswitch.use")
                paragraph("ui.healthswitch.assistants")
            }
            Section {
                Toggle(isOn: Binding(get: { store.isOn }, set: { on in Task { await store.turn(on: on) } })) {
                    HStack {
                        Text(L10n.string("ui.healthswitch.title"))
                        if store.busy { ProgressView() }
                    }
                }
                .disabled(store.busy || store.state == nil)
                .accessibilityIdentifier("healthSwitch")
                if let message = store.message {
                    Label(L10n.string(message.key), systemImage: message.icon)
                }
            } footer: {
                if store.state == .on && store.firstDay == nil {
                    Text(L10n.string("ui.healthswitch.waiting"))
                } else if store.state == .off {
                    Text(L10n.string("ui.healthswitch.off.footer"))
                }
            }
            if store.offersLogin {
                login
            }
            if store.showsReconnect {
                Section {
                    Label(L10n.string("ui.healthswitch.reconnect"), systemImage: "info.circle")
                }
            }
            if store.state != nil {
                Section {
                    Button(L10n.string("ui.healthswitch.delete.button"), role: .destructive) { confirmDelete = true }
                        .foregroundStyle(.red)
                        .disabled(store.busy)
                        .accessibilityIdentifier("healthDelete")
                }
            }
        }
        .foregroundStyle(Theme.Color.textPrimary)
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .onAppear { store.reload() }
        .onReceive(NotificationCenter.default.publisher(for: GarminHealth.didChange)) { _ in store.reload() }
        .alert(L10n.string("ui.healthswitch.delete.title"), isPresented: $confirmDelete) {
            Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
            Button(L10n.string("ui.healthswitch.delete.confirm"), role: .destructive) {
                Task { await store.deleteData() }
            }
        } message: {
            Text(Self.deleteMessage(firstDay: store.firstDay, locale: .autoupdatingCurrent))
        }
    }

    private var login: some View {
        Section {
            paragraph(store.needsNewLogin ? "ui.healthswitch.login.old" : "ui.healthswitch.login.permission")
            if store.assistantsMayBeConnected {
                paragraph("ui.claude.logout.also")
            }
            Button(L10n.string("ui.healthswitch.login.button")) {
                onSignIn()
                // Garmin's page is the only place to allow it, as for the historical data
                GCModernServicesBridge.allowHistoricalData()
            }
            .accessibilityIdentifier("healthSwitchLogin")
        }
    }

    private func paragraph(_ key: String) -> some View {
        Text(L10n.string(key))
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// What is lost, with the first day there is when it's known
    static func deleteMessage(firstDay: String?, locale: Locale) -> String {
        let bundle = L10n.bundle(for: locale)
        let message = L10n.string("ui.healthswitch.delete.message", bundle: bundle)
        guard let noon = firstDay.flatMap(GarminHealthDate.noon) else { return message }
        let formatter = DateFormatter()
        formatter.locale = locale
        // As `GarminHealthDate.noon`
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return String(format: L10n.string("ui.healthswitch.delete.since", bundle: bundle), formatter.string(from: noon)) + "\n\n" + message
    }
}
