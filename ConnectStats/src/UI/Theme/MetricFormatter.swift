//  MIT License
//
//  Created on 30/11/2026 for ConnectStats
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

/// A number ready to display: the value and its unit, kept apart so views can style them.
struct FormattedMetric: Hashable, Sendable {
    let value: String
    let unit: String

    var text: String { unit.isEmpty ? value : "\(value) \(unit)" }
}

/// The one place the modern UI turns a `GCNumberWithUnit` into text
/// (`designs/ui-modernization.md` §4.3: no `"%.1f km"` in views or view models).
///
/// - Conversion to the unit system and the number of digits come from `GCUnit`, so a
///   value reads the same as in the legacy UI.
/// - Plain decimal units (km, m, bpm, W, km/h ...) are formatted here with the locale's
///   decimal and grouping separators: `GCUnit` always prints `12.3`, which is wrong in
///   French. This path is also several times faster than `GCUnit`'s `String(format:)`,
///   which matters when a 10k-activity list is rebuilt.
/// - Everything else (durations, pace `5:30 min/km`, dates, and any `GCUnit` subclass
///   with its own formatting) is delegated to `GCUnit.formatComponents()` unchanged.
///
/// Not thread safe (it caches per unit): create one per build, on the build's thread.
final class MetricFormatter {
    let system: gcUnitSystem
    let locale: Locale

    private let decimalSeparator: String
    private let groupingSeparator: String
    private var plainUnitCache: [String: Bool] = [:]

    /// Classes whose formatting is plain `GCUnit` formatting (no subclass override).
    private static let plainUnitClassNames: Set<String> = ["GCUnit", "GCUnitLinear", "GCUnitInverseLinear"]
    private static let powersOfTen: [Double] = [1, 10, 100, 1_000, 10_000, 100_000, 1_000_000]

    init(system: gcUnitSystem, locale: Locale) {
        self.system = system
        self.locale = locale
        self.decimalSeparator = locale.decimalSeparator ?? "."
        self.groupingSeparator = locale.groupingSeparator ?? ","
    }

    /// The unit system and locale the app is currently using.
    static func current() -> MetricFormatter {
        MetricFormatter(system: GCUnit.getGlobalSystem(), locale: .autoupdatingCurrent)
    }

    /// `nil` for a value that cannot be shown (NaN or infinite). Callers decide what a
    /// missing value looks like; it is never shown as 0.
    func format(_ number: GCNumberWithUnit) -> FormattedMetric? {
        guard number.isValidValue() else {
            return nil
        }
        let converted: GCNumberWithUnit = (system == .default) ? number : number.convert(to: system)
        let unit = converted.unit
        if isPlain(unit) {
            return FormattedMetric(value: formatPlain(converted.value, unit: unit), unit: unit.abbr)
        }
        return delegated(converted)
    }

    // MARK: - Plain decimal units

    private func isPlain(_ unit: GCUnit) -> Bool {
        if let known = plainUnitCache[unit.key] {
            return known
        }
        let plain = unit.fractionUnit == nil
            && unit.compoundUnit == nil
            && unit.format != .time
            && unit.format != .double
            && MetricFormatter.plainUnitClassNames.contains(NSStringFromClass(type(of: unit)))
        plainUnitCache[unit.key] = plain
        return plain
    }

    /// Same digits as `GCUnit formatComponentsForDouble:`, with this formatter's locale.
    private func formatPlain(_ raw: Double, unit: GCUnit) -> String {
        var value = raw
        if unit.scaling != 0 {
            value *= unit.scaling
        }
        var digits: Int
        switch unit.format {
        case .integer: digits = 0
        case .oneDigit: digits = 1
        case .threeDigit: digits = 3
        case .twoDigit: digits = log10(value) >= 1.1 ? 1 : 2
        default: digits = 1
        }
        var suffix = ""
        var grouping = false
        if value >= 1000 {
            if unit.enableNumberAbbreviation && value >= 100_000 {
                // GCUnit keeps the digits and appends "k"
                value /= 1000
                suffix = "k"
            } else {
                digits = 0
                grouping = true
            }
        }
        return fixed(value, digits: digits, grouping: grouping) + suffix
    }

    private func fixed(_ value: Double, digits: Int, grouping: Bool) -> String {
        let scale = MetricFormatter.powersOfTen[min(digits, MetricFormatter.powersOfTen.count - 1)]
        // Same tie-breaking as printf on an exact half.
        let scaled = (abs(value) * scale).rounded(.toNearestOrEven)
        guard scaled < 9.0e15 else {
            return String(format: "%.\(digits)f", value)
        }
        let total = Int64(scaled)
        let divisor = Int64(scale)
        let integerPart = total / divisor
        let fractionPart = total % divisor

        var integerText = String(integerPart)
        if grouping && integerText.count > 3 {
            var groups: [Substring] = []
            var end = integerText.endIndex
            while end > integerText.startIndex {
                let start = integerText.index(end, offsetBy: -3, limitedBy: integerText.startIndex) ?? integerText.startIndex
                groups.insert(integerText[start..<end], at: 0)
                end = start
            }
            integerText = groups.joined(separator: groupingSeparator)
        }
        var rv = (value < 0 && total != 0) ? "-" + integerText : integerText
        if digits > 0 {
            let fractionText = String(fractionPart)
            rv += decimalSeparator
            rv += String(repeating: "0", count: max(0, digits - fractionText.count))
            rv += fractionText
        }
        return rv
    }

    // MARK: - Delegated to GCUnit

    private func delegated(_ number: GCNumberWithUnit) -> FormattedMetric? {
        let components = number.formatComponents()
        guard let first = components.first else {
            return nil
        }
        let value = localizeDecimal(first)
        if components.count == 2 {
            return FormattedMetric(value: value, unit: components[1])
        }
        if components.count == 1 {
            return FormattedMetric(value: value, unit: "")
        }
        // Value and fraction pairs, e.g. "5 ft 3 in": keep GCUnit's text as one value.
        let rest = components.dropFirst().map { localizeDecimal($0) }
        return FormattedMetric(value: ([value] + rest).joined(separator: " "), unit: "")
    }

    /// `GCUnit` prints decimals with `.`; swap it for the locale's separator in a purely
    /// numeric component. Times like `5:30` have no `.` and are left alone.
    private func localizeDecimal(_ text: String) -> String {
        guard decimalSeparator != ".", text.contains(".") else {
            return text
        }
        let numeric = text.allSatisfy { $0.isNumber || $0 == "." || $0 == "-" || $0 == "," }
        guard numeric else {
            return text
        }
        // A "," from NSNumberFormatter grouping (current locale) is not touched here:
        // grouping only happens above 1000, where GCUnit prints no decimals.
        return text.replacingOccurrences(of: ".", with: decimalSeparator)
    }
}
