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

/// Cache files on the phone by type (legacy `GCSettingsCacheManagementViewController`).
/// Deleting asks first; the activity database (first row) can't be deleted here.
struct CacheScreen: View {

    struct Row: Identifiable {
        var id: UInt { type.rawValue }
        let type: gcCacheFile
        let name: String
        let size: String
        let files: Int
        let activities: Int?
    }

    @State private var rows: [Row] = []
    @State private var confirm: Row?
    private let cache = GCActivitiesCacheManagement()

    init() {}

    var body: some View {
        List {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                Button {
                    if index > 0 { confirm = row }
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                                .foregroundStyle(Theme.Color.textPrimary)
                            if let activities = row.activities {
                                Text(String(format: L10n.string("ui.settings.profiles.activities"), activities))
                                    .font(.footnote)
                                    .foregroundStyle(Theme.Color.textSecondary)
                            }
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(row.size)
                                .foregroundStyle(Theme.Color.textPrimary)
                            Text(String(format: L10n.string("ui.settings.cache.files"), row.files))
                                .font(.footnote)
                                .foregroundStyle(Theme.Color.textSecondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .onAppear(perform: reload)
        .alert(item: $confirm) { row in
            Alert(title: Text(L10n.string("ui.settings.cache.delete")),
                  message: Text(L10n.string(row.type == .trackDb ? "ui.settings.cache.delete.tracks" : "ui.settings.cache.delete.message")),
                  primaryButton: .destructive(Text(L10n.string("ui.settings.profiles.delete.confirm"))) {
                      cache.cleanupFiles(row.type)
                      reload()
                  },
                  secondaryButton: .cancel())
        }
    }

    static func sizeText(_ bytes: Double) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    private func reload() {
        cache.analyze()
        rows = cache.infos().map { info in
            Row(type: info.type, name: info.typeKey, size: Self.sizeText(info.totalSize), files: Int(info.filesCount),
                activities: info.type == .activityDb ? Int(info.activitiesCount) : nil)
        }
    }
}
