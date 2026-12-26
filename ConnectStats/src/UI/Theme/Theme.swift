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

import UIKit
import SwiftUI

/// Semantic design tokens for the modern UI (`designs/ui-modernization.md` §4.1).
///
/// Colours live in `Media.xcassets/Theme/` as named colours with a light and a dark
/// variant; the system appearance picks one. Views read tokens only and never branch on
/// the appearance or hard-code a colour.
enum Theme {

    // MARK: - Colour tokens

    /// One case per named colour in `Media.xcassets/Theme/`. The raw value is the asset name.
    enum ColorToken: String, CaseIterable {
        case background = "ThemeBackground"
        case card = "ThemeCard"
        case cardBorder = "ThemeCardBorder"
        case textPrimary = "ThemeTextPrimary"
        case textSecondary = "ThemeTextSecondary"
        /// Volt. Use as a **fill** only: it has almost no contrast on white.
        case accent = "ThemeAccent"
        /// Accent for text and lines: volt in dark, olive in light.
        case accentInk = "ThemeAccentInk"
        /// Ink on top of an `accent` fill.
        case onAccent = "ThemeOnAccent"
        case sportRunning = "ThemeSportRunning"
        case sportCycling = "ThemeSportCycling"
        case sportSwimming = "ThemeSportSwimming"
        case sportHiking = "ThemeSportHiking"
        case sportFitness = "ThemeSportFitness"
        case sportSkiBackcountry = "ThemeSportSkiBackcountry"
        case sportSkiDownhill = "ThemeSportSkiDownhill"
        case sportOther = "ThemeSportOther"
        case chart1 = "ThemeChart1"
        case chart2 = "ThemeChart2"
        case chart3 = "ThemeChart3"
        /// Deep and light sleep. REM is `chart2`, awake is `chart3`.
        case sleepDeep = "ThemeSleepDeep"
        case sleepLight = "ThemeSleepLight"
        /// A muscle that wasn't targeted, in the drawing of the body.
        case bodyNeutral = "ThemeBodyNeutral"
    }

    static func uiColor(_ token: ColorToken) -> UIColor {
        if let color = UIColor(named: token.rawValue, in: Bundle.main, compatibleWith: nil) {
            return color
        }
        // A missing asset is a packaging bug: make it loud in development, visible otherwise.
        assertionFailure("Missing theme colour asset \(token.rawValue)")
        return .systemPink
    }

    static func color(_ token: ColorToken) -> SwiftUI.Color {
        SwiftUI.Color(uiColor: uiColor(token))
    }

    /// SwiftUI accessors, e.g. `Theme.Color.card`.
    enum Color {
        static var background: SwiftUI.Color { Theme.color(.background) }
        static var card: SwiftUI.Color { Theme.color(.card) }
        static var cardBorder: SwiftUI.Color { Theme.color(.cardBorder) }
        static var textPrimary: SwiftUI.Color { Theme.color(.textPrimary) }
        static var textSecondary: SwiftUI.Color { Theme.color(.textSecondary) }
        static var accent: SwiftUI.Color { Theme.color(.accent) }
        static var accentInk: SwiftUI.Color { Theme.color(.accentInk) }
        static var onAccent: SwiftUI.Color { Theme.color(.onAccent) }
        static var sleepLight: SwiftUI.Color { Theme.color(.sleepLight) }
        static var bodyNeutral: SwiftUI.Color { Theme.color(.bodyNeutral) }
        static func sport(_ sport: Sport) -> SwiftUI.Color { Theme.color(sport.colorToken) }
        static func sleep(_ stage: NightRowModel.Stage) -> SwiftUI.Color {
            switch stage {
            case .deep: return Theme.color(.sleepDeep)
            case .light: return Theme.color(.sleepLight)
            case .rem: return Theme.color(.chart2)
            case .awake: return Theme.color(.chart3)
            }
        }
    }

    // MARK: - Contrast requirements

    /// How a foreground token is used on a background, which sets its WCAG AA minimum.
    enum ContrastUse {
        /// Text: 4.5:1.
        case text
        /// Chart lines, icons and other non-text graphics: 3:1.
        case graphic

        var minimumRatio: Double {
            switch self {
            case .text: return 4.5
            case .graphic: return 3.0
            }
        }
    }

    /// A pairing that ships in the UI. `backgroundTint`, when set, means the background
    /// is the foreground colour at that opacity over `background` (the type pill).
    struct ContrastPair {
        let foreground: ColorToken
        let background: ColorToken
        let use: ContrastUse
        var backgroundTint: Double? = nil
    }

    /// Every foreground/background combination the modern UI uses. `GCTestTheme` checks
    /// each one in light and dark. Add a pair here when a view starts using a new one.
    static let contrastPairs: [ContrastPair] = {
        var pairs: [ContrastPair] = []
        for surface in [ColorToken.background, .card] {
            pairs.append(ContrastPair(foreground: .textPrimary, background: surface, use: .text))
            pairs.append(ContrastPair(foreground: .textSecondary, background: surface, use: .text))
            pairs.append(ContrastPair(foreground: .accentInk, background: surface, use: .text))
        }
        pairs.append(ContrastPair(foreground: .onAccent, background: .accent, use: .text))
        for sport in Sport.allCases {
            // Icon on the card, and the type pill text on its own tint.
            pairs.append(ContrastPair(foreground: sport.colorToken, background: .card, use: .text))
            pairs.append(ContrastPair(foreground: sport.colorToken, background: .card, use: .text,
                                      backgroundTint: Opacity.pillTint))
        }
        for chart in [ColorToken.chart1, .chart2, .chart3] {
            pairs.append(ContrastPair(foreground: chart, background: .card, use: .graphic))
        }
        // The stage bar of a night row, which has no card around it.
        for stage in [ColorToken.sleepDeep, .sleepLight, .chart2, .chart3] {
            pairs.append(ContrastPair(foreground: stage, background: .background, use: .graphic))
        }
        return pairs
    }()

    // MARK: - Metrics

    enum Radius {
        static let card: CGFloat = 18
        static let badge: CGFloat = 11
        static let pill: CGFloat = 10
    }

    enum Spacing {
        static let xs: CGFloat = 2
        static let s: CGFloat = 6
        static let m: CGFloat = 12
        static let l: CGFloat = 16
    }

    enum Opacity {
        /// Tint behind the type pill. PR 116 used 0.14, which put cobalt and violet text
        /// under 4.5:1 in dark; 0.10 keeps every sport colour above it.
        static let pillTint: Double = 0.10
        /// Shades of a muscle in the sport's colour, from the least to the most targeted. Under 3:1
        /// for the first two, so the rows next to the drawing say the same in numbers;
        /// `GCTestMuscles` checks that each differs from the next and from `bodyNeutral`.
        static let muscleSteps: [Double] = [0.32, 0.52, 0.74, 1]
    }

    /// Text styles, so Dynamic Type works. Numbers use monospaced digits.
    enum Font {
        static let cardTitle = SwiftUI.Font.subheadline.weight(.semibold)
        static let cardSubtitle = SwiftUI.Font.caption.monospacedDigit()
        static let pill = SwiftUI.Font.caption2.weight(.semibold)
        static let metricCaption = SwiftUI.Font.caption2.weight(.semibold)
        static let metricValue = SwiftUI.Font.body.weight(.bold).monospacedDigit()
        static let metricUnit = SwiftUI.Font.caption.weight(.medium)
        static let secondary = SwiftUI.Font.caption.weight(.medium).monospacedDigit()
        static let nightTitle = SwiftUI.Font.subheadline.weight(.semibold).monospacedDigit()
        static let nightScore = SwiftUI.Font.subheadline.weight(.medium).monospacedDigit()
        static let chip = SwiftUI.Font.footnote.weight(.semibold)
        static let summaryKicker = SwiftUI.Font.caption2.weight(.semibold)
        static let summaryHeadline = SwiftUI.Font.title3.weight(.bold).monospacedDigit()
        static let summaryEmpty = SwiftUI.Font.body.weight(.semibold)
    }

    // MARK: - Sports

    /// Colour and symbol family of an activity type. Unknown types fall back to `.other`
    /// rather than failing: type strings change over time (`designs/activity-types.md`).
    enum Sport: String, CaseIterable, Hashable, Sendable {
        case running, cycling, swimming, hiking, fitness, skiBackcountry, skiDownhill, other

        var colorToken: ColorToken {
            switch self {
            case .running: return .sportRunning
            case .cycling: return .sportCycling
            case .swimming: return .sportSwimming
            case .hiking: return .sportHiking
            case .fitness: return .sportFitness
            case .skiBackcountry: return .sportSkiBackcountry
            case .skiDownhill: return .sportSkiDownhill
            case .other: return .sportOther
            }
        }

        /// Colour family for an activity type key. The detailed key wins over its primary
        /// type, so ski types (primary `winter_sports`) keep their own colour.
        init(typeKey: String, primaryTypeKey: String? = nil) {
            if let sport = Sport.byTypeKey[typeKey] {
                self = sport
            } else if let primary = primaryTypeKey, let sport = Sport.byTypeKey[primary] {
                self = sport
            } else {
                self = .other
            }
        }

        // Only types with a colour of their own; everything else (walking, tennis,
        // multisport, cross-country ski, ...) is `.other`. Every colour but other is the
        // legacy skin's (`GCViewConfigSkin` ios14Skin,
        // kGCSkinKeyActivityCellDarkerBackgroundColor): exact in dark, darkened in light
        // for 4.5:1 on the card.
        private static let byTypeKey: [String: Sport] = [
            GC_TYPE_RUNNING: .running,
            GC_TYPE_CYCLING: .cycling,
            GC_TYPE_SWIMMING: .swimming,
            GC_TYPE_HIKING: .hiking,
            GC_TYPE_FITNESS: .fitness,
            GC_TYPE_SKI_BACK: .skiBackcountry,
            GC_TYPE_SKI_DOWN: .skiDownhill,
        ]
    }

    /// SF Symbol for an activity type (PR 116 `sportSymbolName`), detailed key first.
    static func symbolName(typeKey: String, primaryTypeKey: String? = nil) -> String {
        if let name = symbolByTypeKey[typeKey] {
            return name
        }
        if let primary = primaryTypeKey, let name = symbolByTypeKey[primary] {
            return name
        }
        return "figure.mixed.cardio"
    }

    private static let symbolByTypeKey: [String: String] = [
        GC_TYPE_RUNNING: "figure.run",
        GC_TYPE_CYCLING: "figure.outdoor.cycle",
        GC_TYPE_SWIMMING: "figure.pool.swim",
        GC_TYPE_HIKING: "figure.hiking",
        GC_TYPE_WALKING: "figure.walk",
        GC_TYPE_FITNESS: "figure.strengthtraining.traditional",
        GC_TYPE_TENNIS: "figure.tennis",
        GC_TYPE_SKI_DOWN: "figure.skiing.downhill",
        GC_TYPE_SKI_BACK: "figure.skiing.downhill",
        GC_TYPE_SKI_XC: "figure.skiing.crosscountry",
        GC_TYPE_MULTISPORT: "figure.mixed.cardio",
        GC_TYPE_TRANSITION: "arrow.left.arrow.right",
        GC_TYPE_DAY: "calendar",
        GC_TYPE_OTHER: "bolt.heart.fill",
    ]
}

extension Theme {
    /// Bar appearance for a navigation controller hosting a modern screen. Set per
    /// instance so it wins over the legacy skin's `UINavigationBar.appearance()`.
    static func applyNavigationBarAppearance(to bar: UINavigationBar) {
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = uiColor(.background)
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [.foregroundColor: uiColor(.textPrimary)]
        appearance.largeTitleTextAttributes = [.foregroundColor: uiColor(.textPrimary)]
        bar.standardAppearance = appearance
        bar.scrollEdgeAppearance = appearance
        bar.compactAppearance = appearance
        bar.tintColor = uiColor(.accentInk)
        bar.barTintColor = nil
    }
}
