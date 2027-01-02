//  MIT License
//
//  Created on 04/12/2026 for ConnectStats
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

/// What the services screen asks its host to do.
struct ServicesActions {
    var openHelp: () -> Void = {}
    var openHealthKitSource: () -> Void = {}
    var openConnectClaude: () -> Void = {}
    var openGarminHealth: () -> Void = {}
    var openDeleteAccount: () -> Void = {}
}

/// The modern services settings (`designs/ui-modernization.md` §5.5): accounts, download
/// switches and import options. Signing in and out goes through the unchanged legacy calls
/// (`GCModernServicesBridge`).
struct ServicesScreen: View {
    @Bindable var store: ServicesStore
    let actions: ServicesActions

    @Environment(\.openURL) private var openURL
    @State private var confirmSignOut: ServicesRow?
    @State private var askHistoryPermission = false
    @State private var garminName = ""
    @State private var garminPassword = ""

    init(store: ServicesStore, actions: ServicesActions) {
        self.store = store
        self.actions = actions
    }

    var body: some View {
        withAlerts(form)
    }

    private var form: some View {
        Form {
            ForEach(store.sections) { section in
                Section {
                    ForEach(section.rows, id: \.self) { row in
                        rowView(row)
                    }
                } header: {
                    header(section.kind)
                }
            }
            Section(L10n.string("ui.detail.weather")) {
                ForEach(WeatherCredit.all, id: \.source) { credit in
                    Link(credit.text, destination: credit.url)
                }
            }
        }
        .accessibilityIdentifier("servicesScreen")
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .onAppear {
            store.start()
            store.reload()
            garminName = store.garminLoginName
        }
    }

    private var signOutShown: Binding<Bool> {
        Binding(get: { confirmSignOut != nil }, set: { if !$0 { confirmSignOut = nil } })
    }

    private func signOutMessage(_ row: ServicesRow) -> String {
        let message = String(format: L10n.string("ui.services.signout.message"), store.accountName(row))
        guard row == .connectStatsAccount, store.claudeMayBeConnected else { return message }
        return message + "\n\n" + L10n.string("ui.claude.logout.also")
    }

    private var historyMessage: String {
        let message = L10n.string("ui.services.history.message")
        return store.claudeMayBeConnected ? message + "\n\n" + L10n.string("ui.claude.logout.also") : message
    }

    private func withAlerts<Content: View>(_ content: Content) -> some View {
        content
            .alert(L10n.string("ui.services.signout.title"), isPresented: signOutShown, presenting: confirmSignOut) { row in
                Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
                Button(L10n.string("ui.services.signout")) { store.signOut(row) }
            } message: { row in
                Text(signOutMessage(row))
            }
            .alert(L10n.string("ui.services.history.title"), isPresented: $askHistoryPermission) {
                Button(L10n.string("ui.services.history.later"), role: .cancel) {}
                Button(L10n.string("ui.services.history.allow")) { store.allowHistoricalData() }
            } message: {
                Text(historyMessage)
            }
            .alert(L10n.string("ui.services.photos.denied.title"), isPresented: $store.photosDenied) {
                Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
                Button(L10n.string("ui.photos.settings")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            } message: {
                Text(L10n.string("ui.services.photos.denied.message"))
            }
            .alert(L10n.string("ui.claude.logout.title"), isPresented: $store.claudeLogoutFailed) {
                Button(L10n.string("ui.stats.done"), role: .cancel) {}
            } message: {
                Text(L10n.string("ui.claude.logout.message"))
            }
    }

    private func header(_ kind: ServicesSection.Kind) -> some View {
        HStack {
            Text(L10n.string(ServicesModel.titleKey(kind)))
            Spacer()
            if let status = store.statuses[kind] {
                Text(status)
                    .textCase(nil)
            }
        }
    }

    private func title(_ row: ServicesRow) -> String {
        ServicesModel.titleKey(row).map { L10n.string($0) } ?? ""
    }

    @ViewBuilder private func rowView(_ row: ServicesRow) -> some View {
        if ServicesModel.toggle(row) != nil {
            toggleRow(row)
        } else if ServicesModel.choice(row) != nil {
            choiceRow(row)
        } else if ServicesModel.account(row) != nil {
            accountRow(row)
        } else {
            switch row {
            case .garminLogin: garminLoginRows
            case .historyPermission: linkRow(title(row), value: nil) { askHistoryPermission = true }
            case .garminHealth:
                linkRow(title(row), value: healthValue, action: actions.openGarminHealth)
                    .accessibilityIdentifier("services.health")
            case .connectClaude:
                linkRow(title(row), value: store.claudeConnections.map(String.init), action: actions.openConnectClaude)
                    .accessibilityIdentifier("services.claude")
            case .claudeLogoutPending: claudeLogoutRow
            case .accountDeleted: accountDeletedRow
            case .deleteAccount:
                linkRow(title(row), value: nil, action: actions.openDeleteAccount)
                    .accessibilityIdentifier("services.deleteAccount")
            case .photos: photosRow
            case .garminHelp: linkRow(title(row), value: nil, action: actions.openHelp)
            case .healthKitSource: linkRow(title(row), value: store.healthKitSource, action: actions.openHealthKitSource)
            default:
                Text(title(row))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
    }

    private var healthValue: String? {
        switch store.healthState {
        case .on?: return L10n.string("ui.healthswitch.value.on")
        case .off?: return L10n.string("ui.healthswitch.value.off")
        case .needsPermission?: return L10n.string("ui.healthswitch.value.permission")
        case nil: return nil
        }
    }

    private var claudeLogoutRow: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label(L10n.string("ui.claude.logout.title"), systemImage: "exclamationmark.triangle.fill")
                .font(.body.weight(.semibold))
            Text(L10n.string("ui.claude.logout.message"))
                .font(.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
            Button(L10n.string("ui.claude.logout.retry")) { store.retryClaudeLogout() }
                .buttonStyle(.borderless)
        }
    }

    private var accountDeletedRow: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Label(title(.accountDeleted), systemImage: "checkmark.circle")
                .font(.body.weight(.semibold))
            if let garmin = store.accountDeleted {
                Text(DeleteAccountScreen.doneText(garmin))
                    .font(.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            Button(L10n.string("ui.stats.done")) { store.dismissAccountDeleted() }
                .buttonStyle(.borderless)
        }
    }

    private var photosRow: some View {
        Toggle(isOn: Binding(get: { store.photosOn }, set: { store.setPhotos(on: $0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title(.photos))
                Text(L10n.string(store.photosLimited ? "ui.photos.limited" : "ui.services.photos.detail"))
                    .font(.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .accessibilityIdentifier("services.photos")
    }

    private func toggleRow(_ row: ServicesRow) -> some View {
        Toggle(isOn: Binding(get: { store.toggles[row] ?? false }, set: { store.set(row, on: $0) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title(row))
                if let detail = store.details[row] {
                    Text(detail)
                        .font(.footnote)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
        }
    }

    @ViewBuilder private func choiceRow(_ row: ServicesRow) -> some View {
        let labels = store.choiceLabels[row] ?? []
        VStack(alignment: .leading, spacing: 2) {
            Picker(title(row), selection: Binding(get: { store.choiceIndex[row] ?? 0 },
                                                  set: { store.select(row, index: $0) })) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    Text(label).tag(index)
                }
            }
            .pickerStyle(.menu)
            // The debug key row shows the current token, the others their value.
            if row == .debugKey, let text = store.choiceText[row] {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
    }

    private func accountRow(_ row: ServicesRow) -> some View {
        let state = store.accounts[row] ?? ServicesAccountState()
        return Button {
            guard !state.blocked else { return }
            if state.signedIn {
                confirmSignOut = row
            } else {
                store.signIn(row)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(state.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(state.signedIn || state.blocked ? Theme.Color.textPrimary : Theme.Color.accentInk)
                if !state.subtitle.isEmpty {
                    Text(state.subtitle)
                        .font(.footnote)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Garmin direct login: only shown while the Garmin kill switch is off.
    @ViewBuilder private var garminLoginRows: some View {
        TextField(L10n.string("ui.services.garmin.name"), text: $garminName)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        SecureField(L10n.string(store.garminPasswordSet ? "ui.services.garmin.password.saved" : "ui.services.garmin.password"),
                    text: $garminPassword)
            .textContentType(.password)
        Button(L10n.string("ui.services.garmin.signin")) {
            store.saveGarminLogin(name: garminName, password: garminPassword)
            garminPassword = ""
        }
        .disabled(garminName.isEmpty || (garminPassword.isEmpty && !store.garminPasswordSet))
    }

    private func linkRow(_ title: String, value: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer()
                if let value {
                    Text(value)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// HealthKit source picker, same list as `GCSettingsSourceTableViewController`.
struct HealthKitSourceScreen: View {
    @State private var sources: [String] = []
    @State private var current = ""

    init() {}

    var body: some View {
        List {
            ForEach(sources, id: \.self) { source in
                Button {
                    GCModernServicesBridge.selectHealthKitSource(source)
                    current = GCModernServicesBridge.currentHealthKitSourceId()
                } label: {
                    HStack {
                        Text(GCModernServicesBridge.healthKitSourceName(source))
                            .foregroundStyle(Theme.Color.textPrimary)
                        Spacer()
                        if source == current {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Theme.Color.accentInk)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .onAppear {
            sources = GCModernServicesBridge.healthKitSourceIds()
            current = GCModernServicesBridge.currentHealthKitSourceId()
        }
    }
}
