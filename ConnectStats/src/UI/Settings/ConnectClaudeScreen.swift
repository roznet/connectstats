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
import UIKit
import UniformTypeIdentifiers
import RZUtilsSwift

/// The texts that name what is connecting. The name is always the server's (`mcp_state`,
/// `mcp_connections`), never from a list here; without one it's "your AI assistant", never a guess.
enum ConnectClaudeText {
    private static func text(_ key: String, _ client: String?, _ bundle: Bundle) -> String {
        String(format: L10n.string(key, bundle: bundle), client ?? L10n.string("ui.claude.client.yours", bundle: bundle))
    }

    static func authenticateToAllow(_ client: String?, bundle: Bundle = .main) -> String { text("ui.claude.auth.allow", client, bundle) }
    static func startedByYou(_ client: String?, bundle: Bundle = .main) -> String { text("ui.claude.ask.warning", client, bundle) }
    static func finishing(_ client: String?, bundle: Bundle = .main) -> String { text("ui.claude.finishing", client, bundle) }
    static func connected(_ client: String?, bundle: Bundle = .main) -> String { text("ui.claude.ended.connected", client, bundle) }
}

/// *AI Assistants*: choose what to share, the code, Allow or Refuse, and the connections.
struct ConnectClaudeScreen: View {
    @Bindable var store: ConnectClaudeStore
    /// Set when a push opened it
    var fromPush = false
    /// Leaves the screen before a new login starts
    var onSignIn: () -> Void = {}

    @State private var confirmDisconnect: ClaudeConnection?
    @State private var copied: String?
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Form {
            if let message = store.message {
                Section {
                    Label(L10n.string(message.key), systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.Color.textPrimary)
                }
            }
            pairing
            if store.phase.pairingId == nil {
                connections
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
        .task {
            await store.load(fromPush: fromPush)
            await store.pollWhileVisible()
        }
        .onChange(of: scenePhase) { _, phase in
            // Back from the browser: don't wait for the next poll
            if phase == .active { Task { await store.poll() } }
        }
        .alert(L10n.string("ui.claude.disconnect.title"),
               isPresented: Binding(get: { confirmDisconnect != nil }, set: { if !$0 { confirmDisconnect = nil } }),
               presenting: confirmDisconnect) { connection in
            Button(L10n.string("ui.settings.bug.cancel"), role: .cancel) {}
            Button(L10n.string("ui.claude.disconnect"), role: .destructive) {
                Task { await store.disconnect(connection) }
            }
        } message: { connection in
            Text(String(format: L10n.string("ui.claude.disconnect.message"), Self.clientName(connection.client)))
        }
    }

    // MARK: - Pairing

    @ViewBuilder private var pairing: some View {
        switch store.phase {
        case .idle: idle
        case .code(let code, let expires): codeSections(code, expires: expires)
        case .asking(let request): asking(request)
        case .finishing(_, let client, _): finishing(client)
        case .ended(let outcome): ended(outcome)
        }
    }

    @ViewBuilder private var idle: some View {
        if store.status.kind == .loginNeeded {
            Section {
                Text(L10n.string("ui.claude.login.message"))
                Button(L10n.string("ui.claude.login.button")) {
                    onSignIn()
                    store.signInAgain()
                }
            }
        } else if !store.status.offeredScopes.isEmpty {
            Section {
                ForEach(store.status.offeredScopes) { scope in
                    Toggle(isOn: Binding(get: { store.isOn(scope) }, set: { store.set(scope, on: $0) })) {
                        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                            Text(L10n.string(Self.scopeKey(scope)))
                            footnote(L10n.string(Self.scopeKey(scope) + ".detail"))
                        }
                    }
                }
            } header: {
                Text(L10n.string("ui.claude.share"))
            } footer: {
                Text(L10n.string("ui.claude.share.footer"))
            }
            Section {
                Button(L10n.string("ui.claude.connect")) { Task { await store.start() } }
                    .disabled(store.busy || store.scopesToAsk.isEmpty)
                    .accessibilityIdentifier("claude.connect")
            }
        }
    }

    @ViewBuilder private func codeSections(_ code: ClaudePairingCode, expires: Date) -> some View {
        Section {
            footnote(L10n.string("ui.claude.address.help"))
            copyRow(code.address, font: .body.monospaced(), expires: nil)
        } header: {
            Text(L10n.string("ui.claude.address"))
        }
        Section {
            footnote(L10n.string("ui.claude.code.help"))
            copyRow(code.code, font: .largeTitle.monospaced().weight(.bold), expires: expires)
                .accessibilityIdentifier("claude.code")
            timeLeft(expires)
            warning(L10n.string("ui.claude.code.warning"))
        } header: {
            Text(L10n.string("ui.claude.code"))
        }
        offlineSection
        Section {
            Button(L10n.string("ui.claude.code.cancel"), role: .cancel) { Task { await store.cancelCode() } }
                .disabled(store.busy)
        }
    }

    @ViewBuilder private func asking(_ request: ConnectClaudeStore.Request) -> some View {
        Section {
            Text(String(format: L10n.string("ui.claude.ask.title"), Self.clientName(request.client)))
                .font(.title3.weight(.bold))
            LabeledContent(L10n.string("ui.claude.ask.from"), value: request.browser ?? L10n.string("ui.claude.browser.unknown"))
            if let returnsTo = request.returnsTo {
                LabeledContent(L10n.string("ui.claude.ask.returns"), value: returnsTo)
            }
            timeLeft(request.expires)
        }
        Section {
            ForEach(request.scopes, id: \.self) { name in
                if let scope = ClaudeScope(rawValue: name) {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                        Text(L10n.string(Self.scopeKey(scope)))
                        footnote(L10n.string(Self.scopeKey(scope) + ".detail"))
                    }
                } else {
                    Text(verbatim: name)
                }
            }
        } header: {
            Text(L10n.string("ui.claude.ask.reads"))
        } footer: {
            Text(L10n.string(request.canAllow ? "ui.claude.ask.footer" : "ui.claude.ask.unknown"))
        }
        if request.canAllow {
            // Just above the buttons, whatever the text size
            Section {
                warning(ConnectClaudeText.startedByYou(request.client))
                warning(L10n.string("ui.claude.page.code"))
            }
        }
        offlineSection
        Section {
            // Side by side, "Refuser" and "Autoriser" don't fit at the largest text sizes
            let layout = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: Theme.Spacing.m))
                : AnyLayout(HStackLayout(spacing: Theme.Spacing.m))
            layout {
                answerButton("ui.claude.ask.refuse", id: "claude.refuse") { await store.answer(allow: false) }
                    .disabled(store.busy)
                answerButton("ui.claude.ask.allow", id: "claude.allow") { await store.answer(allow: true) }
                    .disabled(store.busy || !request.canAllow)
            }
        }
        .listRowBackground(Color.clear)
    }

    /// Same look for both: refusing is as easy as allowing
    private func answerButton(_ key: String, id: String, action: @escaping () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Text(L10n.string(key)).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func finishing(_ client: String?) -> some View {
        Section {
            HStack(spacing: Theme.Spacing.m) {
                ProgressView()
                Text(ConnectClaudeText.finishing(client))
            }
            warning(L10n.string("ui.claude.page.code"))
        }
        offlineSection
    }

    private func ended(_ outcome: ConnectClaudeStore.Outcome) -> some View {
        let (text, symbol, connected): (String, String, Bool) = switch outcome {
        case .connected(let client): (ConnectClaudeText.connected(client), "checkmark.circle.fill", true)
        case .refused: (L10n.string("ui.claude.ended.refused"), "xmark.circle.fill", false)
        case .expired: (L10n.string("ui.claude.ended.expired"), "clock.badge.xmark", false)
        }
        return Section {
            Label(text, systemImage: symbol)
            if connected {
                // The server says "used" just before the browser shows the code to copy, if there
                // is one: this is the screen the user has in front of them at that moment
                warning(L10n.string("ui.claude.page.code"))
            }
            Button(L10n.string(connected ? "ui.stats.done" : "ui.claude.again")) { store.startOver() }
        }
    }

    private func warning(_ text: String) -> some View {
        Label(text, systemImage: "hand.raised.fill")
            .font(.callout.weight(.semibold))
    }

    @ViewBuilder private var offlineSection: some View {
        if store.offline {
            Section {
                Label(L10n.string("ui.claude.offline"), systemImage: "wifi.slash")
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
    }

    private func timeLeft(_ expires: Date) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let left = max(0, Int(expires.timeIntervalSince(context.date).rounded(.up)))
            LabeledContent(L10n.string("ui.claude.timeleft"),
                           value: Duration.seconds(left).formatted(.time(pattern: .minuteSecond)))
                .monospacedDigit()
        }
    }

    private func copyRow(_ text: String, font: Font, expires: Date?) -> some View {
        HStack {
            Text(verbatim: text)
                .font(font)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .privacySensitive(expires != nil)
                .speechSpellsOutCharacters(expires != nil)
            Spacer()
            Button(L10n.string(copied == text ? "ui.claude.copied" : "ui.claude.copy")) {
                // The code leaves the clipboard when it stops working. Handoff stays on: the assistant may be on a Mac
                let options: [UIPasteboard.OptionsKey: Any] = expires.map { [.expirationDate: $0] } ?? [:]
                UIPasteboard.general.setItems([[UTType.plainText.identifier: text]], options: options)
                copied = text
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - Connections

    @ViewBuilder private var connections: some View {
        if let connections = store.connections {
            Section {
                if connections.isEmpty {
                    Text(L10n.string("ui.claude.connections.none"))
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                ForEach(connections) { connection in
                    connectionRow(connection)
                }
            } header: {
                Text(L10n.string("ui.claude.connections"))
            }
        }
    }

    private func connectionRow(_ connection: ClaudeConnection) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.s) {
            Text(Self.clientName(connection.client))
                .font(.body.weight(.semibold))
            footnote(connection.browser ?? L10n.string("ui.claude.browser.unknown"))
            footnote(connection.scopes.map(Self.scopeName).joined(separator: ", "))
            if let created = connection.created {
                footnote(String(format: L10n.string("ui.claude.created"), Self.day(created)))
            }
            footnote(connection.lastUsed.map { String(format: L10n.string("ui.claude.lastused"), Self.day($0)) }
                     ?? L10n.string("ui.claude.neverused"))
            if let pause = connection.pause {
                Label(L10n.string(pause == .appNotUsed ? "ui.claude.paused.notused" : "ui.claude.paused"), systemImage: "pause.circle")
                    .font(.footnote.weight(.semibold))
            }
            Button(L10n.string("ui.claude.disconnect"), role: .destructive) { confirmDisconnect = connection }
                .buttonStyle(.borderless)
                .disabled(store.busy)
        }
    }

    // MARK: - Texts

    private func footnote(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(Theme.Color.textSecondary)
    }

    static func scopeKey(_ scope: ClaudeScope) -> String {
        switch scope {
        case .activities: return "ui.claude.scope.activities"
        case .health: return "ui.claude.scope.health"
        }
    }

    static func scopeName(_ name: String) -> String {
        ClaudeScope(rawValue: name).map { L10n.string(scopeKey($0)) } ?? name
    }

    static func clientName(_ client: String?) -> String {
        client ?? L10n.string("ui.claude.client.unknown")
    }

    private static func day(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .omitted)
    }
}

/// Opens *AI Assistants* over whatever is on screen, after a tap on one of its pushes. It
/// works in the legacy UI too, which has no row for it.
@MainActor
final class ConnectClaudePresenter: NSObject {
    static let shared = ConnectClaudePresenter()

    /// The value of `mcp` in a push (`designs/notifications.md` in connectstats_server). Nothing
    /// else is read from it: what is waiting comes from the server
    enum Push: String {
        case asks, connected

        nonisolated init?(userInfo: [AnyHashable: Any]) {
            guard let value = userInfo["mcp"] as? String else { return nil }
            self.init(rawValue: value)
        }
    }

    /// The screen on display, if any
    private weak var visible: UIViewController?
    private weak var visibleStore: ConnectClaudeStore?

    func controller(fromPush: Bool = false, onSignIn: @escaping () -> Void) -> UIViewController {
        let store = ConnectClaudeStore()
        let controller = UIHostingController(rootView: ConnectClaudeScreen(store: store, fromPush: fromPush, onSignIn: onSignIn))
        controller.title = L10n.string("ui.claude.title")
        visible = controller
        visibleStore = store
        return controller
    }

    /// After a cold launch the UI may not be up yet: try for a while
    func open(_ push: Push, attempts: Int = 40) {
        if let visible, visible.viewIfLoaded?.window != nil, let visibleStore {
            Task { await visibleStore.load(fromPush: push == .asks) }
            return
        }
        guard let top = Self.topController() else {
            guard attempts > 0 else {
                RZSLog.warning("No screen to open Connect Claude on")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.open(push, attempts: attempts - 1) }
            return
        }
        let screen = controller(fromPush: push == .asks) { [weak top] in top?.dismiss(animated: true) }
        screen.navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak top] _ in
            top?.dismiss(animated: true)
        })
        let navigation = UINavigationController(rootViewController: screen)
        Theme.applyNavigationBarAppearance(to: navigation.navigationBar)
        top.present(navigation, animated: true)
    }

    /// nil while nothing can be presented on, an alert included
    private static func topController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        guard var top = scene?.keyWindow?.rootViewController else { return nil }
        while let presented = top.presentedViewController {
            top = presented
        }
        return top is UIAlertController || top.isBeingPresented || top.isBeingDismissed ? nil : top
    }
}
