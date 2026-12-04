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

/// The app log (debug mode), newest at the bottom, as the legacy log screen. Parsing is
/// shared with `GCSettingsLogTableViewController.parseLog()`.
struct LogScreen: View {
    typealias Entry = GCSettingsLogTableViewController.LogEntry

    @State private var entries: [Entry] = []

    init() {}

    var body: some View {
        ScrollViewReader { proxy in
            List {
                ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(entry.level.trimmingCharacters(in: .whitespaces))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(color(entry.level))
                            Text(entry.dateString)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                        Text(entry.fileString)
                            .font(.caption2)
                            .foregroundStyle(Theme.Color.textSecondary)
                        Text(entry.messageString)
                            .font(.footnote)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .textSelection(.enabled)
                    }
                    .id(index)
                }
            }
            .listStyle(.plain)
            .onAppear {
                entries = GCSettingsLogTableViewController.parseLog()
                if !entries.isEmpty {
                    proxy.scrollTo(entries.count - 1, anchor: .bottom)
                }
            }
        }
    }

    private func color(_ level: String) -> SwiftUI.Color {
        if level.hasPrefix("ERR") { return .red }
        if level.hasPrefix("WARN") { return .orange }
        return Theme.Color.textSecondary
    }
}
