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
import RZUtilsSwift

/// One line of the app log.
struct AppLogEntry {
    let time: String
    let pid: String
    let level: String
    let filename: String
    let line: String
    let method: String
    let message: String

    var dateString: String { "\(time) \(pid)" }
    var fileString: String { "\(method) \(filename):\(line)" }

    /// The lines of the log file that have the log format, oldest first.
    static func all() -> [AppLogEntry] {
        var rv : [AppLogEntry] = []
        let pattern = "([0-9]+-[0-9]+-[0-9]+ [:.0-9]+) ([:0-9a-f]+) [-EW] (INFO|ERR |WARN):([A-Za-z0-9.+]+):([0-9]+):([^;]+); (.*)"

        if let log = RZLogFileContent(),
           
            let regexp = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive){
            log.enumerateLines {
                (line, _) in
                let lineRange = NSRange(location: 0, length: line.count)
                let matches = regexp.matches(in: line, options: [], range: lineRange)
                // no match next line
                guard let match = matches.first else { return }
                
                var groups : [String] = []
                
                for rangeIndex in 0..<match.numberOfRanges {
                    let matchRange = match.range(at: rangeIndex)
                    if let substringRange = Range(matchRange, in: line) {
                        let group = String(line[substringRange])
                        groups.append(group)
                    }
                }
                if( groups.count < 8){
                    groups = [ "", "", "", "", "", "", "", ""]
                }
                rv.append(AppLogEntry(time: groups[1], pid: groups[2], level: groups[3], filename: groups[4], line: groups[5], method: groups[6], message: groups[7]))
            }
        }
        return rv
    }
}

/// The app log (debug mode), newest at the bottom.
struct LogScreen: View {
    @State private var entries: [AppLogEntry] = []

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
                        Text(entry.message)
                            .font(.footnote)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .textSelection(.enabled)
                    }
                    .id(index)
                }
            }
            .listStyle(.plain)
            .onAppear {
                entries = AppLogEntry.all()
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
