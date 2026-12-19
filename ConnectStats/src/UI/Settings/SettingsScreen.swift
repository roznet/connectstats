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

/// What the settings screen asks its host to do: push a sub-screen, open a page, run the
/// bug report flow.
struct SettingsActions {
    var open: (SettingsRow) -> Void = { _ in }
}

/// The modern settings (`designs/ui-modernization.md` §5.5): a `Form` built from
/// `SettingsModel`, values from `SettingsStore`.
struct SettingsScreen: View {
    @Bindable var store: SettingsStore
    let actions: SettingsActions

    var body: some View {
        Form {
            ForEach(store.sections) { section in
                Section {
                    ForEach(section.rows, id: \.self) { row in
                        rowView(row)
                    }
                } header: {
                    Text(L10n.string(SettingsModel.titleKey(section.kind)))
                } footer: {
                    if section.kind == .other {
                        versionFooter
                    }
                }
            }
        }
        .accessibilityIdentifier("settingsScreen")
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .alert(store.debugModeMessage ?? "", isPresented: Binding(get: { store.debugModeMessage != nil },
                                                                  set: { if !$0 { store.debugModeMessage = nil } })) {
            Button(L10n.string("ui.stats.done"), role: .cancel) {}
        }
    }

    private func title(_ row: SettingsRow) -> String {
        L10n.string(SettingsModel.titleKey(row))
    }

    @ViewBuilder private func rowView(_ row: SettingsRow) -> some View {
        if SettingsModel.toggle(row) != nil {
            Toggle(title(row), isOn: Binding(get: { store.toggles[row] ?? false },
                                             set: { store.set(row, on: $0) }))
        } else if SettingsModel.choice(row) != nil {
            let labels = store.choiceLabels[row] ?? []
            Picker(title(row), selection: Binding(get: { store.choiceIndex[row] ?? 0 },
                                                  set: { store.select(row, index: $0) })) {
                ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                    Text(label).tag(index)
                }
            }
            .pickerStyle(.menu)
        } else {
            linkRow(row)
        }
    }

    private func linkRow(_ row: SettingsRow) -> some View {
        Button { actions.open(row) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title(row))
                        .foregroundStyle(Theme.Color.textPrimary)
                    if let detail = detail(row), !detail.isEmpty {
                        Text(detail)
                            .font(.footnote)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(2)
                    }
                }
                Spacer()
                if let value = value(row) {
                    Text(value)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                if row == .blog && store.blogCount > 0 {
                    Text("\(store.blogCount)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textSecondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("settingsRow-\(row)")
    }

    private func detail(_ row: SettingsRow) -> String? {
        switch row {
        case .services: return store.servicesStatus
        case .profiles:
            return String(format: L10n.string("ui.settings.profiles.count"), store.profileCount)
        case .blog: return store.blogMessage
        default: return nil
        }
    }

    private func value(_ row: SettingsRow) -> String? {
        switch row {
        case .profiles: return store.profileName
        case .filter: return L10n.string(store.filterOn ? "ui.settings.on" : "ui.settings.off")
        default: return nil
        }
    }

    /// Version and build; tapping it five times toggles debug mode.
    private var versionFooter: some View {
        HStack {
            Text(store.versionText)
            Spacer()
            Text(store.buildText)
        }
        .contentShape(Rectangle())
        .onTapGesture { store.tapVersion() }
        .accessibilityElement(children: .combine)
    }
}
