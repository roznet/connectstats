//  MIT License
//
//  Created on 01/12/2026 for ConnectStats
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

import Foundation
import RZUtils

/// A sport filter chip above the list (`designs/ui-modernization.md` §5.1).
struct SportChip: Hashable, Sendable, Identifiable {
    /// The activity type key the chip adds to the search. `nil` for "All".
    let typeKey: String?
    let title: String
    let symbolName: String
    let sport: Theme.Sport

    var id: String { typeKey ?? "" }
}

/// The list's search text and the sport chips that compose with it.
///
/// A chip is a search term (the activity type key, as the stats drill-down already writes
/// it: `running weekof 30/11/2026`). The selected chip is **derived** from the text, never
/// stored, so the chips and the search cannot disagree (the PR 116 bug). Pure functions.
enum ListQuery {

    /// The text with surrounding white space removed. Empty means "no search".
    static func normalized(_ query: String?) -> String {
        (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Split on white space, keeping a `"quoted phrase"` (quotes included) as one term,
    /// the way `GCActivitySearch` reads it.
    static func terms(_ query: String) -> [String] {
        var terms: [String] = []
        var current = ""
        var inQuote = false
        for character in query {
            if character == "\"" {
                current.append(character)
                inQuote.toggle()
            } else if character.isWhitespace && !inQuote {
                if !current.isEmpty {
                    terms.append(current)
                    current = ""
                }
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty {
            terms.append(current)
        }
        return terms
    }

    /// The chip whose type key is a term of the query (case insensitive, as the search
    /// itself), or `nil` for "All". The first one wins if the text names several.
    static func selectedChip(in query: String, chipKeys: [String]) -> String? {
        let keys = Dictionary(chipKeys.map { ($0.lowercased(), $0) }, uniquingKeysWith: { first, _ in first })
        for term in terms(query) {
            if let key = keys[term.lowercased()] {
                return key
            }
        }
        return nil
    }

    /// The query after tapping a chip: every chip term is removed, then the tapped type is
    /// put first, unless it was the selected one (tapping it again clears it). The rest of
    /// the search is kept as typed, so a chip narrows an existing search.
    static func toggling(_ typeKey: String?, in query: String, chipKeys: [String]) -> String {
        let selected = selectedChip(in: query, chipKeys: chipKeys)
        let lowerKeys = Set(chipKeys.map { $0.lowercased() })
        var rest = terms(query).filter { !lowerKeys.contains($0.lowercased()) }
        if let typeKey = typeKey, typeKey != selected {
            rest.insert(typeKey, at: 0)
        }
        return rest.joined(separator: " ")
    }

    /// Activity type keys by number of activities, most frequent first, ties by key.
    /// Day summaries (`GC_TYPE_DAY`) are not a sport and get no chip.
    static func chipKeys(forTypeKeys typeKeys: [String]) -> [String] {
        var counts: [String: Int] = [:]
        for key in typeKeys where key != GC_TYPE_DAY && !key.isEmpty {
            counts[key, default: 0] += 1
        }
        return counts.keys.sorted { a, b in
            let ca = counts[a] ?? 0, cb = counts[b] ?? 0
            return ca != cb ? ca > cb : a < b
        }
    }

    /// The chips for these keys, "All" first.
    static func chips(forKeys keys: [String], allTitle: String) -> [SportChip] {
        var chips = [SportChip(typeKey: nil, title: allTitle, symbolName: "square.grid.2x2", sport: .other)]
        for key in keys {
            let title = GCActivityType(forKey: key).displayName()
            chips.append(SportChip(typeKey: key,
                                   title: title,
                                   symbolName: Theme.symbolName(typeKey: key),
                                   sport: Theme.Sport(typeKey: key)))
        }
        return chips
    }
}

/// A parsed list search. The selected chip matches **by activity type**, the way the
/// "this week" card and the stats select a sport; everything else is a `GCActivitySearch`.
///
/// `GCActivitySearch` alone reads the chip's term as text, so `running` also found a walk
/// named "Running errands", which the card doesn't count. Which term is the chip is only
/// known once the chips are (they come from the activities), so the rest of the query is
/// parsed ahead for each term that names a type.
struct ListSearch {
    private let full: GCActivitySearch
    /// By lower case type key: the query without that term.
    private var withoutType: [String: GCActivitySearch] = [:]

    init(query: String) {
        full = GCActivitySearch(string: query)
        let terms = ListQuery.terms(query)
        for key in Set(terms.map { $0.lowercased() }) where GCActivityType.isExistingActivityType(key) {
            let rest = terms.filter { $0.lowercased() != key }.joined(separator: " ")
            withoutType[key] = GCActivitySearch(string: rest)
        }
    }

    /// - Parameter selectedChip: `ListQuery.selectedChip` for the same query. With `nil`
    ///   the whole query is a text search: a type the history doesn't have is just a word.
    func predicate(selectedChip: String?) -> (GCActivity) -> Bool {
        let full = self.full
        guard let chip = selectedChip, let rest = withoutType[chip.lowercased()] else {
            return { full.match($0) }
        }
        let selection = GCActivityTypeSelection(activityType: chip)
        guard let isType = selection.selectMatchBlock() else {
            return { rest.match($0) }
        }
        return { isType($0) && rest.match($0) }
    }
}

/// What the list shows: the search text and the quick filter (activities only, no day
/// summaries or ignored activities). Both apply together.
struct ListFilter: Equatable {
    var query: String = ""
    /// Only set when the quick filter is on **and** applicable (the history has day rows).
    var quickFilter: Bool = false

    var isEmpty: Bool { query.isEmpty && !quickFilter }

    /// The parsed search. Parse on the main thread: `GCActivitySearchElement` builds a
    /// shared cache on first use. Matching is read only and can then run off main.
    func parsedSearch() -> ListSearch? {
        query.isEmpty ? nil : ListSearch(query: query)
    }

    /// Same rule as the organizer's quick filter (`activityIndexesForQuickFilter`).
    static func passesQuickFilter(_ activity: GCActivity) -> Bool {
        !activity.ignore(forStats: .activityFocus)
    }
}
