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

/// Data cleaning settings: the limits, written through `GCModernSettingsBridge`. Bad values and
/// bad accelerations are always filtered (`GCActivitySettings`).
struct FilterSettingsScreen: View {

    private struct Choice: Identifiable {
        var id: Int { kind.rawValue }
        let kind: gcModernSettingsChoice
        let titleKey: String
    }

    private static let choices: [Choice] = [
        Choice(kind: .minRunSpeed, titleKey: "ui.settings.filter.minrun"),
        Choice(kind: .minSwimSpeed, titleKey: "ui.settings.filter.minswim"),
        Choice(kind: .maxPower, titleKey: "ui.settings.filter.maxpower"),
    ]

    /// Bumped after every write so the bindings read the stored values again.
    @State private var version = 0

    init() {}

    var body: some View {
        Form {
            Section {
                ForEach(Self.choices) { choice in
                    let labels = GCModernSettingsBridge.choices(for: choice.kind)
                    Picker(L10n.string(choice.titleKey),
                           selection: Binding(get: { _ = version; return GCModernSettingsBridge.selectedIndex(for: choice.kind) },
                                              set: { GCModernSettingsBridge.select($0, for: choice.kind); version += 1 })) {
                        ForEach(Array(labels.enumerated()), id: \.offset) { index, label in
                            Text(label).tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Color.background)
        .tint(Theme.Color.accentInk)
    }
}
