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

/// Developer actions (debug mode), listed from `GCDebugActionsTableViewController`.
struct DebugActionsScreen: View {
    @State private var names: [String] = []
    @State private var lastRun: String?

    init() {}

    var body: some View {
        List {
            Section {
                ForEach(names, id: \.self) { name in
                    Button(GCModernSettingsBridge.debugActionTitle(name)) {
                        GCModernSettingsBridge.runDebugAction(name)
                        lastRun = name
                    }
                }
            } footer: {
                if let lastRun {
                    Text(String(format: L10n.string("ui.settings.debug.ran"), GCModernSettingsBridge.debugActionTitle(lastRun)))
                }
            }
        }
        .tint(Theme.Color.accentInk)
        .onAppear { names = GCModernSettingsBridge.debugActionNames() }
    }
}
