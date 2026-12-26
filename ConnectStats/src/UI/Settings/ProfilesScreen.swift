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

/// Profiles (legacy `GCSettingsProfilesViewController`): switch, create, rename, delete,
/// and the maintenance actions. Every call goes through `GCModernSettingsBridge`.
struct ProfilesScreen: View {

    struct Profile: Identifiable, Hashable {
        let id: Int
        let name: String
        let activities: Int
    }

    private enum Confirm: Identifiable {
        case deleteProfile, deleteRecent(Int), deleteAll
        var id: String {
            switch self {
            case .deleteProfile: return "profile"
            case .deleteRecent: return "recent"
            case .deleteAll: return "all"
            }
        }
    }

    var openCache: () -> Void

    init(openCache: @escaping () -> Void = {}) {
        self.openCache = openCache
    }

    @State private var profiles: [Profile] = []
    @State private var current = 0
    @State private var renameText = ""
    @State private var newName = ""
    @State private var showRename = false
    @State private var showNew = false
    @State private var showDeleteMenu = false
    @State private var showNameTaken = false
    @State private var confirmReload = false
    @State private var confirm: Confirm?

    var body: some View {
        withDialogs(form)
    }

    private var form: some View {
        Form {
            profilesSection
            actionsSection
            deleteSection
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name(kNotifySettingsChange))) { _ in reload() }
    }

    private var profilesSection: some View {
        Section {
            ForEach(profiles) { profile in
                profileRow(profile)
            }
        } header: {
            Text(L10n.string("ui.settings.profiles.section"))
        } footer: {
            Text(L10n.string("ui.settings.profiles.footer"))
        }
    }

    private func profileRow(_ profile: Profile) -> some View {
        let isCurrent = profile.id == current
        let countText = String(format: L10n.string("ui.settings.profiles.activities"), profile.activities)
        return Button {
            tap(profile)
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .fontWeight(isCurrent ? .semibold : .regular)
                        .foregroundStyle(Theme.Color.textPrimary)
                    Text(countText)
                        .font(.footnote)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                Spacer()
                if isCurrent {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Theme.Color.accentInk)
                        .accessibilityLabel(L10n.string("ui.settings.profiles.current"))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func tap(_ profile: Profile) {
        if profile.id == current {
            renameText = profile.name
            showRename = true
        } else {
            GCModernSettingsBridge.addOrSelectProfile(profile.name)
            reload()
        }
    }

    private var actionsSection: some View {
        Section {
            Button(L10n.string("ui.settings.profiles.new")) {
                newName = ""
                showNew = true
            }
            Button(L10n.string("ui.settings.profiles.best")) {
                GCModernSettingsBridge.computeBestForOlderActivities()
            }
            Button(L10n.string("ui.settings.profiles.details")) {
                GCModernSettingsBridge.downloadMissingDetails()
            }
            Button(L10n.string("ui.services.forceReload")) { confirmReload = true }
            Button(L10n.string("ui.settings.profiles.cache"), action: openCache)
        }
    }

    private var deleteSection: some View {
        Section {
            Button(L10n.string("ui.settings.profiles.delete"), role: .destructive) {
                showDeleteMenu = true
            }
        } footer: {
            Text(L10n.string("ui.settings.profiles.delete.footer"))
        }
    }

    private func withDialogs<Content: View>(_ content: Content) -> some View {
        withDeleteDialogs(withReloadAlert(withNameAlerts(content)))
    }

    private func withReloadAlert<Content: View>(_ content: Content) -> some View {
        content
            .alert(L10n.string("ui.services.reload.title"), isPresented: $confirmReload) {
                Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
                Button(L10n.string("ui.services.reload.confirm")) { GCModernServicesBridge.forceReloadOldActivities() }
            } message: {
                Text(L10n.string("ui.services.reload.message"))
            }
    }

    private func withNameAlerts<Content: View>(_ content: Content) -> some View {
        content
            .alert(L10n.string("ui.settings.profiles.rename"), isPresented: $showRename) {
                TextField(L10n.string("ui.settings.profiles.name"), text: $renameText)
                Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
                Button(L10n.string("ui.settings.profiles.rename.action")) { rename() }
            }
            .alert(L10n.string("ui.settings.profiles.new"), isPresented: $showNew) {
                TextField(L10n.string("ui.settings.profiles.name"), text: $newName)
                Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
                Button(L10n.string("ui.settings.profiles.create")) {
                    GCModernSettingsBridge.addOrSelectProfile(newName)
                    reload()
                }
            }
            .alert(L10n.string("ui.settings.profiles.taken"), isPresented: $showNameTaken) {
                Button(L10n.string("ui.stats.done"), role: .cancel) {}
            }
    }

    private func rename() {
        if GCModernSettingsBridge.renameCurrentProfile(renameText) {
            reload()
        } else {
            showNameTaken = true
        }
    }

    private func withDeleteDialogs<Content: View>(_ content: Content) -> some View {
        content
            .confirmationDialog(L10n.string("ui.settings.profiles.delete"), isPresented: $showDeleteMenu,
                                titleVisibility: .visible) {
                deleteMenuButtons
            } message: {
                Text(L10n.string("ui.settings.profiles.delete.footer"))
            }
            // Every delete is confirmed a second time, and nothing is deleted before.
            .alert(item: $confirm) { item in
                confirmAlert(item)
            }
    }

    @ViewBuilder private var deleteMenuButtons: some View {
        Button(L10n.string("ui.settings.profiles.delete.recent"), role: .destructive) {
            confirm = .deleteRecent(GCModernSettingsBridge.countOfRecentActivitiesToDelete())
        }
        Button(L10n.string("ui.settings.profiles.delete.all"), role: .destructive) {
            confirm = .deleteAll
        }
        Button(L10n.string("ui.settings.profiles.delete.profile"), role: .destructive) {
            confirm = .deleteProfile
        }
        Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
    }

    private func confirmAlert(_ item: Confirm) -> Alert {
        Alert(title: Text(L10n.string("ui.settings.profiles.delete")),
              message: Text(message(item)),
              primaryButton: .destructive(Text(L10n.string("ui.settings.profiles.delete.confirm"))) { run(item) },
              secondaryButton: .cancel())
    }

    private func message(_ item: Confirm) -> String {
        switch item {
        case .deleteProfile: return L10n.string("ui.settings.profiles.delete.profile.confirm")
        case .deleteRecent(let count):
            return String(format: L10n.string("ui.settings.profiles.delete.recent.confirm"), count)
        case .deleteAll: return L10n.string("ui.settings.profiles.delete.all.confirm")
        }
    }

    private func run(_ item: Confirm) {
        switch item {
        case .deleteProfile: GCModernSettingsBridge.deleteCurrentProfile()
        case .deleteRecent: GCModernSettingsBridge.deleteRecentActivities()
        case .deleteAll: GCModernSettingsBridge.deleteAllActivities()
        }
        reload()
    }

    private func reload() {
        let names = GCModernSettingsBridge.profileNames()
        let counts = GCModernSettingsBridge.profileActivityCounts()
        profiles = names.enumerated().map { index, name in
            Profile(id: index, name: name, activities: index < counts.count ? counts[index].intValue : 0)
        }
        current = GCModernSettingsBridge.currentProfileIndex()
    }
}
